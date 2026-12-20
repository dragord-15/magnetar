#!/usr/bin/env python3
"""Downscale the diffuse textures referenced by texture_map.txt.

Usage: python3 tools/downscale_images.py [assets_dir] [max_size]

The C converter writes `texture_map.txt` with lines:
    /absolute/path/to/source.png<TAB>tex_000.png
This script resizes each source to at most `max_size` (default 256) and writes
the result to <assets_dir>/map_tex/<dest>.
"""
import os
import sys

try:
    from PIL import Image
except ImportError:
    print("Pillow is required: pip install pillow")
    raise SystemExit(1)

assets = sys.argv[1] if len(sys.argv) > 1 else "assets"
max_size = int(sys.argv[2]) if len(sys.argv) > 2 else 256
listing = os.path.join(assets, "texture_map.txt")
out_dir = os.path.join(assets, "map_tex")
os.makedirs(out_dir, exist_ok=True)

if not os.path.exists(listing):
    print(f"missing {listing}")
    raise SystemExit(1)

count = 0
failed = 0
with open(listing, "r", encoding="utf-8", errors="replace") as f:
    for line in f:
        line = line.rstrip("\n")
        if not line or "\t" not in line:
            continue
        src, dest = line.split("\t", 1)
        if not os.path.exists(src):
            print(f"skip missing: {src}")
            failed += 1
            continue
        try:
            im = Image.open(src).convert("RGB")
            im.thumbnail((max_size, max_size), Image.LANCZOS)
            out = os.path.join(out_dir, dest)
            im.save(out, "PNG", optimize=True)
            count += 1
        except Exception as e:
            print(f"failed {src}: {e}")
            failed += 1

print(f"downscaled {count} textures, {failed} failed -> {out_dir}")
