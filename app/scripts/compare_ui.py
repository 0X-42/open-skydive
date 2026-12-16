"""并排查看 OpenSkydive 的基准图与 ui-shots.sh 的本次截图。

    .venv/bin/python app/scripts/compare_ui.py assets SHOTS_DIR OUT_DIR

基准也可以是上一次 ui-shots.sh 的输出目录。
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw

PANEL_HEIGHT = 560
GAP = 20
LABEL_HEIGHT = 40
LABEL_COLOR = (90, 96, 108)
BACKGROUND = (245, 245, 247)


def pairs(reference_dir: Path, shots_dir: Path):
    for shot in sorted(shots_dir.glob("*.png")):
        if not shot.name.endswith(("-light.png", "-dark.png")):
            continue
        reference = reference_dir / shot.name
        if not reference.is_file():
            name = shot.name.removeprefix("buddy-")
            reference = reference_dir / f"openskydive-{name}"
        if reference.is_file():
            yield reference, shot


def fit(path: Path):
    with Image.open(path) as image:
        width = max(1, round(image.width * PANEL_HEIGHT / image.height))
        return image.convert("RGB").resize((width, PANEL_HEIGHT), Image.Resampling.LANCZOS)


def main(reference_dir, shots_dir, out_dir):
    out = Path(out_dir)
    matches = list(pairs(Path(reference_dir), Path(shots_dir)))
    if not matches:
        raise SystemExit("找不到可配对的浅色或深色界面截图")
    out.mkdir(parents=True, exist_ok=True)
    for reference, shot in matches:
        left, right = fit(reference), fit(shot)
        right_x = left.width + GAP * 2
        size = (right_x + right.width + GAP, PANEL_HEIGHT + LABEL_HEIGHT + GAP)
        canvas = Image.new("RGB", size, BACKGROUND)
        canvas.paste(left, (GAP, LABEL_HEIGHT))
        canvas.paste(right, (right_x, LABEL_HEIGHT))
        labels = ImageDraw.Draw(canvas)
        labels.text((GAP, 14), f"Reference / {shot.stem}", fill=LABEL_COLOR)
        labels.text((right_x, 14), "OpenSkydive / Current build", fill=LABEL_COLOR)
        target = out / f"compare-{shot.name}"
        canvas.save(target)
        print(target)


if __name__ == "__main__":
    main(*sys.argv[1:4])
