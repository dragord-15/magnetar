// mesh_data.mg
// Structures for GLB mesh data (positions, normals, UVs, indices)

struct Vertex {
    float x;
    float y;
    float z;
    float nx;
    float ny;
    float nz;
    float u;
    float v;
};

struct Mesh {
    Vertex* vertices;
    int vertex_count;
    int* indices;
    int index_count;
};

// Helper to create an empty mesh
fn mesh_new() -> Mesh* {
    Mesh* m = new Mesh;
    m.vertices = null;
    m.vertex_count = 0;
    m.indices = null;
    m.index_count = 0;
    return m;
}

fn mesh_free(Mesh* m) -> void {
    if (m == null) { return; }
    if (m.vertices != null) {
        free(m.vertices);
        m.vertices = null;
    }
    if (m.indices != null) {
        free(m.indices);
        m.indices = null;
    }
    free(m);
}
