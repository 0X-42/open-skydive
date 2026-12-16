"""安装脚本要选出与芯片匹配的 Python。用替身程序运行脚本副本，不联网，也不改真实环境。"""

import shutil
import subprocess
import sys
from pathlib import Path

import pytest

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/install.sh"
NAMES = ("python3.13", "python3.12", "python3.11", "python3")

# 让真实解释器自称是指定架构。建虚拟环境时把自己复制进去。
PYTHON = """#!/bin/sh
case "$1 $2" in
  "-m venv") mkdir -p "$3/bin" && cp "$0" "$3/bin/python" ;;
  -c*) code="$2"; shift 2
       exec "{real}" -c 'import platform, sys
platform.machine = lambda: "{arch}"
exec(sys.argv.pop(1))' "$code" "$@" ;;
esac
"""

# 与真实 uv 一样，只给版本范围时不看架构，直接用 PATH 里的第一个。
UV = """#!/bin/sh
[ "$1" = venv ] || exit 0
case "$4" in
  /*) src="$4" ;;
  *aarch64*) src="{arm64}" ;;
  *) src="$(command -v python3.13)" ;;
esac
mkdir -p "$5/bin" && cp "$src" "$5/bin/python"
"""


def _program(path: Path, body: str) -> Path:
    path.write_text(body)
    path.chmod(0o755)
    return path


def _python(path: Path, arch: str) -> Path:
    return _program(path, PYTHON.format(real=sys.executable, arch=arch))


def _install(tmp_path: Path, native: tuple[str, ...], uv: bool, old_venv: bool = False):
    root, tools = tmp_path / "repo", tmp_path / "bin"
    (root / "scripts").mkdir(parents=True)
    tools.mkdir()
    shutil.copy(SCRIPT, root / "scripts/install.sh")
    for name in NAMES:
        _python(tools / name, "arm64" if name in native else "x86_64")
    _program(tools / "sysctl", "#!/bin/sh\necho 1\n")  # Apple Silicon
    if uv:
        _program(tools / "uv", UV.format(arm64=_python(tmp_path / "downloaded", "arm64")))
    venv_python = root / ".venv/bin/python"
    if old_venv:
        venv_python.parent.mkdir(parents=True)
        _python(venv_python, "x86_64")
    env = {"HOME": str(tmp_path / "home"), "PATH": f"{tools}:/usr/bin:/bin:/usr/sbin:/sbin"}
    run = subprocess.run(["/bin/sh", str(root / "scripts/install.sh"), "--brain"],
                         env=env, text=True, capture_output=True)
    return run, venv_python


@pytest.mark.skipif(sys.platform != "darwin", reason="安装脚本只支持 macOS")
class TestPythonForAppleSilicon:
    @pytest.mark.parametrize("native, uv, old_venv", [
        (("python3.12",), True, False),   # PATH 里 Rosetta 版排在前面
        (("python3.12",), False, False),  # 没有 uv 时同样要跳过
        ((), True, False),                # 一个都不匹配，交给 uv 下载
        (("python3.12",), True, True),    # 已有的 Rosetta 虚拟环境要重建
    ])
    def test_skips_rosetta_builds(self, tmp_path, native, uv, old_venv):
        run, venv_python = _install(tmp_path, native, uv, old_venv)
        assert run.returncode == 0, run.stdout + run.stderr
        arch = subprocess.run([str(venv_python), "-c", "import platform; print(platform.machine())"],
                              text=True, capture_output=True, check=True)
        assert arch.stdout.strip() == "arm64"
        assert (tmp_path / "home/Library/Application Support/OpenSkydive/brain.json").is_file()

    def test_says_what_is_missing_when_nothing_fits(self, tmp_path):
        run, venv_python = _install(tmp_path, native=(), uv=False)
        assert run.returncode == 1
        assert "arm64" in run.stderr and "uv" in run.stderr
        assert not venv_python.exists()
