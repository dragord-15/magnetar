// ============================================================================
// GLB / glTF data types for Magnetar
// ============================================================================
// This file contains data only.  The loader is in glb.mg and the small JSON
// adapters used by it are in glb_json.mg.

const int GLB_MAGIC = 0x46546C67;       // "glTF" as a little-endian u32
const int GLB_CHUNK_JSON = 0x4E4F534A;  // "JSON" as a little-endian u32
const int GLB_CHUNK_BIN = 0x004E4942;   // "BIN\0" as a little-endian u32

const int GLB_COMPONENT_BYTE = 5120;
const int GLB_COMPONENT_UNSIGNED_BYTE = 5121;
const int GLB_COMPONENT_SHORT = 5122;
const int GLB_COMPONENT_UNSIGNED_SHORT = 5123;
const int GLB_COMPONENT_UNSIGNED_INT = 5125;
const int GLB_COMPONENT_FLOAT = 5126;

const int GLB_MODE_POINTS = 0;
const int GLB_MODE_LINES = 1;
const int GLB_MODE_LINE_LOOP = 2;
const int GLB_MODE_LINE_STRIP = 3;
const int GLB_MODE_TRIANGLES = 4;
const int GLB_MODE_TRIANGLE_STRIP = 5;
const int GLB_MODE_TRIANGLE_FAN = 6;

struct GlbVec2 {
    float x;
    float y;
}

struct GlbVec3 {
    float x;
    float y;
    float z;
}

struct GlbVec4 {
    float x;
    float y;
    float z;
    float w;
}

struct GlbQuat {
    float x;
    float y;
    float z;
    float w;
}

struct GlbBuffer {
    int byte_length;
    string uri;
}

struct GlbBufferView {
    int buffer;
    int byte_offset;
    int byte_length;
    int byte_stride;
    int target;
}

struct GlbAccessor {
    int buffer_view;
    int byte_offset;
    int component_type;
    bool normalized;
    int count;
    string type;
    int component_count;
    int component_size;
    int element_size;
    bool has_min;
    bool has_max;
    float* min_values;
    float* max_values;
    int value_count;
    bool sparse;
}

struct GlbVertex {
    // Struct fields in the current Magnetar ABI occupy scalar slots; keep
    // vertex data flat instead of embedding GlbVec3/GlbVec2 values.
    float position_x;
    float position_y;
    float position_z;
    float normal_x;
    float normal_y;
    float normal_z;
    float uv_x;
    float uv_y;
}

struct GlbPrimitive {
    int position_accessor;
    int normal_accessor;
    int texcoord0_accessor;
    int indices_accessor;
    int material;
    int mode;

    GlbVertex* vertices;
    int vertex_count;
    int* indices;
    int index_count;
    bool decoded;
    string decode_error;
}

struct GlbMesh {
    string name;
    GlbPrimitive* primitives;
    int primitive_count;
}

struct GlbNode {
    string name;
    int mesh;
    int camera;
    int skin;
    int* children;
    int child_count;

    float translation_x;
    float translation_y;
    float translation_z;
    float rotation_x;
    float rotation_y;
    float rotation_z;
    float rotation_w;
    float scale_x;
    float scale_y;
    float scale_z;
    bool has_matrix;
    float* matrix;
    // Cached world transform (column-major 4x4), computed by glb_compute_world_matrices().
    float* world_matrix;
    bool has_world_matrix;
}

struct GlbScene {
    string name;
    int* nodes;
    int node_count;
}

struct GlbTextureInfo {
    int index;
    int texcoord;
    float scale;
    float strength;
}

struct GlbMaterial {
    string name;
    float base_color_r;
    float base_color_g;
    float base_color_b;
    float base_color_a;
    float metallic_factor;
    float roughness_factor;
    int base_color_texture;
    int metallic_roughness_texture;
    int normal_texture;
    int normal_texcoord;
    float normal_scale;
    int occlusion_texture;
    int occlusion_texcoord;
    float occlusion_strength;
    int emissive_texture;
    int emissive_texcoord;
    float emissive_r;
    float emissive_g;
    float emissive_b;
    string alpha_mode;
    float alpha_cutoff;
    bool double_sided;
}

struct GlbTexture {
    string name;
    int sampler;
    int source;
}

struct GlbImage {
    string name;
    string uri;
    string mime_type;
    int buffer_view;
}

struct GlbSampler {
    int mag_filter;
    int min_filter;
    int wrap_s;
    int wrap_t;
}

struct GlbDocument {
    string path;
    string error;
    string asset_version;
    string generator;

    bool valid;
    int version;
    int declared_length;
    int file_size;
    int fd;

    // JSON is owned by this document.  BIN remains in the source file and is
    // read through fd on demand; bin_offset is an absolute file offset.
    char* json;
    int json_length;
    int bin_offset;
    int bin_length;

    // Lazy decoding: when true, glb_load() parses metadata only and leaves
    // primitive vertex/index data undecoded until glb_decode_*() is called.
    bool lazy_decode;

    int default_scene;
    string* extensions_used;
    int extensions_used_count;
    string* extensions_required;
    int extensions_required_count;

    GlbBuffer* buffers;
    int buffer_count;
    GlbBufferView* buffer_views;
    int buffer_view_count;
    GlbAccessor* accessors;
    int accessor_count;
    GlbScene* scenes;
    int scene_count;
    GlbNode* nodes;
    int node_count;
    GlbMesh* meshes;
    int mesh_count;
    GlbMaterial* materials;
    int material_count;
    GlbTexture* textures;
    int texture_count;
    GlbImage* images;
    int image_count;
    GlbSampler* samplers;
    int sampler_count;

    int decoded_primitive_count;
    int undecoded_primitive_count;

    // Scene bounds (computed by glb_compute_bounds()).
    bool has_bounds;
    float bounds_min_x;
    float bounds_min_y;
    float bounds_min_z;
    float bounds_max_x;
    float bounds_max_y;
    float bounds_max_z;
}

struct GlbViewer {
    GlbDocument* document;
    int width;
    int height;
    float* depth_buffer;
    char** texture_images;
    int* texture_attempted;
    int texture_root_addr;
    int texture_root_set;

    float center_x;
    float center_y;
    float center_z;
    float scale;
    float camera_distance;
    float yaw;
    float pitch;
    float initial_yaw;
    float initial_pitch;
    float move_x;
    float move_y;
    float move_z;
    int flipped;

    int triangle_budget;
    int last_triangles;
    int frame_count;
    int single_frame;
    string title;
    string screenshot_path;

    float light_dir_x;
    float light_dir_y;
    float light_dir_z;
    float light_intensity;
    float ambient_strength;
    float fov_scale;
}
