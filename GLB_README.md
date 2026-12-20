# Magnetar GLB loader

GLB 2.0 loader and small software viewer written in Magnetar (`.mg`).

## What it supports

- GLB header/chunk validation (magic, version, length, JSON/BIN bounds).
- JSON metadata: `asset`, `buffers`, `bufferViews`, `accessors`, `scenes`,
  `nodes`, `meshes`, `primitives`, `materials`, `textures`, `images`, `samplers`.
- `POSITION`, `NORMAL`, `TEXCOORD_0` decoding, plus `UNSIGNED_BYTE`,
  `UNSIGNED_SHORT`, `UNSIGNED_INT` indices with generated indices when absent.
- `byteOffset`, `byteStride`, `normalized`, scientific-notation floats.
- Lazy primitive decoding (`glb_load_lazy` / `--lazy`).
- Node local transforms, world matrices, and scene/node-aware bounds.

Not supported yet: sparse accessors, glTF extensions, morph targets, Draco.

Embedded PNG textures are supported up to 128 MiB per image. The optional
software-viewer preparation script defaults to 2048 px textures; set
`GLB_TEXTURE_SIZE` to a different maximum dimension when memory is constrained
or when you want to retain the source resolution.

## Files

| File | Purpose |
| --- | --- |
| `lib/glb_types.mg` | Structs and GLB constants |
| `lib/glb_json.mg` | JSON helpers over `lib/json.mg` |
| `lib/glb.mg` | Loader, validation, decoding, transforms, bounds |
| `glb_parser.mg` | Convenience `use "lib/glb.mg";` |
| `test_glb.mg` | Loader test harness |
| `tests/glb_phase1.sh` | Accept/reject regression tests |
| `examples/glb_viewer.mg` | Interactive software rasterizer |

## Build and run

From the repository root:

```bash
./magc test_glb.mg -o /tmp/magnetar_glb_debug
/tmp/magnetar_glb_debug --bounds
/tmp/magnetar_glb_debug another.glb --lazy --decode --bounds
```

Tests:

```bash
bash tests/glb_phase1.sh
```

Viewer:

```bash
./magc examples/glb_viewer.mg -o /tmp/magnetar_glb_viewer
/tmp/magnetar_glb_viewer FanghHa_Building_Blende.glb
/tmp/magnetar_glb_viewer FanghHa_Building_Blende.glb --once
```

FBX assets can be converted to a self-contained GLB with Blender installed:

```bash
python3 scripts/convert_fbx_to_glb.py OvergrownMesh/Overgrownmodel.fbx OvergrownMesh/Overgrownmodel.glb
```

The converter asks Blender to search the adjacent `Textures` directory and
embeds the resolved materials in the output GLB, so the result uses the same
loader and viewer as other GLB files.

## API sketch

```mg
use "glb_parser.mg";

GlbDocument* doc = glb_load("scene.glb");        // eager decode
GlbDocument* lazy = glb_load_lazy("scene.glb");  // decode on demand

if (doc == null || !doc.valid) { /* doc.error */ }

int decoded = glb_decode_primitives(doc);
glb_compute_world_matrices(doc);
bool ok = glb_compute_bounds(doc);   // fills doc.bounds_min / doc.bounds_max

glb_free(doc);
```

## Magnetar v3.9 gotchas

These are compiler/runtime issues that shaped the code; keep them in mind when editing:

- Indexing a struct field pointer directly (`obj.ptr[i]`) can be miscompiled,
  especially `float*`. Copy to a local pointer first.
- Stack float arrays passed to functions are corrupted; allocate with `alloc<T>(n)`.
- Exponentiation-by-squaring with a float base is miscompiled; use a plain loop.
- Globals of imported struct pointer type (`static Image**`) ignore `= null` and
  later assignments. Use a builtin pointer type (`char**`) plus `cast<...>`.
- `len()` on a default-initialized `static string` segfaults; track emptiness with
  an `int` flag instead.
- Pointer field access uses `.` (`p.field`), not `->`.
- `p + i*sizeof(T)` is a byte offset; `p[i]` scales by element size.
- `1e30` style literals are rejected by the parser.
- Multiple structs in one file emit spurious "redefinition" warnings; the types
  remain distinct.

See `GLB_PROJECT_STATUS.md` for current numbers, test output, and the roadmap.
