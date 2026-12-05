#!/usr/bin/env python3
"""
Turn Nib's Flutter animations into preview GIFs (mascot/animations/).

The frames come from the Flutter widget itself, so the GIFs match the app exactly:

    NIB_FRAMES_DIR=/tmp/nib-frames flutter test test/nib_mascot_test.dart --name export
    python3 mascot/src/export_gifs.py /tmp/nib-frames

Needs Pillow (pip install pillow).
"""
import pathlib
import sys

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
FPS = 25


def main(frames_dir):
    src = pathlib.Path(frames_dir)
    out = ROOT / "animations"
    out.mkdir(exist_ok=True)
    for d in sorted(p for p in src.iterdir() if p.is_dir() and not p.name.startswith("_")):
        frames = [Image.open(f).convert("RGB") for f in sorted(d.glob("*.png"))]
        if not frames:
            continue
        # one shared palette keeps colours steady from frame to frame
        palette = frames[len(frames) // 2].quantize(colors=96, method=Image.Quantize.MEDIANCUT)
        pal = [f.quantize(palette=palette, dither=Image.Dither.NONE) for f in frames]
        path = out / f"nib-{d.name}.gif"
        pal[0].save(path, save_all=True, append_images=pal[1:], duration=1000 // FPS, loop=0, optimize=True, disposal=1)
        print(f"{path.relative_to(ROOT)}  {len(frames)} frames  {path.stat().st_size // 1024} KB")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
