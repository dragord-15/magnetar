#!/usr/bin/env bash
set -u
set -o pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCENE_PATH="${1:-$ROOT_DIR/FanghHa_Building_Blende.glb}"
RUN_ONCE=0
if [ "$#" -gt 0 ]; then shift; fi
if [ "${1:-}" = "--once" ]; then RUN_ONCE=1; fi

CACHE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/magnetar-glb-viewer.XXXXXX")"
trap 'rm -rf "$CACHE_DIR"' EXIT

python3 - "$SCENE_PATH" "$CACHE_DIR" <<'PY'
import io
import json
import os
import shutil
import struct
import subprocess
import sys
from pathlib import Path

try:
    from PIL import Image
    have_pil = True
except Exception:
    have_pil = False

convert_tool = shutil.which("magick") or shutil.which("convert")
# Preserve detail on architectural surfaces while keeping the software
# rasterizer's decoded texture cache within a practical memory budget.
texture_size = int(os.environ.get("GLB_TEXTURE_SIZE", "2048"))

scene = Path(sys.argv[1])
cache = Path(sys.argv[2])
with scene.open("rb") as stream:
    stream.seek(12)
    json_length, json_kind = struct.unpack("<II", stream.read(8))
    root = json.loads(stream.read(json_length))
    bin_header = stream.read(8)
    if len(bin_header) != 8:
        raise SystemExit("GLB has no BIN chunk")
    bin_length, bin_kind = struct.unpack("<II", bin_header)
    bin_offset = 12 + 8 + json_length + 8

views = root.get("bufferViews", [])
images = root.get("images", [])
textures = root.get("textures", [])
materials = root.get("materials", [])

needed_images = set()
for mat in materials:
    pbr = mat.get("pbrMetallicRoughness", {})
    bc = pbr.get("baseColorTexture")
    if isinstance(bc, dict):
        ti = bc.get("index", -1)
        if 0 <= ti < len(textures):
            src = textures[ti].get("source", -1)
            if 0 <= src < len(images):
                needed_images.add(src)
if not needed_images:
    needed_images = set(range(len(images)))

def write_tga_rgba(out_path, img):
    rgba = img.convert("RGBA")
    w, h = rgba.size
    # Convert RGBA -> BGRA for 32-bit TGA (top-left origin: descriptor 0x28)
    r, g, b, a = rgba.split()
    bgra = Image.merge("RGBA", (b, g, r, a)).tobytes()
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 0x28)
    out_path.write_bytes(header + bgra)

prepared = 0
with scene.open("rb") as stream:
    for index in sorted(needed_images):
        image = images[index]
        view_index = image.get("bufferView", -1)
        if view_index < 0 or view_index >= len(views):
            continue
        view = views[view_index]
        offset = bin_offset + view.get("byteOffset", 0)
        length = view.get("byteLength", 0)
        stream.seek(offset)
        payload = stream.read(length)
        if not payload:
            continue
        out_tga = cache / ("image_%d.tga" % index)
        if have_pil:
            try:
                img = Image.open(io.BytesIO(payload))
                img.thumbnail((texture_size, texture_size))
                write_tga_rgba(out_tga, img)
                prepared += 1
                continue
            except Exception as exc:
                print("texture %d: PIL decode failed: %s" % (index, exc), file=sys.stderr)
        out = cache / ("image_%d.png" % index)
        if convert_tool:
            raw = cache / ("raw_%d.png" % index)
            raw.write_bytes(payload)
            subprocess.run([convert_tool, str(raw), "-resize",
                            "%dx%d>" % (texture_size, texture_size),
                            "-strip", str(out)], check=False)
            raw.unlink(missing_ok=True)
            prepared += 1
            continue
        out.write_bytes(payload)
        prepared += 1
print("prepared textures: %d" % prepared)
PY

COMPILE_LOG="$CACHE_DIR/compile.log"
if ! "$ROOT_DIR/magc" "$ROOT_DIR/examples/glb_viewer.mg" \
    -o "$CACHE_DIR/glb_viewer" >"$COMPILE_LOG" 2>&1; then
    cat "$COMPILE_LOG"
    exit 1
fi

if [ "$RUN_ONCE" -eq 1 ]; then
    "$CACHE_DIR/glb_viewer" "$SCENE_PATH" "$CACHE_DIR" --once
else
    "$CACHE_DIR/glb_viewer" "$SCENE_PATH" "$CACHE_DIR"
fi
