import os
import subprocess
import sys
from pathlib import Path

from openskydive import bench_live
from openskydive.cli import main


def test_live_bench_resolves_packaged_client_and_accepts_override(tmp_path, monkeypatch, capsys):
    monkeypatch.setattr(bench_live, "__file__", str(tmp_path / "src/openskydive/bench_live.py"))
    client = tmp_path / "app/build/openskydive-client"
    client.parent.mkdir(parents=True)
    client.touch()
    # 故意缺少测试应用，让路径检查在启动音频和桌面操作前停止。
    fixture = tmp_path / "app/build/FixtureApp.app"
    assert main(["bench", "live"]) == 2
    assert f"missing {fixture}" in capsys.readouterr().out

    custom = tmp_path / "another-client"
    assert main(["bench", "live", "--openskydive", str(custom)]) == 2
    assert f"missing {custom}" in capsys.readouterr().out


def test_pointer_bench_can_run_the_client_for_rectangles_and_centers(tmp_path):
    client = tmp_path / "openskydive-client"
    client.write_text(
        '#!/bin/sh\n'
        '[ "$1" = locate ] || exit 1\n'
        'case " $* " in *" --rect "*) echo "10 20 30 40" ;; *) echo "25 40" ;; esac\n'
    )
    client.chmod(0o700)
    env = {k: v for k, v in os.environ.items() if k not in {"BENCH_RECTS", "BENCH_VARIANTS"}}
    env["OPENSKYDIVE_CLIENT"] = str(client)
    script = Path(__file__).resolve().parents[1] / "app/scripts/bench_pointer.py"
    run = subprocess.run([sys.executable, str(script), "ax", "1"], env=env, text=True, capture_output=True)
    assert run.returncode == 0, run.stderr
    assert run.stdout.count("hit 1/1") == 3
