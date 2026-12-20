#!/usr/bin/env bash
set -u
set -o pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/magnetar-glb-phase1.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

if ! "$ROOT_DIR/magc" "$ROOT_DIR/test_glb.mg" -o "$WORK_DIR/test_glb" \
    >"$WORK_DIR/compile.log" 2>&1; then
    cat "$WORK_DIR/compile.log"
    exit 1
fi

python3 - "$WORK_DIR" <<'PY'
import json
import struct
import sys
from pathlib import Path

work = Path(sys.argv[1])

def make_glb(document=None, raw_json=None, bin_payload=None):
    if raw_json is None:
        raw_json = json.dumps(document, separators=(",", ":")).encode("utf-8")
    json_chunk = raw_json + b" " * ((-len(raw_json)) % 4)
    if bin_payload is None:
        bin_payload = struct.pack("<3f", 1.0, 2.0, 3.0)
    body = (
        struct.pack("<II", len(json_chunk), 0x4E4F534A)
        + json_chunk
        + struct.pack("<II", len(bin_payload), 0x004E4942)
        + bin_payload
    )
    header = struct.pack("<III", 0x46546C67, 2, 12 + len(body))
    return header + body

valid_document = {
    "asset": {"version": "2.0", "generator": "magnetar-glb-phase1"},
    "buffers": [{"byteLength": 12}],
    "bufferViews": [{"buffer": 0, "byteOffset": 0, "byteLength": 12}],
    "accessors": [{
        "bufferView": 0,
        "componentType": 5126,
        "count": 1,
        "type": "VEC3",
        # Scientific notation exercises the JSON float parser.
        "min": [1e-13, 2.0, 3.0],
        "max": [1e-13, 2.0, 3.0],
    }],
    "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}],
    "nodes": [{"mesh": 0, "translation": [10.0, 2.0, 3.0], "scale": [2.0, 2.0, 2.0]}],
    "scenes": [{"nodes": [0]}],
    "scene": 0,
}

valid = make_glb(valid_document)
(work / "valid.glb").write_bytes(valid)

bad_magic = bytearray(valid)
struct.pack_into("<I", bad_magic, 0, 0x12345678)
(work / "bad_magic.glb").write_bytes(bad_magic)

bad_version = bytearray(valid)
struct.pack_into("<I", bad_version, 4, 3)
(work / "bad_version.glb").write_bytes(bad_version)

bad_length = bytearray(valid)
struct.pack_into("<I", bad_length, 8, len(valid) + 4)
(work / "bad_length.glb").write_bytes(bad_length)

truncated = bytearray(valid[:-1])
struct.pack_into("<I", truncated, 8, len(truncated))
(work / "truncated_chunk.glb").write_bytes(truncated)

invalid_json = make_glb(raw_json=b"{not-json")
(work / "invalid_json.glb").write_bytes(invalid_json)

bad_accessor_document = dict(valid_document)
bad_accessor_document["accessors"] = [
    {"bufferView": 0, "componentType": 5126, "count": 2, "type": "VEC3"}
]
(work / "bad_accessor_range.glb").write_bytes(make_glb(bad_accessor_document))
PY

valid_output=""
if ! valid_output="$($WORK_DIR/test_glb "$WORK_DIR/valid.glb" --bounds 2>&1)"; then
    printf '%s\n' "$valid_output"
    exit 1
fi
for expected in \
    "scenes=1 nodes=1" \
    "Geometry: decoded_primitives=1 undecoded_primitives=0" \
    "vertex[0].position = (1.0, 2.0, 3.0)" \
    "index[0] = 0" \
    "compute_bounds(): ok" \
    "Bounds min=(10.0, 6.0, 9.0)" \
    "Bounds max=(10.0, 6.0, 9.0)"; do
    if ! grep -Fq -- "$expected" <<<"$valid_output"; then
        printf 'FAIL valid GLB: missing %s\n' "$expected"
        printf '%s\n' "$valid_output"
        exit 1
    fi
done
printf '%s\n' 'PASS valid GLB'

expect_error() {
    local label="$1"
    local file="$2"
    local expected="$3"
    local output=""
    if output="$($WORK_DIR/test_glb "$file" 2>&1)"; then
        printf 'FAIL %s: expected a loader error\n' "$label"
        printf '%s\n' "$output"
        exit 1
    fi
    if ! grep -Fq -- "$expected" <<<"$output"; then
        printf 'FAIL %s: missing %s\n' "$label" "$expected"
        printf '%s\n' "$output"
        exit 1
    fi
    printf 'PASS %s\n' "$label"
}

expect_error "bad magic" "$WORK_DIR/bad_magic.glb" \
    "invalid GLB magic; expected glTF"
expect_error "bad version" "$WORK_DIR/bad_version.glb" \
    "unsupported GLB version; expected version 2"
expect_error "bad length" "$WORK_DIR/bad_length.glb" \
    "GLB length field does not match the file size"
expect_error "truncated chunk" "$WORK_DIR/truncated_chunk.glb" \
    "GLB chunk extends beyond the file"
expect_error "invalid JSON" "$WORK_DIR/invalid_json.glb" \
    "GLB JSON chunk is invalid"
expect_error "accessor range" "$WORK_DIR/bad_accessor_range.glb" \
    "GLB accessor data is outside its bufferView"

printf '%s\n' 'GLB phase-1 tests passed.'
