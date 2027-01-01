"""Puts a Swift reference, what Blood drew and where they differ side by side in one picture.

usage: python3 -I compare.py <reference.png> <blood.png> <out.png> [x y w h [scale]]
The four numbers cut the same piece out of both, and scale makes it larger.
"""

import sys

try:
    from PIL import Image, ImageChops
except ImportError:
    sys.exit("compare.py needs PIL: python3 -m pip install pillow")

GAP = 8


def main() -> int:
    if len(sys.argv) not in (4, 8, 9):
        print(__doc__, file=sys.stderr)
        return 64
    ours_and_theirs = [Image.open(path).convert("RGB") for path in sys.argv[1:3]]
    if ours_and_theirs[0].size != ours_and_theirs[1].size:
        print(f"sizes differ: {ours_and_theirs[0].size} and {ours_and_theirs[1].size}")
    if len(sys.argv) > 4:
        x, y, w, h = (int(word) for word in sys.argv[4:8])
        scale = int(sys.argv[8]) if len(sys.argv) == 9 else 1
        ours_and_theirs = [
            image.crop((x, y, x + w, y + h)).resize((w * scale, h * scale), Image.Resampling.NEAREST)
            for image in ours_and_theirs
        ]
    width = max(image.width for image in ours_and_theirs)
    height = max(image.height for image in ours_and_theirs)
    panes = []
    for image in ours_and_theirs:
        pane = Image.new("RGB", (width, height), (255, 0, 255))
        pane.paste(image, (0, 0))
        panes.append(pane)
    apart = ImageChops.difference(*panes)
    panes.append(apart)
    # A wide piece reads better with the three one under another.
    is_wide = width > height * 2
    size = (width, height * 3 + GAP * 2) if is_wide else (width * 3 + GAP * 2, height)
    sheet = Image.new("RGB", size, (255, 0, 255))
    for i, pane in enumerate(panes):
        sheet.paste(pane, (0, i * (height + GAP)) if is_wide else (i * (width + GAP), 0))
    sheet.save(sys.argv[3])
    pixels = width * height
    seen = apart.convert("L").histogram()
    mean = sum(level * count for level, count in enumerate(seen)) / pixels
    print(f"mean difference {mean:.2f} of 255, {sum(seen[25:]) * 100 / pixels:.1f}% of pixels plainly differ")
    return 0


if __name__ == "__main__":
    sys.exit(main())
