#!/usr/bin/env python3
"""Convert an FBX and its nearby textures into a viewer-ready GLB using Blender."""

import argparse
import shutil
import subprocess
import tempfile
from pathlib import Path


BLENDER_SCRIPT = r'''
import bpy
import sys
from pathlib import Path

args = sys.argv[sys.argv.index("--") + 1:]
source = Path(args[0]).resolve()
destination = Path(args[1]).resolve()

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=str(source), use_image_search=True)

# FBX files frequently store paths relative to their own directory. Searching
# the sibling texture folder here also handles assets distributed separately.
texture_dir = source.parent / "Textures"
if texture_dir.is_dir():
    for image in bpy.data.images:
        if image.source != "FILE" or image.packed_file:
            continue
        current = Path(bpy.path.abspath(image.filepath))
        candidates = [source.parent / current.name, texture_dir / current.name]
        for candidate in candidates:
            if candidate.is_file():
                image.filepath = str(candidate)
                try:
                    image.reload()
                except Exception:
                    pass
                break

destination.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.export_scene.gltf(
    filepath=str(destination),
    export_format="GLB",
    export_image_format="AUTO",
    export_apply=True,
)
print("Converted FBX to GLB:", destination)
'''


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Input FBX file")
    parser.add_argument("destination", type=Path, help="Output GLB file")
    parser.add_argument("--blender", default="blender", help="Blender executable (default: blender)")
    args = parser.parse_args()

    source = args.source.resolve()
    destination = args.destination.resolve()
    blender = shutil.which(args.blender)
    if not source.is_file():
        parser.error(f"FBX file not found: {source}")
    if blender is None:
        parser.error("Blender was not found. Install Blender or pass --blender /path/to/blender.")
    if source == destination:
        parser.error("Output path must differ from the FBX source path.")

    with tempfile.NamedTemporaryFile("w", suffix=".py", encoding="utf-8") as script:
        script.write(BLENDER_SCRIPT)
        script.flush()
        command = [blender, "--background", "--python", script.name,
                   "--", str(source), str(destination)]
        return subprocess.run(command, check=False).returncode


if __name__ == "__main__":
    raise SystemExit(main())
