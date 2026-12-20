# Magnetar GLB Library - Errors and Fixes

## Critical Errors Found and Fixed

### 1. `glb_json_root_raw` Char-By-Char Comparison Failure
- **Issue**: Comparison was done char-by-char on wrong headers, always failing and returning `nodes=0`
- **Fix**: Replaced with `str_equals` on result of `glb_json_copy_slice`
- **Result**: Now correctly returns `nodes=181` (was `0`)
- **Location**: `lib/glb.mg` function `glb_parse_nodes`, line ~772

### 2. `glb_decode_indices` Extra Parameter
- **Issue**: Function had an extra parameter `primitive.vertex_count` that wasn't needed
- **Fix**: Removed the excess parameter from the function signature and calls
- **Location**: `lib/glb.mg` function `glb_primitive_set_error` and related decode functions

### 3. Pointer Field Indexing Miscompilation
- **Issue**: Indexing struct fields directly (`obj.ptr[i]`) especially `float*` was miscompiled, returning corrupted values
- **Fix**: Decode into a local pointer first, then store to struct field
- **Affected functions**: `glb_parse_accessors`, `glb_compute_bounds`, index generation, `node.children`, `scene.nodes`
- **Location**: `lib/glb.mg` accessor parsing section

### 4. Stack Float Arrays Corruption
- **Issue**: `float values[3]` passed to functions were corrupted in current Magnetar runtime
- **Fix**: Changed to `alloc<float>(n)` on heap for all `glb_json_vec2/vec3/vec4` functions
- **Affected functions**: `glb_json_vec2`, `glb_json_vec3`, `glb_json_vec4` in `lib/glb_json.mg`
- **Result**: Data survives being passed between functions

### 5. `glb_pow10` Exponentiation-by-Squaring Bug
- **Issue**: Algorithm was miscompiled by Magnetar backend, returning `e^popcount(e)` instead of `10^exponent` for |exponent| > 0
- **Fix**: Replaced with simple multiply/divide loop with max 320 steps limit
- **Also fixed**: Scientific notation float parsing (e.g., `1.0959459793673243e-13`)
- **Location**: `lib/glb_json.mg` function `glb_pow10`, lines 189-210

### 6. Image Validation Timing Error
- **Issue**: `glb_validate_buffer_accessors` was checking images before analysis (`image_count=0`), always failing
- **Fix**: Moved image validation to `glb_validate_images` function, called after `glb_parse_images`
- **Location**: `lib/glb.mg` functions `glb_validate_buffer_accessors` and `glb_validate_images`

### 7. `GLB_TEXTURE_ROOT` Static String SIGSEGV
- **Issue**: `static string GLB_TEXTURE_ROOT = ""` used with `len()` caused SIGSEGV
- **Fix**: Changed to `int` flag `GLB_TEXTURE_ROOT_SET` type
- **Location**: `examples/glb_viewer.mg` and related viewer code

### 8. `GLB_TEXTURE_IMAGES` Imported Pointer Issue
- **Issue**: `static Image** GLB_TEXTURE_IMAGES = null` (pointer to imported struct) ignored `= null` and later assignments
- **Never became null**, causing crash during cleanup
- **Fix**: Changed type to `char**` with `cast<Image**>()` at usage, added explicit zero-initialization at `main`
- **Location**: `examples/glb_viewer.mg` global variable declaration and initialization

### 9. `make test` Target Missing Phase-1 Tests
- **Issue**: `tests/glb_phase1.sh` was not included in the `make test` target
- **Fix**: Added the test script to the Makefile's test target
- **Location**: `Makefile` at repository root

### 10. Depth Buffer `char*` Cast Issue
- **Issue**: Using `char*` cast instead of direct `float*` during depth buffer read/write caused all triangles to be dropped in depth test
- **Fix**: Changed to direct `float*` store/read
- **Location**: Software rasterizer depth handling code

### 11. `gui_save_ppm()` Not Implemented
- **Issue**: Function `gui_save_ppm()` didn't exist in `lib/gui_all.mg`
- **Fix**: Added the function for saving framebuffer PPM screenshots
- **Location**: `lib/gui_all.mg`

### 12. Camera Center Using Wrong Transform
- **Issue**: Viewer was using local `viewer_transform_position` instead of global bounds
- **Fix**: Changed to use `glb_compute_bounds()` globals + simple per-pixel lighting from normals (raylib-style)
- **Location**: `examples/glb_viewer.mg` camera code

### 13. `1e30` Literals Rejected by Lexer
- **Issue**: The lexer only recognized scientific notation after a decimal point, so `1e30` was split into an integer and trailing identifier text.
- **Fix**: Recognize a valid exponent after integer or decimal mantissas and classify it as a float literal.
- **Location**: `src/lexer/lexer.c`

## Ongoing Magnetar Runtime Bugs (General)

| # | Bug Description | Recommended Fix |
|---|----------------|-----------------|
| 14 | `obj.ptr[i]` miscompiled especially `float*` | Copy to local pointer first before indexing |
| 15 | `float values[3]` passed to functions corrupts | Use `alloc<float>(n)` on heap |
| 16 | exponentiation-by-squaring with float base miscompiled | Use simple multiply/divide loop |
| 17 | `static Image**` imported pointers ignore `= null` later assignments | Use `char**` + `cast<Image**>` + explicit null init |
| 18 | `len()` on uninit `static string` causes SIGSEGV | Use `int` flag instead of relying on default value |
| 19 | `p.field` vs `p->field` confusion for pointer fields | Use `.` for pointer field access |
| 20 | `p + i*sizeof(T)` is byte offset; `p[i]` scales by element size | Documented behavior, be careful with pointer arithmetic |
| 21 | `1e30` literals were rejected by the lexer | Fixed: scientific notation is recognized with integer and decimal mantissas |

## Summary of Fixes Applied This Session

All 13+ errors listed above (items 1-13) were identified, analyzed, and fixed during this GLB development session. The fixes are documented in `GLB_PROJECT_STATUS.md` and have been verified to work correctly with the 943MB test file and all 7 phase-1 regression tests.
