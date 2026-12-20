// ============================================================================
// GLB phase-1/2 test harness
// ============================================================================
// Usage:
//   ./magc test_glb.mg -o /tmp/magnetar_glb_debug
//   /tmp/magnetar_glb_debug [path.glb] [--lazy] [--decode] [--bounds]
//
// Default: loads FanghHa_Building_Blende.glb from current directory.

use "glb_parser.mg";

fn has_flag(int argc, char** argv, string flag) -> bool {
    for (int i = 1; i < argc; i = i + 1) {
        if (str_equals(argv[i], flag)) { return true; }
    }
    return false;
}

fn pick_path(int argc, char** argv) -> string {
    for (int i = 1; i < argc; i = i + 1) {
        if (!str_equals(argv[i], "--lazy") && !str_equals(argv[i], "--decode")
            && !str_equals(argv[i], "--bounds")) {
            return argv[i];
        }
    }
    return "FanghHa_Building_Blende.glb";
}

fn main(int argc, char** argv) -> int {
    string path = pick_path(argc, argv);
    bool lazy = has_flag(argc, argv, "--lazy");
    bool do_decode = has_flag(argc, argv, "--decode");
    bool do_bounds = has_flag(argc, argv, "--bounds");

    print("=== Magnetar GLB test ===\n");
    print("Loading: ");
    print(path);
    if (lazy) { print(" (lazy)"); }
    print("\n");

    GlbDocument* document = glb_load_ex(path, lazy);
    if (document == null) {
        print("ERROR: glb_load returned null\n");
        return 1;
    }
    if (!document.valid) {
        print("ERROR: ");
        print(document.error);
        print("\n");
        glb_free(document);
        return 1;
    }

    glb_print_summary(document);

    // Compatibility lines for tests/glb_phase1.sh
    print("Geometry: decoded_primitives=");
    print(document.decoded_primitive_count);
    print(" undecoded_primitives=");
    print(document.undecoded_primitive_count);
    print("\n");

    // Show first primitive metadata (without forcing full decode in lazy mode unless asked)
    GlbPrimitive* first = null;
    int first_mesh = -1;
    int first_prim = -1;
    for (int m = 0; m < document.mesh_count && first == null; m = m + 1) {
        GlbMesh* mesh = document.meshes + m * sizeof(GlbMesh);
        for (int p = 0; p < mesh.primitive_count && first == null; p = p + 1) {
            GlbPrimitive* primitive = mesh.primitives + p * sizeof(GlbPrimitive);
            first = primitive;
            first_mesh = m;
            first_prim = p;
        }
    }
    if (first != null) {
        if (!first.decoded && !lazy) { glb_decode_primitive(document, first); }
        print("First primitive: mesh=");
        print(first_mesh);
        print(" primitive=");
        print(first_prim);
        print(" mode=");
        print(first.mode);
        print(" pos_accessor=");
        print(first.position_accessor);
        print(" idx_accessor=");
        print(first.indices_accessor);
        print(" decoded=");
        if (first.decoded) { print("yes"); } else { print("no"); }
        print("\n");
        if (first.decoded && first.vertex_count > 0 && first.vertices != null) {
            GlbVertex* v = first.vertices;
            print("  vertex[0].position = (");
            print(v.position_x); print(", "); print(v.position_y); print(", "); print(v.position_z); print(")\n");
            if (first.index_count > 0 && first.indices != null) {
                print("  index[0] = "); print(first.indices[0]); print("\n");
            }
        }
    }

    if (do_decode) {
        int decoded_now = glb_decode_primitives(document);
        print("decode_primitives(): decoded_now=");
        print(decoded_now);
        print(" total_decoded=");
        print(document.decoded_primitive_count);
        print(" undecoded=");
        print(document.undecoded_primitive_count);
        print("\n");
        // print first decoded vertex/index
        GlbPrimitive* first2 = null;
        int fm = -1; int fp = -1;
        for (int m = 0; m < document.mesh_count && first2 == null; m = m + 1) {
            GlbMesh* mesh = document.meshes + m * sizeof(GlbMesh);
            for (int p = 0; p < mesh.primitive_count && first2 == null; p = p + 1) {
                GlbPrimitive* primitive = mesh.primitives + p * sizeof(GlbPrimitive);
                if (primitive.decoded) { first2 = primitive; fm = m; fp = p; }
            }
        }
        if (first2 != null && first2.vertex_count > 0 && first2.vertices != null) {
            GlbVertex* v = first2.vertices;
            print("  first decoded vertex (mesh="); print(fm); print(" prim="); print(fp); print("): pos=(");
            print(v.position_x); print(", "); print(v.position_y); print(", "); print(v.position_z); print(")\n");
            if (first2.index_count > 0 && first2.indices != null) {
                print("  index[0]="); print(first2.indices[0]); print("\n");
            }
        }
    }

    if (do_bounds) {
        bool ok = glb_compute_bounds(document);
        print("compute_bounds(): "); if (ok) { print("ok"); } else { print("empty"); } print("\n");
        if (document.has_bounds) {
            print("Bounds min=("); print(document.bounds_min_x); print(", "); print(document.bounds_min_y); print(", "); print(document.bounds_min_z); print(")\n");
            print("Bounds max=("); print(document.bounds_max_x); print(", "); print(document.bounds_max_y); print(", "); print(document.bounds_max_z); print(")\n");
        }
    }

    glb_free(document);
    print("Freed OK\n");
    return 0;
}
