// ============================================================================
// Magnetar GLB loader - phase 1
// ============================================================================
// Loads a version-2 .glb file without a game engine.  JSON metadata is copied
// into memory; the BIN chunk stays in the source file and is read with seek()
// when accessors are decoded.  This keeps a large map from becoming a second
// 943 MB heap allocation.

use "glb_json.mg";

// Minimal Linux file ABI used only by this loader.  These are the same
// syscall-backed externs exposed by lib/file.mg, kept local so GLB parsing does
// not pull in unrelated file helpers.
extern fn sys_open(string path, int flags, int mode) -> int;
extern fn sys_close(int fd) -> int;
extern fn sys_read(int fd, char* buffer, int count) -> int;
extern fn sys_lseek(int fd, int offset, int whence) -> int;

const int GLB_FILE_READ = 0;
const int GLB_FILE_SEEK_SET = 0;
const int GLB_FILE_SEEK_CUR = 1;
const int GLB_FILE_SEEK_END = 2;

fn glb_file_open(string path) -> int {
    return sys_open(path, GLB_FILE_READ, 0);
}

fn glb_file_close(int fd) -> void {
    if (fd >= 0) { sys_close(fd); }
}

fn glb_file_seek(int fd, int offset, int whence) -> int {
    return sys_lseek(fd, offset, whence);
}

fn glb_file_read_bytes(int fd, char* buffer, int count) -> int {
    if (fd < 0 || count <= 0) { return 0; }
    return sys_read(fd, buffer, count);
}

fn glb_file_size(int fd) -> int {
    if (fd < 0) { return -1; }
    int current = sys_lseek(fd, 0, GLB_FILE_SEEK_CUR);
    int end = sys_lseek(fd, 0, GLB_FILE_SEEK_END);
    sys_lseek(fd, current, GLB_FILE_SEEK_SET);
    return end;
}

// -----------------------------------------------------------------------------
// Generic helpers
// -----------------------------------------------------------------------------

fn glb_assign_string(string previous, string value) -> string {
    char* prev_ptr = cast<char*>(previous);
    if (prev_ptr != null) {
        free(prev_ptr);
    }
    return value;
}

fn glb_vec2(float x, float y) -> GlbVec2 {
    GlbVec2 v;
    v.x = x;
    v.y = y;
    return v;
}

fn glb_vec3(float x, float y, float z) -> GlbVec3 {
    GlbVec3 v;
    v.x = x;
    v.y = y;
    v.z = z;
    return v;
}

fn glb_vec4(float x, float y, float z, float w) -> GlbVec4 {
    GlbVec4 v;
    v.x = x;
    v.y = y;
    v.z = z;
    v.w = w;
    return v;
}

fn glb_u8(char* data, int offset) -> int {
    return cast<int>(*(data + offset)) & 255;
}

fn glb_u16(char* data, int offset) -> int {
    return glb_u8(data, offset) | (glb_u8(data, offset + 1) << 8);
}

fn glb_u32(char* data, int offset) -> int {
    // Read as unsigned 32-bit. Magnetar int is 64-bit so the result stays
    // positive even when bit 31 is set (large files / UNSIGNED_INT indices).
    int b0 = glb_u8(data, offset);
    int b1 = glb_u8(data, offset + 1);
    int b2 = glb_u8(data, offset + 2);
    int b3 = glb_u8(data, offset + 3);
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
}

fn glb_i16(char* data, int offset) -> int {
    int value = glb_u16(data, offset);
    if (value >= 32768) { value = value - 65536; }
    return value;
}

fn glb_pow2(int exponent) -> float {
    float result = 1.0;
    int steps = exponent;
    if (steps < 0) {
        steps = 0 - steps;
        int negative_step = 0;
        while (negative_step < steps) {
            result = result * 0.5;
            negative_step = negative_step + 1;
        }
        return result;
    }
    int positive_step = 0;
    while (positive_step < steps) {
        result = result * 2.0;
        positive_step = positive_step + 1;
    }
    return result;
}

// glTF stores componentType 5126 as IEEE-754 binary32.  Magnetar's float is
// also binary32, but the current language has no json_value bit-cast primitive, so we
// decode the sign/exponent/mantissa explicitly.
fn glb_f32(char* data, int offset) -> float {
    int bits = glb_u32(data, offset);
    int sign = (bits >> 31) & 1;
    int exponent = (bits >> 23) & 255;
    int mantissa = bits & 8388607; // 0x7FFFFF
    float value = 0.0;

    if (exponent == 0) {
        if (mantissa != 0) {
            // Denormalized float32.
            value = cast<float>(mantissa) / 8388608.0 * glb_pow2(-126);
        }
    } else if (exponent == 255) {
        // Inf/NaN: keep loader stable by saturating to 0.0.
        value = 0.0;
    } else {
        value = (1.0 + cast<float>(mantissa) / 8388608.0)
            * glb_pow2(exponent - 127);
    }
    if (sign == 1) { value = 0.0 - value; }
    return value;
}

fn glb_component_size(int component_type) -> int {
    if (component_type == GLB_COMPONENT_BYTE || component_type == GLB_COMPONENT_UNSIGNED_BYTE) { return 1; }
    if (component_type == GLB_COMPONENT_SHORT || component_type == GLB_COMPONENT_UNSIGNED_SHORT) { return 2; }
    if (component_type == GLB_COMPONENT_UNSIGNED_INT || component_type == GLB_COMPONENT_FLOAT) { return 4; }
    return 0;
}

fn glb_type_components(string type) -> int {
    if (str_equals(type, "SCALAR")) { return 1; }
    if (str_equals(type, "VEC2")) { return 2; }
    if (str_equals(type, "VEC3")) { return 3; }
    if (str_equals(type, "VEC4")) { return 4; }
    if (str_equals(type, "MAT2")) { return 4; }
    if (str_equals(type, "MAT3")) { return 9; }
    if (str_equals(type, "MAT4")) { return 16; }
    return 0;
}

fn glb_component_as_float(char* data, int offset, int component_type, bool normalized) -> float {
    if (component_type == GLB_COMPONENT_FLOAT) {
        return glb_f32(data, offset);
    }

    int signed_value = 0;
    int unsigned_value = 0;
    if (component_type == GLB_COMPONENT_BYTE) {
        unsigned_value = glb_u8(data, offset);
        signed_value = unsigned_value;
        if (signed_value >= 128) { signed_value = signed_value - 256; }
        if (normalized) {
            float result = cast<float>(signed_value) / 127.0;
            if (result < -1.0) { result = -1.0; }
            return result;
        }
        return cast<float>(signed_value);
    }
    if (component_type == GLB_COMPONENT_UNSIGNED_BYTE) {
        unsigned_value = glb_u8(data, offset);
        if (normalized) { return cast<float>(unsigned_value) / 255.0; }
        return cast<float>(unsigned_value);
    }
    if (component_type == GLB_COMPONENT_SHORT) {
        signed_value = glb_i16(data, offset);
        if (normalized) {
            float result = cast<float>(signed_value) / 32767.0;
            if (result < -1.0) { result = -1.0; }
            return result;
        }
        return cast<float>(signed_value);
    }
    if (component_type == GLB_COMPONENT_UNSIGNED_SHORT) {
        unsigned_value = glb_u16(data, offset);
        if (normalized) { return cast<float>(unsigned_value) / 65535.0; }
        return cast<float>(unsigned_value);
    }
    if (component_type == GLB_COMPONENT_UNSIGNED_INT) {
        unsigned_value = glb_u32(data, offset);
        if (normalized) { return cast<float>(unsigned_value) / 4294967295.0; }
        return cast<float>(unsigned_value);
    }
    return 0.0;
}

fn glb_component_as_index(char* data, int offset, int component_type) -> int {
    if (component_type == GLB_COMPONENT_UNSIGNED_BYTE) { return glb_u8(data, offset); }
    if (component_type == GLB_COMPONENT_UNSIGNED_SHORT) { return glb_u16(data, offset); }
    if (component_type == GLB_COMPONENT_UNSIGNED_INT) { return glb_u32(data, offset); }
    return -1;
}

fn glb_read_exact(int fd, char* data, int count) -> bool {
    int total = 0;
    while (total < count) {
        int got = glb_file_read_bytes(fd, data + total, count - total);
        if (got <= 0) { return false; }
        total = total + got;
    }
    return true;
}

fn glb_range_inside(int offset, int length, int limit) -> bool {
    if (offset < 0 || length < 0 || limit < 0) { return false; }
    if (offset > limit) { return false; }
    return length <= limit - offset;
}

fn glb_set_error(GlbDocument* document, string message) -> void {
    document.error = glb_strdup(message);
    document.valid = false;
}

fn glb_buffer_init(GlbBuffer* buffer) -> void {
    buffer.byte_length = 0;
    buffer.uri = null;
}

fn glb_buffer_view_init(GlbBufferView* view) -> void {
    view.buffer = -1;
    view.byte_offset = 0;
    view.byte_length = 0;
    view.byte_stride = 0;
    view.target = 0;
}

fn glb_accessor_init(GlbAccessor* accessor) -> void {
    accessor.buffer_view = -1;
    accessor.byte_offset = 0;
    accessor.component_type = 0;
    accessor.normalized = false;
    accessor.count = 0;
    accessor.type = null;
    accessor.component_count = 0;
    accessor.component_size = 0;
    accessor.element_size = 0;
    accessor.has_min = false;
    accessor.has_max = false;
    accessor.min_values = null;
    accessor.max_values = null;
    accessor.value_count = 0;
    accessor.sparse = false;
}

fn glb_primitive_init(GlbPrimitive* primitive) -> void {
    primitive.position_accessor = -1;
    primitive.normal_accessor = -1;
    primitive.texcoord0_accessor = -1;
    primitive.indices_accessor = -1;
    primitive.material = -1;
    primitive.mode = GLB_MODE_TRIANGLES;
    primitive.vertices = null;
    primitive.vertex_count = 0;
    primitive.indices = null;
    primitive.index_count = 0;
    primitive.decoded = false;
    primitive.decode_error = null;
}

fn glb_mesh_init(GlbMesh* mesh) -> void {
    mesh.name = null;
    mesh.primitives = null;
    mesh.primitive_count = 0;
}

fn glb_node_init(GlbNode* node) -> void {
    node.name = null;
    node.mesh = -1;
    node.camera = -1;
    node.skin = -1;
    node.children = null;
    node.child_count = 0;
    node.translation_x = 0.0;
    node.translation_y = 0.0;
    node.translation_z = 0.0;
    node.rotation_x = 0.0;
    node.rotation_y = 0.0;
    node.rotation_z = 0.0;
    node.rotation_w = 1.0;
    node.scale_x = 1.0;
    node.scale_y = 1.0;
    node.scale_z = 1.0;
    node.has_matrix = false;
    node.matrix = null;
    node.world_matrix = null;
    node.has_world_matrix = false;
}

fn glb_scene_init(GlbScene* scene) -> void {
    scene.name = null;
    scene.nodes = null;
    scene.node_count = 0;
}

fn glb_material_init(GlbMaterial* material) -> void {
    material.name = null;
    material.base_color_r = 1.0;
    material.base_color_g = 1.0;
    material.base_color_b = 1.0;
    material.base_color_a = 1.0;
    material.metallic_factor = 1.0;
    material.roughness_factor = 1.0;
    material.base_color_texture = -1;
    material.metallic_roughness_texture = -1;
    material.normal_texture = -1;
    material.normal_texcoord = 0;
    material.normal_scale = 1.0;
    material.occlusion_texture = -1;
    material.occlusion_texcoord = 0;
    material.occlusion_strength = 1.0;
    material.emissive_texture = -1;
    material.emissive_texcoord = 0;
    material.emissive_r = 0.0;
    material.emissive_g = 0.0;
    material.emissive_b = 0.0;
    material.alpha_mode = null;
    material.alpha_cutoff = 0.5;
    material.double_sided = false;
}

fn glb_texture_init(GlbTexture* texture) -> void {
    texture.name = null;
    texture.sampler = -1;
    texture.source = -1;
}

fn glb_image_init(GlbImage* image) -> void {
    image.name = null;
    image.uri = null;
    image.mime_type = null;
    image.buffer_view = -1;
}

fn glb_sampler_init(GlbSampler* sampler) -> void {
    sampler.mag_filter = -1;
    sampler.min_filter = -1;
    sampler.wrap_s = 10497;
    sampler.wrap_t = 10497;
}

fn glb_document_init(GlbDocument* document) -> void {
    document.path = null;
    document.error = null;
    document.asset_version = null;
    document.generator = null;
    document.valid = false;
    document.version = 0;
    document.declared_length = 0;
    document.file_size = 0;
    document.fd = -1;
    document.json = null;
    document.json_length = 0;
    document.bin_offset = -1;
    document.bin_length = 0;
    document.lazy_decode = false;
    document.default_scene = -1;
    document.extensions_used = null;
    document.extensions_used_count = 0;
    document.extensions_required = null;
    document.extensions_required_count = 0;
    document.buffers = null;
    document.buffer_count = 0;
    document.buffer_views = null;
    document.buffer_view_count = 0;
    document.accessors = null;
    document.accessor_count = 0;
    document.scenes = null;
    document.scene_count = 0;
    document.nodes = null;
    document.node_count = 0;
    document.meshes = null;
    document.mesh_count = 0;
    document.materials = null;
    document.material_count = 0;
    document.textures = null;
    document.texture_count = 0;
    document.images = null;
    document.image_count = 0;
    document.samplers = null;
    document.sampler_count = 0;
    document.decoded_primitive_count = 0;
    document.undecoded_primitive_count = 0;
    document.has_bounds = false;
    document.bounds_min_x = 0.0;
    document.bounds_min_y = 0.0;
    document.bounds_min_z = 0.0;
    document.bounds_max_x = 0.0;
    document.bounds_max_y = 0.0;
    document.bounds_max_z = 0.0;
}

// -----------------------------------------------------------------------------
// JSON metadata extraction
// -----------------------------------------------------------------------------

fn glb_nested_int(string object, string parent_key, string child_key, int fallback) -> int {
    int owned = 0;
    string nested = glb_json_raw(object, parent_key, &owned);
    if (owned == 0) { return fallback; }
    int value = json_get_int(nested, child_key, fallback);
    glb_json_release(nested, owned);
    return value;
}

fn glb_nested_float(string object, string parent_key, string child_key, float fallback) -> float {
    int owned = 0;
    string nested = glb_json_raw(object, parent_key, &owned);
    if (owned == 0) { return fallback; }
    float value = glb_json_float(nested, child_key, fallback);
    glb_json_release(nested, owned);
    return value;
}

fn glb_parse_asset(GlbDocument* document, string root) -> void {
    int owned = 0;
    string asset = glb_json_raw(root, "asset", &owned);
    if (owned == 0) { return; }
    document.asset_version = glb_json_string(asset, "version");
    document.generator = glb_json_string(asset, "generator");
    glb_json_release(asset, owned);
}

fn glb_parse_extensions(GlbDocument* document, string root) -> void {
    int owned = 0;
    string json_value = glb_json_raw(root, "extensionsUsed", &owned);
    if (owned == 1) {
        string* used_values = null;
        document.extensions_used_count = glb_json_string_array(json_value, &used_values);
        document.extensions_used = used_values;
        glb_json_release(json_value, owned);
    }

    owned = 0;
    json_value = glb_json_raw(root, "extensionsRequired", &owned);
    if (owned == 1) {
        string* required_values = null;
        document.extensions_required_count = glb_json_string_array(json_value, &required_values);
        document.extensions_required = required_values;
        glb_json_release(json_value, owned);
    }
}

fn glb_parse_buffers(GlbDocument* document, string root) -> bool {
    int owned = 0;
    string json_value = glb_json_raw(root, "buffers", &owned);
    if (owned == 0) { return true; }
    int count = json_array_count(json_value);
    if (count > 0) {
        document.buffers = alloc<GlbBuffer>(count);
        if (document.buffers == null) {
            glb_json_release(json_value, owned);
            glb_set_error(document, "out of memory for glTF buffers");
            return false;
        }
        document.buffer_count = count;
        GlbBuffer* buffers = document.buffers;
        for (int i = 0; i < count; i = i + 1) {
            GlbBuffer* buffer_item = buffers + i * sizeof(GlbBuffer);
            glb_buffer_init(buffer_item);
        }
        for (int j = 0; j < count; j = j + 1) {
            string item = json_array_get_raw(json_value, j);
            GlbBuffer* buffer_item = buffers + j * sizeof(GlbBuffer);
            buffer_item.byte_length = json_get_int(item, "byteLength", 0);
            buffer_item.uri = glb_json_string(item, "uri");
            if (len(item) > 0) { free(cast<char*>(item)); }
        }
    }
    glb_json_release(json_value, owned);
    return true;
}

fn glb_parse_buffer_views(GlbDocument* document, string root) -> bool {
    int owned = 0;
    string json_value = glb_json_raw(root, "bufferViews", &owned);
    if (owned == 0) { return true; }
    int count = json_array_count(json_value);
    if (count > 0) {
        document.buffer_views = alloc<GlbBufferView>(count);
        if (document.buffer_views == null) {
            glb_json_release(json_value, owned);
            glb_set_error(document, "out of memory for glTF bufferViews");
            return false;
        }
        document.buffer_view_count = count;
        GlbBufferView* buffer_views = document.buffer_views;
        for (int i = 0; i < count; i = i + 1) {
            GlbBufferView* view_item = buffer_views + i * sizeof(GlbBufferView);
            glb_buffer_view_init(view_item);
        }
        for (int j = 0; j < count; j = j + 1) {
            string item = json_array_get_raw(json_value, j);
            GlbBufferView* view_item = buffer_views + j * sizeof(GlbBufferView);
            view_item.buffer = json_get_int(item, "buffer", -1);
            view_item.byte_offset = json_get_int(item, "byteOffset", 0);
            view_item.byte_length = json_get_int(item, "byteLength", 0);
            view_item.byte_stride = json_get_int(item, "byteStride", 0);
            view_item.target = json_get_int(item, "target", 0);
            if (len(item) > 0) { free(cast<char*>(item)); }
        }
    }
    glb_json_release(json_value, owned);
    return true;
}

fn glb_parse_accessors(GlbDocument* document, string root) -> bool {
    int owned = 0;
    string json_value = glb_json_raw(root, "accessors", &owned);
    if (owned == 0) { return true; }
    int count = json_array_count(json_value);
    if (count > 0) {
        document.accessors = alloc<GlbAccessor>(count);
        if (document.accessors == null) {
            glb_json_release(json_value, owned);
            glb_set_error(document, "out of memory for glTF accessors");
            return false;
        }
        document.accessor_count = count;
        GlbAccessor* accessors = document.accessors;
        for (int i = 0; i < count; i = i + 1) {
            GlbAccessor* accessor_item = accessors + i * sizeof(GlbAccessor);
            glb_accessor_init(accessor_item);
        }
        for (int j = 0; j < count; j = j + 1) {
            string item = json_array_get_raw(json_value, j);
            GlbAccessor* accessor = accessors + j * sizeof(GlbAccessor);
            accessor.buffer_view = json_get_int(item, "bufferView", -1);
            accessor.byte_offset = json_get_int(item, "byteOffset", 0);
            accessor.component_type = json_get_int(item, "componentType", 0);
            accessor.normalized = json_get_bool(item, "normalized", false);
            accessor.count = json_get_int(item, "count", 0);
            string type_value = glb_json_string(item, "type");
            // Accessor type strings are owned by the document and released
            // together with the accessor table.
            accessor.type = type_value;
            accessor.component_count = glb_type_components(accessor.type);
            accessor.component_size = glb_component_size(accessor.component_type);
            accessor.element_size = accessor.component_count * accessor.component_size;
            accessor.sparse = json_has_key(item, "sparse");

            int min_owned = 0;
            string min_raw = glb_json_raw(item, "min", &min_owned);
            if (min_owned == 1) {
                int min_count = json_array_count(min_raw);
                if (min_count > 0) {
                    // Magnetar mis-indexes pointer fields read straight from a
                    // struct, so decode into a local pointer before storing it.
                    float* min_values = alloc<float>(min_count);
                    if (min_values != null) {
                        glb_json_read_floats(min_raw, min_values, min_count);
                        accessor.min_values = min_values;
                        accessor.value_count = min_count;
                        accessor.has_min = true;
                    }
                }
                glb_json_release(min_raw, min_owned);
            }

            int max_owned = 0;
            string max_raw = glb_json_raw(item, "max", &max_owned);
            if (max_owned == 1) {
                int max_count = json_array_count(max_raw);
                if (max_count > 0) {
                    float* max_values = alloc<float>(max_count);
                    if (max_values != null) {
                        glb_json_read_floats(max_raw, max_values, max_count);
                        accessor.max_values = max_values;
                        if (max_count > accessor.value_count) { accessor.value_count = max_count; }
                        accessor.has_max = true;
                    }
                }
                glb_json_release(max_raw, max_owned);
            }
            if (len(item) > 0) { free(cast<char*>(item)); }
        }
    }
    glb_json_release(json_value, owned);
    return true;
}

fn glb_validate_buffer_accessors(GlbDocument* document) -> bool {
    if (document.buffer_count > 0 && document.buffers == null) {
        glb_set_error(document, "GLB buffer table is missing");
        return false;
    }
    if (document.buffer_view_count > 0 && document.buffer_views == null) {
        glb_set_error(document, "GLB bufferView table is missing");
        return false;
    }
    if (document.accessor_count > 0 && document.accessors == null) {
        glb_set_error(document, "GLB accessor table is missing");
        return false;
    }

    for (int i = 0; i < document.buffer_count; i = i + 1) {
        GlbBuffer* buffer = document.buffers + i * sizeof(GlbBuffer);
        if (buffer.byte_length < 0) {
            glb_set_error(document, "GLB buffer has a negative byteLength");
            return false;
        }
        if (i == 0 && len(buffer.uri) > 0) {
            glb_set_error(document, "GLB buffer 0 must be stored in the BIN chunk");
            return false;
        }
        if (i == 0 && buffer.byte_length > document.bin_length) {
            glb_set_error(document, "GLB buffer byteLength exceeds the BIN chunk");
            return false;
        }
    }

    for (int j = 0; j < document.buffer_view_count; j = j + 1) {
        GlbBufferView* view = document.buffer_views + j * sizeof(GlbBufferView);
        if (view.buffer < 0 || view.buffer >= document.buffer_count) {
            glb_set_error(document, "GLB bufferView references an invalid buffer");
            return false;
        }
        if (view.byte_offset < 0 || view.byte_length < 0) {
            glb_set_error(document, "GLB bufferView has a negative range");
            return false;
        }
        GlbBuffer* buffer = document.buffers + view.buffer * sizeof(GlbBuffer);
        if (!glb_range_inside(view.byte_offset, view.byte_length, buffer.byte_length)) {
            glb_set_error(document, "GLB bufferView is outside its buffer");
            return false;
        }
        if (view.buffer == 0
            && !glb_range_inside(view.byte_offset, view.byte_length, document.bin_length)) {
            glb_set_error(document, "GLB bufferView is outside the BIN chunk");
            return false;
        }
        if (view.byte_stride != 0
            && (view.byte_stride < 4 || view.byte_stride > 252
                || (view.byte_stride % 4) != 0)) {
            glb_set_error(document, "GLB bufferView has an invalid byteStride");
            return false;
        }
    }

    for (int k = 0; k < document.accessor_count; k = k + 1) {
        GlbAccessor* accessor = document.accessors + k * sizeof(GlbAccessor);
        if (accessor.component_size <= 0 || accessor.component_count <= 0
            || accessor.count < 0 || accessor.byte_offset < 0) {
            glb_set_error(document, "GLB accessor has invalid component metadata");
            return false;
        }
        if (accessor.sparse) {
            glb_set_error(document, "sparse GLB accessors are not supported");
            return false;
        }
        if (accessor.buffer_view < 0
            || accessor.buffer_view >= document.buffer_view_count) {
            glb_set_error(document, "GLB accessor references an invalid bufferView");
            return false;
        }

        GlbBufferView* view = document.buffer_views
            + accessor.buffer_view * sizeof(GlbBufferView);
        int row_stride = view.byte_stride;
        if (row_stride == 0) { row_stride = accessor.element_size; }
        if (row_stride < accessor.element_size || row_stride <= 0) {
            glb_set_error(document, "GLB accessor stride is smaller than its element");
            return false;
        }
        int needed = 0;
        if (accessor.count > 0) {
            // Check for integer overflow in the computation (cap count to safe range)
            if (accessor.count > 65536) {
                glb_set_error(document, "GLB accessor count exceeds safe limit");
                return false;
            }
            needed = (accessor.count - 1) * row_stride + accessor.element_size;
        }
        if (!glb_range_inside(accessor.byte_offset, needed, view.byte_length)) {
            glb_set_error(document, "GLB accessor data is outside its bufferView");
            return false;
        }
    }
    return true;
}

// Images are parsed after the buffer tables, so their bufferView references are
// validated separately once glb_parse_images() has filled the table.
fn glb_validate_images(GlbDocument* document) -> bool {
    for (int img_i = 0; img_i < document.image_count; img_i = img_i + 1) {
        GlbImage* image = document.images + img_i * sizeof(GlbImage);
        if (image.buffer_view >= document.buffer_view_count) {
            glb_set_error(document, "GLB image references an invalid bufferView");
            return false;
        }
        if (image.buffer_view >= 0) {
            GlbBufferView* image_view = document.buffer_views
                + image.buffer_view * sizeof(GlbBufferView);
            if (image_view.buffer < 0 || image_view.buffer >= document.buffer_count) {
                glb_set_error(document, "GLB image bufferView references an invalid buffer");
                return false;
            }
        }
    }
    return true;
}

fn glb_parse_scenes(GlbDocument* document, string root) -> bool {
    int owned = 0;
    string json_value = glb_json_raw(root, "scenes", &owned);
    if (owned == 0) { return true; }
    int count = json_array_count(json_value);
    if (count > 0) {
        document.scenes = alloc<GlbScene>(count);
        if (document.scenes == null) {
            glb_json_release(json_value, owned);
            glb_set_error(document, "out of memory for glTF scenes");
            return false;
        }
        document.scene_count = count;
        GlbScene* scenes = document.scenes;
        for (int i = 0; i < count; i = i + 1) {
            GlbScene* scene_item = scenes + i * sizeof(GlbScene);
            glb_scene_init(scene_item);
        }
        for (int j = 0; j < count; j = j + 1) {
            string item = json_array_get_raw(json_value, j);
            GlbScene* scene = scenes + j * sizeof(GlbScene);
            scene.name = glb_json_string(item, "name");
            int nodes_owned = 0;
            string nodes_raw = glb_json_raw(item, "nodes", &nodes_owned);
            if (nodes_owned == 1) {
                int node_count = json_array_count(nodes_raw);
                if (node_count > 0) {
                    scene.nodes = alloc<int>(node_count);
                    if (scene.nodes != null) {
                        scene.node_count = glb_json_read_ints(nodes_raw, scene.nodes, node_count);
                    }
                }
                glb_json_release(nodes_raw, nodes_owned);
            }
            if (len(item) > 0) { free(cast<char*>(item)); }
        }
    }
    glb_json_release(json_value, owned);
    return true;
}

fn glb_parse_nodes(GlbDocument* document, string root) -> bool {
    int owned = 0;
    string json_value = glb_json_root_raw(root, "nodes", &owned);
    if (owned == 0) { return true; }
    int count = json_array_count(json_value);
    if (count > 0) {
        document.nodes = alloc<GlbNode>(count);
        if (document.nodes == null) {
            glb_json_release(json_value, owned);
            glb_set_error(document, "out of memory for glTF nodes");
            return false;
        }
        document.node_count = count;
        GlbNode* nodes = document.nodes;
        for (int i = 0; i < count; i = i + 1) {
            GlbNode* node_item = nodes + i * sizeof(GlbNode);
            glb_node_init(node_item);
        }
        for (int j = 0; j < count; j = j + 1) {
            string item = json_array_get_raw(json_value, j);
            GlbNode* node = nodes + j * sizeof(GlbNode);
            node.name = glb_json_string(item, "name");
            node.mesh = json_get_int(item, "mesh", -1);
            node.camera = json_get_int(item, "camera", -1);
            node.skin = json_get_int(item, "skin", -1);
            GlbVec3 translation = glb_json_vec3(item, "translation", glb_vec3(0.0, 0.0, 0.0));
            node.translation_x = translation.x;
            node.translation_y = translation.y;
            node.translation_z = translation.z;
            GlbVec4 rotation = glb_json_vec4(item, "rotation", glb_vec4(0.0, 0.0, 0.0, 1.0));
            node.rotation_x = rotation.x;
            node.rotation_y = rotation.y;
            node.rotation_z = rotation.z;
            node.rotation_w = rotation.w;
            GlbVec3 scale = glb_json_vec3(item, "scale", glb_vec3(1.0, 1.0, 1.0));
            node.scale_x = scale.x;
            node.scale_y = scale.y;
            node.scale_z = scale.z;
            int has_matrix = 0;
            node.matrix = glb_json_matrix(item, "matrix", &has_matrix);
            node.has_matrix = has_matrix == 1;

            int children_owned = 0;
            string children_raw = glb_json_raw(item, "children", &children_owned);
            if (children_owned == 1) {
                int child_count = json_array_count(children_raw);
                if (child_count > 0) {
                    node.children = alloc<int>(child_count);
                    if (node.children != null) {
                        node.child_count = glb_json_read_ints(children_raw, node.children, child_count);
                    }
                }
                glb_json_release(children_raw, children_owned);
            }
            if (len(item) > 0) { free(cast<char*>(item)); }
        }
    }
    glb_json_release(json_value, owned);
    return true;
}

fn glb_parse_materials(GlbDocument* document, string root) -> bool {
    int owned = 0;
    string json_value = glb_json_raw(root, "materials", &owned);
    if (owned == 0) { return true; }
    int count = json_array_count(json_value);
    if (count > 0) {
        document.materials = alloc<GlbMaterial>(count);
        if (document.materials == null) {
            glb_json_release(json_value, owned);
            glb_set_error(document, "out of memory for glTF materials");
            return false;
        }
        document.material_count = count;
        GlbMaterial* materials = document.materials;
        for (int i = 0; i < count; i = i + 1) {
            GlbMaterial* material_item = materials + i * sizeof(GlbMaterial);
            glb_material_init(material_item);
        }
        for (int j = 0; j < count; j = j + 1) {
            string item = json_array_get_raw(json_value, j);
            GlbMaterial* material = materials + j * sizeof(GlbMaterial);
            material.name = glb_json_string(item, "name");

            int pbr_owned = 0;
            string pbr = glb_json_raw(item, "pbrMetallicRoughness", &pbr_owned);
            if (pbr_owned == 1) {
                GlbVec4 base_color = glb_json_vec4(pbr, "baseColorFactor", glb_vec4(1.0, 1.0, 1.0, 1.0));
                material.base_color_r = base_color.x;
                material.base_color_g = base_color.y;
                material.base_color_b = base_color.z;
                material.base_color_a = base_color.w;
                material.metallic_factor = glb_json_float(pbr, "metallicFactor", 1.0);
                material.roughness_factor = glb_json_float(pbr, "roughnessFactor", 1.0);
                material.base_color_texture = glb_nested_int(pbr, "baseColorTexture", "index", -1);
                material.metallic_roughness_texture = glb_nested_int(pbr, "metallicRoughnessTexture", "index", -1);
                glb_json_release(pbr, pbr_owned);
            }

            material.normal_texture = glb_nested_int(item, "normalTexture", "index", -1);
            material.normal_texcoord = glb_nested_int(item, "normalTexture", "texCoord", 0);
            material.normal_scale = glb_nested_float(item, "normalTexture", "scale", 1.0);
            material.occlusion_texture = glb_nested_int(item, "occlusionTexture", "index", -1);
            material.occlusion_texcoord = glb_nested_int(item, "occlusionTexture", "texCoord", 0);
            material.occlusion_strength = glb_nested_float(item, "occlusionTexture", "strength", 1.0);
            material.emissive_texture = glb_nested_int(item, "emissiveTexture", "index", -1);
            material.emissive_texcoord = glb_nested_int(item, "emissiveTexture", "texCoord", 0);
            GlbVec3 emissive = glb_json_vec3(item, "emissiveFactor", glb_vec3(0.0, 0.0, 0.0));
            material.emissive_r = emissive.x;
            material.emissive_g = emissive.y;
            material.emissive_b = emissive.z;
            material.alpha_mode = glb_json_string(item, "alphaMode");
            if (len(material.alpha_mode) == 0) {
                material.alpha_mode = glb_strdup("OPAQUE");
            }
            material.alpha_cutoff = glb_json_float(item, "alphaCutoff", 0.5);
            material.double_sided = json_get_bool(item, "doubleSided", false);
            if (len(item) > 0) { free(cast<char*>(item)); }
        }
    }
    glb_json_release(json_value, owned);
    return true;
}

fn glb_parse_textures(GlbDocument* document, string root) -> bool {
    int owned = 0;
    string json_value = glb_json_raw(root, "textures", &owned);
    if (owned == 0) { return true; }
    int count = json_array_count(json_value);
    if (count > 0) {
        document.textures = alloc<GlbTexture>(count);
        if (document.textures == null) {
            glb_json_release(json_value, owned);
            glb_set_error(document, "out of memory for glTF textures");
            return false;
        }
        document.texture_count = count;
        GlbTexture* textures = document.textures;
        for (int i = 0; i < count; i = i + 1) {
            GlbTexture* texture_item = textures + i * sizeof(GlbTexture);
            glb_texture_init(texture_item);
        }
        for (int j = 0; j < count; j = j + 1) {
            string item = json_array_get_raw(json_value, j);
            GlbTexture* texture_item = textures + j * sizeof(GlbTexture);
            texture_item.name = glb_json_string(item, "name");
            texture_item.sampler = json_get_int(item, "sampler", -1);
            texture_item.source = json_get_int(item, "source", -1);
            if (len(item) > 0) { free(cast<char*>(item)); }
        }
    }
    glb_json_release(json_value, owned);
    return true;
}

fn glb_parse_images(GlbDocument* document, string root) -> bool {
    int owned = 0;
    string json_value = glb_json_raw(root, "images", &owned);
    if (owned == 0) { return true; }
    int count = json_array_count(json_value);
    if (count > 0) {
        document.images = alloc<GlbImage>(count);
        if (document.images == null) {
            glb_json_release(json_value, owned);
            glb_set_error(document, "out of memory for glTF images");
            return false;
        }
        document.image_count = count;
        GlbImage* images = document.images;
        for (int i = 0; i < count; i = i + 1) {
            GlbImage* image_item = images + i * sizeof(GlbImage);
            glb_image_init(image_item);
        }
        for (int j = 0; j < count; j = j + 1) {
            string item = json_array_get_raw(json_value, j);
            GlbImage* image_item = images + j * sizeof(GlbImage);
            image_item.name = glb_json_string(item, "name");
            image_item.uri = glb_json_string(item, "uri");
            image_item.mime_type = glb_json_string(item, "mimeType");
            image_item.buffer_view = json_get_int(item, "bufferView", -1);
            if (len(item) > 0) { free(cast<char*>(item)); }
        }
    }
    glb_json_release(json_value, owned);
    return true;
}

fn glb_parse_samplers(GlbDocument* document, string root) -> bool {
    int owned = 0;
    string json_value = glb_json_raw(root, "samplers", &owned);
    if (owned == 0) { return true; }
    int count = json_array_count(json_value);
    if (count > 0) {
        document.samplers = alloc<GlbSampler>(count);
        if (document.samplers == null) {
            glb_json_release(json_value, owned);
            glb_set_error(document, "out of memory for glTF samplers");
            return false;
        }
        document.sampler_count = count;
        GlbSampler* samplers = document.samplers;
        for (int i = 0; i < count; i = i + 1) {
            GlbSampler* sampler_item = samplers + i * sizeof(GlbSampler);
            glb_sampler_init(sampler_item);
        }
        for (int j = 0; j < count; j = j + 1) {
            string item = json_array_get_raw(json_value, j);
            GlbSampler* sampler_item = samplers + j * sizeof(GlbSampler);
            sampler_item.mag_filter = json_get_int(item, "magFilter", -1);
            sampler_item.min_filter = json_get_int(item, "minFilter", -1);
            sampler_item.wrap_s = json_get_int(item, "wrapS", 10497);
            sampler_item.wrap_t = json_get_int(item, "wrapT", 10497);
            if (len(item) > 0) { free(cast<char*>(item)); }
        }
    }
    glb_json_release(json_value, owned);
    return true;
}

fn glb_primitive_set_error(GlbPrimitive* primitive, string message) -> void {
    if (primitive.vertices != null) {
        free(primitive.vertices);
        primitive.vertices = null;
    }
    if (primitive.indices != null) {
        free(primitive.indices);
        primitive.indices = null;
    }
    primitive.vertex_count = 0;
    primitive.index_count = 0;
    primitive.decoded = false;
    primitive.decode_error = glb_strdup(message);
}

fn glb_parse_meshes(GlbDocument* document, string root) -> bool {
    int owned = 0;
    string json_value = glb_json_raw(root, "meshes", &owned);
    if (owned == 0) { return true; }
    int count = json_array_count(json_value);
    if (count > 0) {
        document.meshes = alloc<GlbMesh>(count);
        if (document.meshes == null) {
            glb_json_release(json_value, owned);
            glb_set_error(document, "out of memory for glTF meshes");
            return false;
        }
        document.mesh_count = count;
        GlbMesh* meshes = document.meshes;
        for (int i = 0; i < count; i = i + 1) {
            GlbMesh* mesh_item = meshes + i * sizeof(GlbMesh);
            glb_mesh_init(mesh_item);
        }
        for (int j = 0; j < count; j = j + 1) {
            string item = json_array_get_raw(json_value, j);
            GlbMesh* mesh = meshes + j * sizeof(GlbMesh);
            mesh.name = glb_json_string(item, "name");

            int primitives_owned = 0;
            string primitives_raw = glb_json_raw(item, "primitives", &primitives_owned);
            if (primitives_owned == 1) {
                int primitive_count = json_array_count(primitives_raw);
                if (primitive_count > 0) {
                    mesh.primitives = alloc<GlbPrimitive>(primitive_count);
                    if (mesh.primitives != null) {
                        mesh.primitive_count = primitive_count;
                        GlbPrimitive* primitives = mesh.primitives;
                        for (int k = 0; k < primitive_count; k = k + 1) {
                            GlbPrimitive* primitive_item = primitives + k * sizeof(GlbPrimitive);
                            glb_primitive_init(primitive_item);
                        }
                        for (int k2 = 0; k2 < primitive_count; k2 = k2 + 1) {
                            string primitive_raw = json_array_get_raw(primitives_raw, k2);
                            GlbPrimitive* primitive = primitives + k2 * sizeof(GlbPrimitive);
                            primitive.indices_accessor = json_get_int(primitive_raw, "indices", -1);
                            primitive.material = json_get_int(primitive_raw, "material", -1);
                            primitive.mode = json_get_int(primitive_raw, "mode", GLB_MODE_TRIANGLES);

                            int attributes_owned = 0;
                            string attributes = glb_json_raw(primitive_raw, "attributes", &attributes_owned);
                            if (attributes_owned == 1) {
                                primitive.position_accessor = json_get_int(attributes, "POSITION", -1);
                                primitive.normal_accessor = json_get_int(attributes, "NORMAL", -1);
                                primitive.texcoord0_accessor = json_get_int(attributes, "TEXCOORD_0", -1);
                                glb_json_release(attributes, attributes_owned);
                            }
                            // Lazy decode: keep metadata only during load to avoid
                            // large CPU/memory spikes on big scenes. Call
                            // glb_decode_primitives()/glb_build_primitive() on demand.
                            if (!document.lazy_decode) {
                                glb_build_primitive(document, primitive);
                                if (primitive.decoded) { document.decoded_primitive_count = document.decoded_primitive_count + 1; }
                                else { document.undecoded_primitive_count = document.undecoded_primitive_count + 1; }
                            } else {
                                document.undecoded_primitive_count = document.undecoded_primitive_count + 1;
                            }
                            if (len(primitive_raw) > 0) { free(cast<char*>(primitive_raw)); }
                        }
                    }
                }
                glb_json_release(primitives_raw, primitives_owned);
            }
            if (len(item) > 0) { free(cast<char*>(item)); }
        }
    }
    glb_json_release(json_value, owned);
    return true;
}

fn glb_parse_metadata(GlbDocument* document) -> bool {
    if (document.json == null || document.json_length <= 0) {
        glb_set_error(document, "GLB JSON chunk is empty");
        return false;
    }
    string root = cast<string>(document.json);
    if (!json_is_valid(root)) {
        glb_set_error(document, "GLB JSON chunk is invalid");
        return false;
    }

    glb_parse_asset(document, root);
    document.default_scene = json_get_int(root, "scene", -1);
    glb_parse_extensions(document, root);

    if (!glb_parse_buffers(document, root)) { return false; }
    if (!glb_parse_buffer_views(document, root)) { return false; }
    if (!glb_parse_accessors(document, root)) { return false; }
    if (!glb_validate_buffer_accessors(document)) { return false; }
    if (!glb_parse_scenes(document, root)) { return false; }
    if (!glb_parse_nodes(document, root)) { return false; }
    if (!glb_parse_materials(document, root)) { return false; }
    if (!glb_parse_textures(document, root)) { return false; }
    if (!glb_parse_images(document, root)) { return false; }
    if (!glb_validate_images(document)) { return false; }
    if (!glb_parse_samplers(document, root)) { return false; }
    if (!glb_parse_meshes(document, root)) { return false; }
    return true;
}

// -----------------------------------------------------------------------------
// BIN/accessor decoding
// -----------------------------------------------------------------------------

fn glb_accessor_window(GlbDocument* document, GlbAccessor* accessor,
                       int* absolute_offset, int* stride, int* required_bytes) -> bool {
    if (document == null || accessor == null || document.fd < 0) { return false; }
    if (document.bin_offset < 0 || document.bin_length <= 0) { return false; }
    if (accessor.sparse) { return false; }
    if (accessor.buffer_view < 0 || accessor.buffer_view >= document.buffer_view_count) { return false; }
    if (accessor.component_size <= 0 || accessor.component_count <= 0) { return false; }
    if (accessor.count < 0 || accessor.byte_offset < 0) { return false; }

    GlbBufferView* buffer_views = document.buffer_views;
    GlbBufferView* view = buffer_views + accessor.buffer_view * sizeof(GlbBufferView);
    if (view.buffer < 0 || view.buffer >= document.buffer_count) { return false; }
    if (view.buffer != 0) { return false; }
    GlbBuffer* buffers = document.buffers;
    GlbBuffer* source_buffer = buffers + view.buffer * sizeof(GlbBuffer);
    if (len(source_buffer.uri) > 0) { return false; }
    if (view.byte_offset < 0 || view.byte_length < 0) { return false; }
    if (!glb_range_inside(accessor.byte_offset, 0, view.byte_length)) { return false; }
    if (accessor.byte_offset > view.byte_length) { return false; }

    int row_stride = view.byte_stride;
    if (row_stride == 0) { row_stride = accessor.element_size; }
    if (row_stride < accessor.element_size || row_stride <= 0) { return false; }

    int needed = 0;
    if (accessor.count > 0) {
        needed = (accessor.count - 1) * row_stride + accessor.element_size;
    }
    if (!glb_range_inside(accessor.byte_offset, needed, view.byte_length)) { return false; }
    if (!glb_range_inside(view.byte_offset, view.byte_length, document.bin_length)) { return false; }

    int relative = view.byte_offset + accessor.byte_offset;
    if (!glb_range_inside(relative, needed, document.bin_length)) { return false; }
    *absolute_offset = document.bin_offset + relative;
    *stride = row_stride;
    *required_bytes = needed;
    return true;
}

fn glb_read_accessor_bytes(GlbDocument* document, GlbAccessor* accessor,
                           int* stride) -> char* {
    *stride = 0;
    int absolute_offset = 0;
    int required = 0;
    if (!glb_accessor_window(document, accessor, &absolute_offset, stride, &required)) {
        return null;
    }
    if (required == 0) { return null; }
    char* data = alloc<char>(required);
    if (data == null) { return null; }
    if (glb_file_seek(document.fd, absolute_offset, GLB_FILE_SEEK_SET) < 0
        || !glb_read_exact(document.fd, data, required)) {
        free(data);
        return null;
    }
    return data;
}

fn glb_decode_vec3(GlbDocument* document, GlbAccessor* accessor,
                   GlbVec3* output, int output_count) -> bool {
    if (accessor == null || output == null) { return false; }
    if (accessor.component_count < 3 || accessor.count < 0) { return false; }
    if (output_count > accessor.count) { output_count = accessor.count; }
    int stride = 0;
    char* data = glb_read_accessor_bytes(document, accessor, &stride);
    if (data == null) { return false; }
    for (int i = 0; i < output_count; i = i + 1) {
        float x_value = glb_component_as_float(data, i * stride, accessor.component_type, accessor.normalized);
        float y_value = glb_component_as_float(data, i * stride + accessor.component_size, accessor.component_type, accessor.normalized);
        float z_value = glb_component_as_float(data, i * stride + accessor.component_size * 2, accessor.component_type, accessor.normalized);
        GlbVec3* destination = output + i * sizeof(GlbVec3);
        destination.x = x_value;
        destination.y = y_value;
        destination.z = z_value;
    }
    if (data != null) { free(data); }
    return true;
}

fn glb_decode_vec2(GlbDocument* document, GlbAccessor* accessor,
                   GlbVec2* output, int output_count) -> bool {
    if (accessor == null || output == null) { return false; }
    if (accessor.component_count < 2 || accessor.count < 0) { return false; }
    if (output_count > accessor.count) { output_count = accessor.count; }
    int stride = 0;
    char* data = glb_read_accessor_bytes(document, accessor, &stride);
    if (data == null) { return false; }
    for (int i = 0; i < output_count; i = i + 1) {
        float x_value = glb_component_as_float(data, i * stride, accessor.component_type, accessor.normalized);
        float y_value = glb_component_as_float(data, i * stride + accessor.component_size, accessor.component_type, accessor.normalized);
        GlbVec2* destination = output + i * sizeof(GlbVec2);
        destination.x = x_value;
        destination.y = y_value;
    }
    if (data != null) { free(data); }
    return true;
}

fn glb_decode_indices(GlbDocument* document, GlbAccessor* accessor,
                      int* output, int output_count) -> bool {
    if (accessor == null || output == null) { return false; }
    if (accessor.component_count != 1 || accessor.count < 0) { return false; }
    if (accessor.component_type != GLB_COMPONENT_UNSIGNED_BYTE
        && accessor.component_type != GLB_COMPONENT_UNSIGNED_SHORT
        && accessor.component_type != GLB_COMPONENT_UNSIGNED_INT) {
        return false;
    }
    if (output_count > accessor.count) { output_count = accessor.count; }
    int stride = 0;
    char* data = glb_read_accessor_bytes(document, accessor, &stride);
    if (data == null) { return false; }
    for (int i = 0; i < output_count; i = i + 1) {
        output[i] = glb_component_as_index(data, i * stride, accessor.component_type);
        if (output[i] < 0) {
            free(data);
            return false;
        }
    }
    if (data != null) { free(data); }
    return true;
}

fn glb_build_primitive(GlbDocument* document, GlbPrimitive* primitive) -> void {
    if (primitive == null) { return; }
    if (primitive.position_accessor < 0
        || primitive.position_accessor >= document.accessor_count) {
        glb_primitive_set_error(primitive, "primitive has no valid POSITION accessor");
        return;
    }

    GlbAccessor* accessors = document.accessors;
    GlbAccessor* position = accessors + primitive.position_accessor * sizeof(GlbAccessor);
    if (!str_equals(position.type, "VEC3") || position.component_count < 3
        || position.count < 0) {
        glb_primitive_set_error(primitive, "POSITION accessor is not a VEC3");
        return;
    }

    primitive.vertex_count = position.count;
    if (primitive.vertex_count > 0) {
        primitive.vertices = alloc<GlbVertex>(primitive.vertex_count);
        if (primitive.vertices == null) {
            glb_primitive_set_error(primitive, "out of memory for primitive vertices");
            return;
        }
    }
    for (int i = 0; i < primitive.vertex_count; i = i + 1) {
        GlbVertex* vertex = primitive.vertices + i * sizeof(GlbVertex);
        vertex.position_x = 0.0;
        vertex.position_y = 0.0;
        vertex.position_z = 0.0;
        vertex.normal_x = 0.0;
        vertex.normal_y = 1.0;
        vertex.normal_z = 0.0;
        vertex.uv_x = 0.0;
        vertex.uv_y = 0.0;
    }
    if (primitive.vertex_count > 0) {
        GlbVec3* positions = alloc<GlbVec3>(primitive.vertex_count);
        if (positions == null
            || !glb_decode_vec3(document, position, positions, primitive.vertex_count)) {
            if (positions != null) { free(positions); }
            glb_primitive_set_error(primitive, "cannot read POSITION accessor");
            return;
        }
        for (int p0 = 0; p0 < primitive.vertex_count; p0 = p0 + 1) {
            GlbVertex* vertex = primitive.vertices + p0 * sizeof(GlbVertex);
            GlbVec3* source = positions + p0 * sizeof(GlbVec3);
            vertex.position_x = source.x;
            vertex.position_y = source.y;
            vertex.position_z = source.z;
        }
        free(positions);
    }

    if (primitive.normal_accessor >= 0) {
        if (primitive.normal_accessor >= document.accessor_count) {
            glb_primitive_set_error(primitive, "NORMAL accessor index is out of range");
            return;
        }
        GlbAccessor* normal = accessors + primitive.normal_accessor * sizeof(GlbAccessor);
        GlbVec3* normals = null;
        if (primitive.vertex_count > 0) { normals = alloc<GlbVec3>(primitive.vertex_count); }
        if (!str_equals(normal.type, "VEC3")
            || (primitive.vertex_count > 0 && (normals == null
                || !glb_decode_vec3(document, normal, normals, primitive.vertex_count)))) {
            if (normals != null) { free(normals); }
            glb_primitive_set_error(primitive, "cannot read NORMAL accessor");
            return;
        }
        if (normals != null) {
            for (int n0 = 0; n0 < primitive.vertex_count; n0 = n0 + 1) {
                GlbVertex* vertex = primitive.vertices + n0 * sizeof(GlbVertex);
                GlbVec3* source = normals + n0 * sizeof(GlbVec3);
                vertex.normal_x = source.x;
                vertex.normal_y = source.y;
                vertex.normal_z = source.z;
            }
            free(normals);
        }
    }

    if (primitive.texcoord0_accessor >= 0) {
        if (primitive.texcoord0_accessor >= document.accessor_count) {
            glb_primitive_set_error(primitive, "TEXCOORD_0 accessor index is out of range");
            return;
        }
        GlbAccessor* uv = accessors + primitive.texcoord0_accessor * sizeof(GlbAccessor);
        GlbVec2* uvs = null;
        if (primitive.vertex_count > 0) { uvs = alloc<GlbVec2>(primitive.vertex_count); }
        if (!str_equals(uv.type, "VEC2")
            || (primitive.vertex_count > 0 && (uvs == null
                || !glb_decode_vec2(document, uv, uvs, primitive.vertex_count)))) {
            if (uvs != null) { free(uvs); }
            glb_primitive_set_error(primitive, "cannot read TEXCOORD_0 accessor");
            return;
        }
        if (uvs != null) {
            for (int u0 = 0; u0 < primitive.vertex_count; u0 = u0 + 1) {
                GlbVertex* vertex = primitive.vertices + u0 * sizeof(GlbVertex);
                GlbVec2* source = uvs + u0 * sizeof(GlbVec2);
                vertex.uv_x = source.x;
                vertex.uv_y = source.y;
            }
            free(uvs);
        }
    }

    if (primitive.indices_accessor >= 0) {
        if (primitive.indices_accessor >= document.accessor_count) {
            glb_primitive_set_error(primitive, "indices accessor index is out of range");
            return;
        }
        GlbAccessor* indices = accessors + primitive.indices_accessor * sizeof(GlbAccessor);
        primitive.index_count = indices.count;
        if (primitive.index_count > 0) {
            primitive.indices = alloc<int>(primitive.index_count);
            if (primitive.indices == null
                || !glb_decode_indices(document, indices, primitive.indices,
                                       primitive.index_count)) {
                if (primitive.indices != null) {
                    free(primitive.indices);
                    primitive.indices = null;
                }
                primitive.index_count = 0;
                glb_primitive_set_error(primitive, "cannot read indices accessor (invalid or out-of-bounds)");
                return;
            }
        }
    } else {
        primitive.index_count = primitive.vertex_count;
            if (primitive.index_count > 0) {
                primitive.indices = alloc<int>(primitive.index_count);
                int* generated_indices = primitive.indices;
                if (generated_indices == null) {
                    glb_primitive_set_error(primitive, "out of memory for generated indices");
                    return;
                }
                for (int j = 0; j < primitive.index_count; j = j + 1) {
                    generated_indices[j] = j;
                }
            }
    }
    primitive.decoded = true;
    primitive.decode_error = glb_strdup("");
}

fn glb_build_primitive_positions_only(GlbDocument* document, GlbPrimitive* primitive) -> void {
    if (primitive == null) { return; }
    if (primitive.position_accessor < 0
        || primitive.position_accessor >= document.accessor_count) {
        glb_primitive_set_error(primitive, "primitive has no valid POSITION accessor");
        return;
    }

    GlbAccessor* accessors = document.accessors;
    GlbAccessor* position = accessors + primitive.position_accessor * sizeof(GlbAccessor);
    if (!str_equals(position.type, "VEC3") || position.component_count < 3
        || position.count < 0) {
        glb_primitive_set_error(primitive, "POSITION accessor is not a VEC3");
        return;
    }

    primitive.vertex_count = position.count;
    if (primitive.vertex_count > 0) {
        primitive.vertices = alloc<GlbVertex>(primitive.vertex_count);
        if (primitive.vertices == null) {
            glb_primitive_set_error(primitive, "out of memory for primitive vertices");
            return;
        }
    }
    for (int i = 0; i < primitive.vertex_count; i = i + 1) {
        GlbVertex* vertex = primitive.vertices + i * sizeof(GlbVertex);
        vertex.position_x = 0.0;
        vertex.position_y = 0.0;
        vertex.position_z = 0.0;
        vertex.normal_x = 0.0;
        vertex.normal_y = 1.0;
        vertex.normal_z = 0.0;
        vertex.uv_x = 0.0;
        vertex.uv_y = 0.0;
    }
    if (primitive.vertex_count > 0) {
        GlbVec3* positions = alloc<GlbVec3>(primitive.vertex_count);
        if (positions == null
            || !glb_decode_vec3(document, position, positions, primitive.vertex_count)) {
            if (positions != null) { free(positions); }
            if (primitive.vertices != null) {
                free(primitive.vertices);
                primitive.vertices = null;
            }
            primitive.vertex_count = 0;
            glb_primitive_set_error(primitive, "cannot read POSITION accessor");
            return;
        }
        for (int p0 = 0; p0 < primitive.vertex_count; p0 = p0 + 1) {
            GlbVertex* vertex = primitive.vertices + p0 * sizeof(GlbVertex);
            GlbVec3* source = positions + p0 * sizeof(GlbVec3);
            vertex.position_x = source.x;
            vertex.position_y = source.y;
            vertex.position_z = source.z;
        }
        free(positions);
    }

    primitive.index_count = primitive.vertex_count;
    if (primitive.index_count > 0) {
        primitive.indices = alloc<int>(primitive.index_count);
        if (primitive.indices != null) {
            int* generated_indices = primitive.indices;
            if (generated_indices == null) {
                glb_primitive_set_error(primitive, "out of memory for generated indices");
                return;
            }
            for (int j = 0; j < primitive.index_count; j = j + 1) {
                generated_indices[j] = j;
            }
        }
    } else {
        primitive.index_count = 0;
        primitive.indices = null;
    }

    primitive.decoded = true;
    primitive.decode_error = glb_strdup("");
}

// -----------------------------------------------------------------------------
// GLB container reader
// -----------------------------------------------------------------------------

fn glb_read_chunks(GlbDocument* document) -> bool {
    char* header = alloc<char>(12);
    if (header == null) {
        glb_set_error(document, "out of memory while reading GLB header");
        return false;
    }
    if (!glb_read_exact(document.fd, header, 12)) {
        free(header);
        glb_set_error(document, "failed to read GLB header");
        return false;
    }

    int magic = glb_u32(header, 0);
    document.version = glb_u32(header, 4);
    document.declared_length = glb_u32(header, 8);
    free(header);

    if (magic != GLB_MAGIC) {
        glb_set_error(document, "invalid GLB magic; expected glTF");
        return false;
    }
    if (document.version != 2) {
        glb_set_error(document, "unsupported GLB version; expected version 2");
        return false;
    }
    if (document.declared_length < 12 || document.declared_length > document.file_size) {
        glb_set_error(document, "GLB length field does not match the file size");
        return false;
    }
    if (document.declared_length != document.file_size) {
        glb_set_error(document, "GLB length field does not match the file size");
        return false;
    }

    bool saw_json = false;
    int offset = 12;
    while (offset < document.file_size) {
        if (offset + 8 > document.file_size) {
            glb_set_error(document, "GLB chunk extends beyond the file");
            return false;
        }

        char* chunk_header = alloc<char>(8);
        if (chunk_header == null) {
            glb_set_error(document, "out of memory while reading GLB chunk header");
            return false;
        }
        if (glb_file_seek(document.fd, offset, GLB_FILE_SEEK_SET) < 0
            || !glb_read_exact(document.fd, chunk_header, 8)) {
            free(chunk_header);
            glb_set_error(document, "failed to read GLB chunk header");
            return false;
        }

        int chunk_length = glb_u32(chunk_header, 0);
        int chunk_type = glb_u32(chunk_header, 4);
        free(chunk_header);

        int chunk_data_offset = offset + 8;
        if (chunk_length < 0 || chunk_data_offset + chunk_length > document.file_size) {
            glb_set_error(document, "GLB chunk extends beyond the file");
            return false;
        }
        if ((chunk_length % 4) != 0) {
            glb_set_error(document, "GLB chunk length is not 4-byte aligned");
            return false;
        }

        if (chunk_type == GLB_CHUNK_JSON) {
            if (saw_json) {
                glb_set_error(document, "GLB contains more than one JSON chunk");
                return false;
            }
            document.json = alloc<char>(chunk_length + 1);
            if (document.json == null) {
                glb_set_error(document, "out of memory for GLB JSON chunk");
                return false;
            }
            if (glb_file_seek(document.fd, chunk_data_offset, GLB_FILE_SEEK_SET) < 0
                || !glb_read_exact(document.fd, document.json, chunk_length)) {
                free(document.json);
                document.json = null;
                document.json_length = 0;
                glb_set_error(document, "failed to read GLB JSON chunk");
                return false;
            }
            *(document.json + chunk_length) = cast<char>(0);
            document.json_length = chunk_length;
            saw_json = true;
        } else if (chunk_type == GLB_CHUNK_BIN) {
            if (document.bin_offset >= 0) {
                glb_set_error(document, "GLB contains more than one BIN chunk");
                return false;
            }
            document.bin_offset = chunk_data_offset;
            document.bin_length = chunk_length;
        }

        offset = chunk_data_offset + chunk_length;
    }

    if (!saw_json || document.json == null) {
        glb_set_error(document, "GLB JSON chunk is missing");
        return false;
    }
    if (offset != document.file_size) {
        glb_set_error(document, "GLB chunks do not align to the declared file size");
        return false;
    }
    return true;
}

fn glb_decode_primitive(GlbDocument* document, GlbPrimitive* primitive) -> bool {
    if (document == null || primitive == null) { return false; }
    if (primitive.decoded) { return true; }
    if (cast<char*>(primitive.decode_error) != null && len(primitive.decode_error) > 0) {
        return false;
    }
    glb_build_primitive(document, primitive);
    if (primitive.decoded) {
        document.decoded_primitive_count = document.decoded_primitive_count + 1;
        if (document.undecoded_primitive_count > 0) {
            document.undecoded_primitive_count = document.undecoded_primitive_count - 1;
        }
        return true;
    }
    return false;
}

fn glb_decode_primitives(GlbDocument* document) -> int {
    if (document == null) { return 0; }
    int decoded_now = 0;
    for (int m = 0; m < document.mesh_count; m = m + 1) {
        GlbMesh* mesh = document.meshes + m * sizeof(GlbMesh);
        for (int p = 0; p < mesh.primitive_count; p = p + 1) {
            GlbPrimitive* primitive = mesh.primitives + p * sizeof(GlbPrimitive);
            bool was = primitive.decoded;
            if (glb_decode_primitive(document, primitive) && !was) {
                decoded_now = decoded_now + 1;
            }
        }
    }
    return decoded_now;
}

// -----------------------------------------------------------------------------
// Node transforms (local/world matrices) and scene bounds
// -----------------------------------------------------------------------------

fn glb_mat4_identity(float* out) -> void {
    for (int i = 0; i < 16; i = i + 1) { out[i] = 0.0; }
    out[0] = 1.0; out[5] = 1.0; out[10] = 1.0; out[15] = 1.0;
}

fn glb_mat4_copy(float* out, float* src) -> void {
    for (int i = 0; i < 16; i = i + 1) { out[i] = src[i]; }
}

// Column-major 4x4 multiply: out = a * b
fn glb_mat4_mul(float* out, float* a, float* b) -> void {
    float* r = alloc<float>(16);
    if (r == null) { return; }
    for (int col = 0; col < 4; col = col + 1) {
        for (int row = 0; row < 4; row = row + 1) {
            float sum = 0.0;
            for (int k = 0; k < 4; k = k + 1) {
                sum = sum + a[k * 4 + row] * b[col * 4 + k];
            }
            r[col * 4 + row] = sum;
        }
    }
    for (int i = 0; i < 16; i = i + 1) { out[i] = r[i]; }
    free(r);
}

fn glb_mat4_from_trs(float* out,
                     float tx, float ty, float tz,
                     float rx, float ry, float rz, float rw,
                     float sx, float sy, float sz) -> void {
    // Quaternion to rotation matrix (column-major)
    float x2 = rx + rx;
    float y2 = ry + ry;
    float z2 = rz + rz;
    float xx = rx * x2;
    float xy = rx * y2;
    float xz = rx * z2;
    float yy = ry * y2;
    float yz = ry * z2;
    float zz = rz * z2;
    float wx = rw * x2;
    float wy = rw * y2;
    float wz = rw * z2;

    out[0] = (1.0 - (yy + zz)) * sx;
    out[1] = (xy + wz) * sx;
    out[2] = (xz - wy) * sx;
    out[3] = 0.0;

    out[4] = (xy - wz) * sy;
    out[5] = (1.0 - (xx + zz)) * sy;
    out[6] = (yz + wx) * sy;
    out[7] = 0.0;

    out[8] = (xz + wy) * sz;
    out[9] = (yz - wx) * sz;
    out[10] = (1.0 - (xx + yy)) * sz;
    out[11] = 0.0;

    out[12] = tx;
    out[13] = ty;
    out[14] = tz;
    out[15] = 1.0;
}

fn glb_node_local_matrix(GlbNode* node, float* out) -> void {
    glb_mat4_identity(out);
    if (node == null) { return; }
    if (node.has_matrix && node.matrix != null) {
        glb_mat4_copy(out, node.matrix);
        return;
    }
    glb_mat4_from_trs(out,
                      node.translation_x, node.translation_y, node.translation_z,
                      node.rotation_x, node.rotation_y, node.rotation_z, node.rotation_w,
                      node.scale_x, node.scale_y, node.scale_z);
}

fn glb_mat4_transform_point(float* m, float x, float y, float z,
                            float* ox, float* oy, float* oz) -> void {
    float tx = m[0] * x + m[4] * y + m[8] * z + m[12];
    float ty = m[1] * x + m[5] * y + m[9] * z + m[13];
    float tz = m[2] * x + m[6] * y + m[10] * z + m[14];
    float tw = m[3] * x + m[7] * y + m[11] * z + m[15];
    if (tw != 0.0 && tw != 1.0) {
        tx = tx / tw; ty = ty / tw; tz = tz / tw;
    }
    *ox = tx; *oy = ty; *oz = tz;
}

fn glb_mat4_transform_normal(float* m, float x, float y, float z,
                             float* ox, float* oy, float* oz) -> void {
    *ox = m[0] * x + m[4] * y + m[8] * z;
    *oy = m[1] * x + m[5] * y + m[9] * z;
    *oz = m[2] * x + m[6] * y + m[10] * z;
}

fn glb_compute_world_matrices_recursive(GlbDocument* document, int node_index, float* parent, bool has_parent) -> void {
    if (document == null || node_index < 0 || node_index >= document.node_count) { return; }
    GlbNode* node = document.nodes + node_index * sizeof(GlbNode);
    if (node.world_matrix == null) {
        node.world_matrix = alloc<float>(16);
    }
    if (node.world_matrix == null) { return; }
    float* local = alloc<float>(16);
    if (local == null) { return; }
    glb_node_local_matrix(node, local);
    if (has_parent && parent != null) {
        glb_mat4_mul(node.world_matrix, parent, local);
    } else {
        glb_mat4_copy(node.world_matrix, local);
    }
    free(local);
    node.has_world_matrix = true;
    int* children = node.children;
    for (int i = 0; i < node.child_count; i = i + 1) {
        int child = children[i];
        glb_compute_world_matrices_recursive(document, child, node.world_matrix, true);
    }
}

fn glb_compute_world_matrices(GlbDocument* document) -> void {
    if (document == null || document.nodes == null) { return; }
    // Reset
    for (int i = 0; i < document.node_count; i = i + 1) {
        GlbNode* node = document.nodes + i * sizeof(GlbNode);
        node.has_world_matrix = false;
    }
    // Compute from scene roots when available, else from all nodes that look like roots.
    bool* is_child = null;
    if (document.node_count > 0) {
        is_child = alloc<bool>(document.node_count);
        if (is_child != null) {
            for (int i = 0; i < document.node_count; i = i + 1) { is_child[i] = false; }
            for (int i = 0; i < document.node_count; i = i + 1) {
                GlbNode* node = document.nodes + i * sizeof(GlbNode);
                int* children = node.children;
                for (int c = 0; c < node.child_count; c = c + 1) {
                    int child = children[c];
                    if (child >= 0 && child < document.node_count) { is_child[child] = true; }
                }
            }
        }
    }
    bool used_scene_roots = false;
    if (document.scene_count > 0 && document.scenes != null) {
        int scene_index = document.default_scene;
        if (scene_index < 0 || scene_index >= document.scene_count) { scene_index = 0; }
        GlbScene* scene = document.scenes + scene_index * sizeof(GlbScene);
        int* scene_nodes = scene.nodes;
        if (scene_nodes != null && scene.node_count > 0) {
            used_scene_roots = true;
            for (int i = 0; i < scene.node_count; i = i + 1) {
                glb_compute_world_matrices_recursive(document, scene_nodes[i], null, false);
            }
        }
    }
    if (!used_scene_roots) {
        for (int i = 0; i < document.node_count; i = i + 1) {
            bool root = true;
            if (is_child != null && is_child[i]) { root = false; }
            if (root) {
                glb_compute_world_matrices_recursive(document, i, null, false);
            }
        }
    }
    if (is_child != null) { free(is_child); }
}

fn glb_bounds_include_point(GlbDocument* document,
                            float x, float y, float z) -> void {
    if (document == null) { return; }
    if (!document.has_bounds) {
        document.bounds_min_x = x; document.bounds_max_x = x;
        document.bounds_min_y = y; document.bounds_max_y = y;
        document.bounds_min_z = z; document.bounds_max_z = z;
        document.has_bounds = true;
        return;
    }
    if (x < document.bounds_min_x) { document.bounds_min_x = x; }
    if (y < document.bounds_min_y) { document.bounds_min_y = y; }
    if (z < document.bounds_min_z) { document.bounds_min_z = z; }
    if (x > document.bounds_max_x) { document.bounds_max_x = x; }
    if (y > document.bounds_max_y) { document.bounds_max_y = y; }
    if (z > document.bounds_max_z) { document.bounds_max_z = z; }
}

// Apply node TRS/matrix directly (fallback when world matrix missing)
fn glb_transform_point_by_node(GlbNode* node, float x, float y, float z,
                               float* out_x, float* out_y, float* out_z) -> void {
    if (node == null) { *out_x = x; *out_y = y; *out_z = z; return; }
    if (node.has_matrix && node.matrix != null) {
        glb_mat4_transform_point(node.matrix, x, y, z, out_x, out_y, out_z);
        return;
    }
    float sx = x * node.scale_x;
    float sy = y * node.scale_y;
    float sz = z * node.scale_z;
    float qx = node.rotation_x; float qy = node.rotation_y; float qz = node.rotation_z; float qw = node.rotation_w;
    float ix = qw * sx + qy * sz - qz * sy;
    float iy = qw * sy + qz * sx - qx * sz;
    float iz = qw * sz + qx * sy - qy * sx;
    float iw = 0.0 - qx * sx - qy * sy - qz * sz;
    *out_x = ix * qw + iw * (0.0 - qx) + iy * (0.0 - qz) - iz * (0.0 - qy) + node.translation_x;
    *out_y = iy * qw + iw * (0.0 - qy) + iz * (0.0 - qx) - ix * (0.0 - qz) + node.translation_y;
    *out_z = iz * qw + iw * (0.0 - qz) + ix * (0.0 - qy) - iy * (0.0 - qx) + node.translation_z;
}

fn glb_compute_bounds(GlbDocument* document) -> bool {
    if (document == null) { return false; }
    document.has_bounds = false;
    // Ensure we have transforms for world-space bounds.
    glb_compute_world_matrices(document);

    bool found = false;
    // Prefer decoded primitives + node world matrices.
    if (document.node_count > 0 && document.nodes != null && document.meshes != null) {
        for (int n = 0; n < document.node_count; n = n + 1) {
            GlbNode* node = document.nodes + n * sizeof(GlbNode);
            if (node.mesh < 0 || node.mesh >= document.mesh_count) { continue; }
            GlbMesh* mesh = document.meshes + node.mesh * sizeof(GlbMesh);
            for (int p = 0; p < mesh.primitive_count; p = p + 1) {
                GlbPrimitive* prim = mesh.primitives + p * sizeof(GlbPrimitive);
                // Use accessor min/max when available (POSITION accessor).
                GlbAccessor* pos = null;
                if (prim.position_accessor >= 0 && prim.position_accessor < document.accessor_count) {
                    pos = document.accessors + prim.position_accessor * sizeof(GlbAccessor);
                }
                if (pos != null && pos.has_min && pos.has_max && pos.min_values != null && pos.max_values != null && pos.value_count >= 3) {
                    float* min_values = pos.min_values;
                    float* max_values = pos.max_values;
                    float mnx = min_values[0]; float mny = min_values[1]; float mnz = min_values[2];
                    float mxx = max_values[0]; float mxy = max_values[1]; float mxz = max_values[2];
                    // transform 8 corners
                    for (int ci = 0; ci < 8; ci = ci + 1) {
                        float cx = mnx; if ((ci & 1) != 0) { cx = mxx; }
                        float cy = mny; if ((ci & 2) != 0) { cy = mxy; }
                        float cz = mnz; if ((ci & 4) != 0) { cz = mxz; }
                        float wx = cx; float wy = cy; float wz = cz;
                        if (node.has_world_matrix && node.world_matrix != null) {
                            glb_mat4_transform_point(node.world_matrix, cx, cy, cz, &wx, &wy, &wz);
                        } else {
                            // fallback: apply local TRS directly
                            glb_transform_point_by_node(node, cx, cy, cz, &wx, &wy, &wz);
                        }
                        glb_bounds_include_point(document, wx, wy, wz);
                        found = true;
                    }
                    continue;
                }
                // If accessor exists but no min/max in JSON, decode accessor to compute min/max
                // This avoids decoding all primitive vertices (which allocates GlbVertex for all)
                if (pos != null && (!pos.has_min || !pos.has_max)
                    && pos.component_count >= 3 && pos.count > 0 && document.fd >= 0) {
                    int stride = 0;
                    char* accessor_data = glb_read_accessor_bytes(document, pos, &stride);
                    if (accessor_data != null && stride > 0) {
                        float* min_vals = alloc<float>(pos.component_count);
                        float* max_vals = alloc<float>(pos.component_count);
                        if (min_vals != null && max_vals != null) {
                            // Initialize each component independently from vertex zero.
                            for (int c = 0; c < pos.component_count; c = c + 1) {
                                int first_offset = c * pos.component_size;
                                float first_val = glb_component_as_float(accessor_data, first_offset, pos.component_type, pos.normalized);
                                min_vals[c] = first_val;
                                max_vals[c] = first_val;
                            }
                            int total_values = pos.count * pos.component_count;
                            // Decode remaining values and find min/max
                            int start_idx = pos.component_count; // skip first value already decoded
                            for (int i = start_idx; i < total_values; i = i + 1) {
                                int elem_idx = i / pos.component_count;
                                int comp_idx = i % pos.component_count;
                                float v = glb_component_as_float(accessor_data,
                                    elem_idx * stride + comp_idx * pos.component_size,
                                    pos.component_type, pos.normalized);
                                if (v < min_vals[comp_idx]) { min_vals[comp_idx] = v; }
                                if (v > max_vals[comp_idx]) { max_vals[comp_idx] = v; }
                            }
                            // Store in accessor for future use
                            if (pos.min_values != null) { free(pos.min_values); }
                            if (pos.max_values != null) { free(pos.max_values); }
                            pos.min_values = min_vals;
                            pos.max_values = max_vals;
                            pos.has_min = true;
                            pos.has_max = true;
                            pos.value_count = pos.component_count;
                            for (int ci = 0; ci < 8; ci = ci + 1) {
                                float cx = min_vals[0]; if ((ci & 1) != 0) { cx = max_vals[0]; }
                                float cy = min_vals[1]; if ((ci & 2) != 0) { cy = max_vals[1]; }
                                float cz = min_vals[2]; if ((ci & 4) != 0) { cz = max_vals[2]; }
                                float wx = cx; float wy = cy; float wz = cz;
                                if (node.has_world_matrix && node.world_matrix != null) {
                                    glb_mat4_transform_point(node.world_matrix, cx, cy, cz, &wx, &wy, &wz);
                                } else {
                                    glb_transform_point_by_node(node, cx, cy, cz, &wx, &wy, &wz);
                                }
                                glb_bounds_include_point(document, wx, wy, wz);
                            }
                            found = true;
                        } else {
                            if (min_vals != null) { free(min_vals); }
                            if (max_vals != null) { free(max_vals); }
                        }
                        if (accessor_data != null) { free(accessor_data); }
                    }
                }
                // fallback to decoded vertices
                if (!found && !prim.decoded && document.fd >= 0) {
                    glb_decode_primitive(document, prim);
                }
                if (prim.decoded && prim.vertices != null) {
                    for (int v = 0; v < prim.vertex_count; v = v + 1) {
                        GlbVertex* vertex = prim.vertices + v * sizeof(GlbVertex);
                        float wx = vertex.position_x; float wy = vertex.position_y; float wz = vertex.position_z;
                        float ox = wx; float oy = wy; float oz = wz;
                        if (node.has_world_matrix && node.world_matrix != null) {
                            glb_mat4_transform_point(node.world_matrix, wx, wy, wz, &ox, &oy, &oz);
                        } else {
                            glb_transform_point_by_node(node, wx, wy, wz, &ox, &oy, &oz);
                        }
                        glb_bounds_include_point(document, ox, oy, oz);
                        found = true;
                    }
                }
            }
        }
    }

    // Fallback: no nodes, scan meshes directly
    if (!found && document.meshes != null) {
        for (int m = 0; m < document.mesh_count; m = m + 1) {
            GlbMesh* mesh = document.meshes + m * sizeof(GlbMesh);
            for (int p = 0; p < mesh.primitive_count; p = p + 1) {
                GlbPrimitive* prim = mesh.primitives + p * sizeof(GlbPrimitive);
                GlbAccessor* pos = null;
                if (prim.position_accessor >= 0 && prim.position_accessor < document.accessor_count) {
                    pos = document.accessors + prim.position_accessor * sizeof(GlbAccessor);
                }
                if (pos != null && pos.has_min && pos.has_max && pos.min_values != null && pos.max_values != null && pos.value_count >= 3) {
                    float* min_values = pos.min_values;
                    float* max_values = pos.max_values;
                    glb_bounds_include_point(document, min_values[0], min_values[1], min_values[2]);
                    glb_bounds_include_point(document, max_values[0], max_values[1], max_values[2]);
                    found = true;
                    continue;
                }
                if (!prim.decoded && document.fd >= 0) { glb_decode_primitive(document, prim); }
                if (prim.decoded && prim.vertices != null) {
                    for (int v = 0; v < prim.vertex_count; v = v + 1) {
                        GlbVertex* vertex = prim.vertices + v * sizeof(GlbVertex);
                        glb_bounds_include_point(document, vertex.position_x, vertex.position_y, vertex.position_z);
                        found = true;
                    }
                }
            }
        }
    }
    return found;
}

fn glb_print_summary(GlbDocument* document) -> void {
    if (document == null) { print("GLB: <null>\n"); return; }
    print("=== GLB Summary ===\n");
    print("Path: "); print(document.path); print("\n");
    print("Valid: "); if (document.valid) { print("yes"); } else { print("no"); } print("\n");
    if (!document.valid) {
        print("Error: "); print(document.error); print("\n");
        return;
    }
    print("Version: "); print(document.version);
    print("  file_size="); print(document.file_size);
    print("  declared_length="); print(document.declared_length);
    print("  lazy_decode="); if (document.lazy_decode) { print("yes"); } else { print("no"); } print("\n");
    print("JSON bytes: "); print(document.json_length);
    print("  BIN offset="); print(document.bin_offset);
    print("  BIN length="); print(document.bin_length); print("\n");
    print("Asset: generator="); print(document.generator);
    print("  version="); print(document.asset_version); print("\n");
    print("Counts: scenes="); print(document.scene_count);
    print(" nodes="); print(document.node_count);
    print(" meshes="); print(document.mesh_count);
    print(" accessors="); print(document.accessor_count);
    print(" bufferViews="); print(document.buffer_view_count);
    print(" materials="); print(document.material_count);
    print(" textures="); print(document.texture_count);
    print(" images="); print(document.image_count);
    print(" samplers="); print(document.sampler_count); print("\n");
    print("Primitives: decoded="); print(document.decoded_primitive_count);
    print(" undecoded="); print(document.undecoded_primitive_count); print("\n");
    if (document.has_bounds) {
        print("Bounds min=("); print(document.bounds_min_x); print(", "); print(document.bounds_min_y); print(", "); print(document.bounds_min_z); print(")\n");
        print("Bounds max=("); print(document.bounds_max_x); print(", "); print(document.bounds_max_y); print(", "); print(document.bounds_max_z); print(")\n");
    } else {
        print("Bounds: (not computed)\n");
    }
}

fn glb_load_ex(string path, bool lazy_decode) -> GlbDocument* {
    GlbDocument* document = new GlbDocument;
    if (document == null) { return null; }
    glb_document_init(document);
    document.path = glb_strdup(path);
    document.lazy_decode = lazy_decode;
    document.fd = glb_file_open(path);
    if (document.fd < 0) {
        glb_set_error(document, "cannot open GLB file");
        return document;
    }

    document.file_size = glb_file_size(document.fd);
    if (document.file_size < 12) {
        glb_set_error(document, "file is too small to be a GLB");
        return document;
    }
    if (!glb_read_chunks(document)) { return document; }
    if (!glb_parse_metadata(document)) { return document; }

    document.valid = true;
    if (cast<char*>(document.error) == null) {
        document.error = glb_strdup("");
    }
    return document;
}

fn glb_load(string path) -> GlbDocument* {
    return glb_load_ex(path, true);
}

fn glb_load_immediate(string path) -> GlbDocument* {
    return glb_load_ex(path, false);
}

// -----------------------------------------------------------------------------
// Lifetime management
// -----------------------------------------------------------------------------

fn glb_free_string_array(string* values, int count) -> void {
    if (values == null) { return; }
    for (int i = 0; i < count; i = i + 1) {
        if (values[i] != null) { free(cast<char*>(values[i])); }
    }
    free(values);
}

fn glb_free_document(GlbDocument* document) -> void {
    if (document == null) { return; }
    if (document.fd >= 0) {
        glb_file_close(document.fd);
        document.fd = -1;
    }

    glb_free_string_array(document.extensions_used, document.extensions_used_count);
    glb_free_string_array(document.extensions_required, document.extensions_required_count);

    if (document.buffers != null) {
        for (int i = 0; i < document.buffer_count; i = i + 1) {
            GlbBuffer* buffer = document.buffers + i * sizeof(GlbBuffer);
            if (cast<char*>(buffer.uri) != null) { free(cast<char*>(buffer.uri)); }
        }
        free(document.buffers);
    }
    if (document.buffer_views != null) { free(document.buffer_views); }

    if (document.accessors != null) {
        for (int j = 0; j < document.accessor_count; j = j + 1) {
            GlbAccessor* accessor = document.accessors + j * sizeof(GlbAccessor);
            if (cast<char*>(accessor.type) != null) { free(cast<char*>(accessor.type)); }
            if (accessor.min_values != null) { free(accessor.min_values); }
            if (accessor.max_values != null) { free(accessor.max_values); }
        }
        free(document.accessors);
    }

    if (document.scenes != null) {
        for (int k = 0; k < document.scene_count; k = k + 1) {
            GlbScene* scene = document.scenes + k * sizeof(GlbScene);
            if (cast<char*>(scene.name) != null) { free(cast<char*>(scene.name)); }
            if (scene.nodes != null) { free(scene.nodes); }
        }
        free(document.scenes);
    }
    if (document.nodes != null) {
        for (int k2 = 0; k2 < document.node_count; k2 = k2 + 1) {
            GlbNode* node = document.nodes + k2 * sizeof(GlbNode);
            if (cast<char*>(node.name) != null) { free(cast<char*>(node.name)); }
            if (node.children != null) { free(node.children); }
            if (node.matrix != null) { free(node.matrix); }
            if (node.world_matrix != null) { free(node.world_matrix); }
        }
        free(document.nodes);
    }

    if (document.meshes != null) {
        for (int m = 0; m < document.mesh_count; m = m + 1) {
            GlbMesh* mesh = document.meshes + m * sizeof(GlbMesh);
            if (cast<char*>(mesh.name) != null) { free(cast<char*>(mesh.name)); }
            if (mesh.primitives != null) {
                for (int p = 0; p < mesh.primitive_count; p = p + 1) {
                    GlbPrimitive* primitive = mesh.primitives + p * sizeof(GlbPrimitive);
                    if (primitive.vertices != null) {
                        free(primitive.vertices);
                    }
                    if (primitive.indices != null) {
                        free(primitive.indices);
                    }
                    if (cast<char*>(primitive.decode_error) != null) {
                        free(cast<char*>(primitive.decode_error));
                    }
                }
                free(mesh.primitives);
            }
        }
        free(document.meshes);
    }

    if (document.materials != null) {
        for (int n = 0; n < document.material_count; n = n + 1) {
            GlbMaterial* material = document.materials + n * sizeof(GlbMaterial);
            if (material.name != null) { free(cast<char*>(material.name)); }
            if (material.alpha_mode != null) { free(cast<char*>(material.alpha_mode)); }
        }
        free(document.materials);
    }
    if (document.textures != null) {
        for (int n2 = 0; n2 < document.texture_count; n2 = n2 + 1) {
            GlbTexture* texture = document.textures + n2 * sizeof(GlbTexture);
            if (texture.name != null) { free(cast<char*>(texture.name)); }
        }
        free(document.textures);
    }
    if (document.images != null) {
        for (int n3 = 0; n3 < document.image_count; n3 = n3 + 1) {
            GlbImage* image = document.images + n3 * sizeof(GlbImage);
            if (image.name != null) { free(cast<char*>(image.name)); }
            if (image.uri != null) { free(cast<char*>(image.uri)); }
            if (image.mime_type != null) { free(cast<char*>(image.mime_type)); }
        }
        free(document.images);
    }
    if (document.samplers != null) { free(document.samplers); }

    if (document.json != null) { free(document.json); }
    if (document.path != null) { free(cast<char*>(document.path)); }
    if (document.error != null) { free(cast<char*>(document.error)); }
    if (document.asset_version != null) { free(cast<char*>(document.asset_version)); }
    if (document.generator != null) { free(cast<char*>(document.generator)); }
    free(document);
}

// Short alias for callers that prefer the conventional name.
fn glb_free(GlbDocument* document) -> void {
    glb_free_document(document);
}

use "gui_all.mg";
use "image.mg";

// =============================================================================
// Magnetar GLB Software Rendering Engine
// =============================================================================

const int GLB_RENDER_DEFAULT_BUDGET = 500000;

fn glb_r_absf(float value) -> float {
    if (value < 0.0) { return 0.0 - value; }
    return value;
}

fn glb_r_minf(float a, float b) -> float {
    if (a < b) { return a; }
    return b;
}

fn glb_r_maxf(float a, float b) -> float {
    if (a > b) { return a; }
    return b;
}

fn glb_r_sqrtf(float value) -> float {
    if (value <= 0.0) { return 0.0; }
    float estimate = value;
    if (estimate > 1.0) { estimate = estimate * 0.5; }
    for (int i = 0; i < 16; i = i + 1) {
        estimate = (estimate + value / estimate) * 0.5;
    }
    return estimate;
}

fn glb_r_clampi(int value, int low, int high) -> int {
    if (value < low) { return low; }
    if (value > high) { return high; }
    return value;
}

fn glb_r_clampf(float value, float low, float high) -> float {
    if (value < low) { return low; }
    if (value > high) { return high; }
    return value;
}

fn glb_r_floorf(float value) -> float {
    float truncated = cast<float>(cast<int>(value));
    if (truncated > value) { truncated = truncated - 1.0; }
    return truncated;
}

fn glb_r_sinf(float value) -> float {
    float pi = 3.14159265;
    float two_pi = 6.2831853;
    while (value > pi) { value = value - two_pi; }
    while (value < 0.0 - pi) { value = value + two_pi; }
    float x2 = value * value;
    float x3 = x2 * value;
    float x5 = x3 * x2;
    float x7 = x5 * x2;
    return value - x3 / 6.0 + x5 / 120.0 - x7 / 5040.0;
}

fn glb_r_cosf(float value) -> float {
    float pi = 3.14159265;
    float two_pi = 6.2831853;
    while (value > pi) { value = value - two_pi; }
    while (value < 0.0 - pi) { value = value + two_pi; }
    float x2 = value * value;
    float x4 = x2 * x2;
    float x6 = x4 * x2;
    return 1.0 - x2 / 2.0 + x4 / 24.0 - x6 / 720.0;
}

fn glb_r_edgef(float ax, float ay, float bx, float by, float px, float py) -> float {
    return (px - ax) * (by - ay) - (py - ay) * (bx - ax);
}

fn glb_r_shade_color(int color, int numerator, int denominator) -> int {
    if (denominator <= 0) { denominator = 1; }
    if (numerator < 0) { numerator = 0; }
    if (numerator > denominator) { numerator = denominator; }
    int red = color / 65536;
    int green = (color / 256) - red * 256;
    int blue = color - (color / 256) * 256;
    red = red * numerator / denominator;
    green = green * numerator / denominator;
    blue = blue * numerator / denominator;
    return gui_rgb(red, green, blue);
}

fn glb_r_primitive_color(GlbDocument* document, GlbPrimitive* primitive, int seed) -> int {
    if (primitive.material >= 0 && primitive.material < document.material_count
        && document.materials != null) {
        GlbMaterial* material = document.materials
            + primitive.material * sizeof(GlbMaterial);
        int red = glb_r_clampi(cast<int>(material.base_color_r * 255.0), 0, 255);
        int green = glb_r_clampi(cast<int>(material.base_color_g * 255.0), 0, 255);
        int blue = glb_r_clampi(cast<int>(material.base_color_b * 255.0), 0, 255);
        return gui_rgb(red, green, blue);
    }

    int phase = seed - (seed / 6) * 6;
    if (phase == 0) { return gui_rgb(88, 154, 238); }
    if (phase == 1) { return gui_rgb(102, 188, 168); }
    if (phase == 2) { return gui_rgb(216, 155, 92); }
    if (phase == 3) { return gui_rgb(170, 126, 214); }
    if (phase == 4) { return gui_rgb(220, 112, 114); }
    return gui_rgb(132, 178, 220);
}

fn glb_r_decode_png(GlbDocument* document, int image_index) -> Image* {
    if (document == null || image_index < 0 || image_index >= document.image_count
        || document.images == null || document.buffer_views == null
        || document.bin_offset < 0) {
        return null;
    }
    GlbImage* image_info = document.images + image_index * sizeof(GlbImage);
    if (image_info.buffer_view < 0
        || image_info.buffer_view >= document.buffer_view_count) {
        return null;
    }
    GlbBufferView* view = document.buffer_views
        + image_info.buffer_view * sizeof(GlbBufferView);
    // Real-world GLBs often store full-resolution PNGs in the BIN chunk.
    // A 2 MiB ceiling silently disabled most materials in the supplied map
    // (several images are tens of MiB). Keep a generous per-image safety cap.
    if (view.byte_length <= 0 || view.byte_length > 128 * 1024 * 1024) {
        return null;
    }
    char* encoded = alloc<char>(view.byte_length);
    if (encoded == null) { return null; }
    int absolute_offset = document.bin_offset + view.byte_offset;
    if (glb_file_seek(document.fd, absolute_offset, GLB_FILE_SEEK_SET) < 0
        || !glb_read_exact(document.fd, encoded, view.byte_length)) {
        free(encoded);
        return null;
    }

    Image* decoded = new Image;
    decoded.width = 0;
    decoded.height = 0;
    decoded.channels = 4;
    decoded.stride = 0;
    decoded.data = null;
    decoded.owns_data = 1;
    bool ok = _img_decode(decoded, encoded, view.byte_length, IMAGE_FMT_PNG);
    free(encoded);
    if (!ok) {
        if (decoded.data != null) { free(decoded.data); }
        free(decoded);
        return null;
    }
    return decoded;
}

fn glb_r_load_external_texture_ext(GlbViewer* viewer, int image_index, int ext_a, int ext_b, int ext_c) -> Image* {
    if (viewer == null || viewer.texture_root_addr == 0 || image_index < 0) {
        return null;
    }
    char* root = cast<char*>(viewer.texture_root_addr);
    int root_len = 0;
    while (root_len < 2048 && *(root + root_len) != cast<char>(0)) { root_len = root_len + 1; }
    if (root_len >= 2048) { return null; }
    char* digits = alloc<char>(16);
    char* path = alloc<char>(root_len + 32);
    if (digits == null || path == null) {
        if (digits != null) { free(digits); }
        if (path != null) { free(path); }
        return null;
    }
    for (int i = 0; i < root_len; i = i + 1) { *(path + i) = *(root + i); }
    int pos = root_len;
    if (pos > 0 && *(path + pos - 1) != cast<char>(47)) { *(path + pos) = cast<char>(47); pos = pos + 1; }
    char* marker = cast<char*>("image_");
    for (int j = 0; j < 6; j = j + 1) { *(path + pos) = *(marker + j); pos = pos + 1; }
    int value = image_index;
    int count = 0;
    do {
        *(digits + count) = cast<char>(48 + value - (value / 10) * 10);
        count = count + 1;
        value = value / 10;
    } while (value > 0 && count < 15);
    while (count > 0) { count = count - 1; *(path + pos) = *(digits + count); pos = pos + 1; }
    *(path + pos) = cast<char>(46); pos = pos + 1;
    *(path + pos) = cast<char>(ext_a); pos = pos + 1;
    *(path + pos) = cast<char>(ext_b); pos = pos + 1;
    *(path + pos) = cast<char>(ext_c); pos = pos + 1;
    *(path + pos) = cast<char>(0);
    Image* loaded = image_load(cast<string>(path));
    free(digits);
    free(path);
    return loaded;
}

fn glb_r_load_external_texture(GlbViewer* viewer, int image_index) -> Image* {
    Image* tga = glb_r_load_external_texture_ext(viewer, image_index, 116, 103, 97); // "tga"
    if (tga != null) { return tga; }
    return glb_r_load_external_texture_ext(viewer, image_index, 112, 110, 103); // "png"
}

fn glb_r_texture_image(GlbViewer* viewer, GlbPrimitive* primitive) -> Image* {
    if (viewer == null || viewer.document == null || primitive == null) { return null; }
    GlbDocument* document = viewer.document;
    if (viewer.texture_images == null || viewer.texture_attempted == null
        || primitive.material < 0 || primitive.material >= document.material_count
        || document.materials == null || document.textures == null) {
        return null;
    }
    GlbMaterial* material = document.materials
        + primitive.material * sizeof(GlbMaterial);
    int texture_index = material.base_color_texture;
    if (texture_index < 0 || texture_index >= document.texture_count) { return null; }
    int* attempted = viewer.texture_attempted;
    Image** img_base = cast<Image**>(viewer.texture_images);
    if (attempted[texture_index] == 0) {
        attempted[texture_index] = 1;
        GlbTexture* texture = document.textures + texture_index * sizeof(GlbTexture);
        if (texture.source >= 0 && texture.source < document.image_count) {
            if (viewer.texture_root_addr != 0) {
                img_base[texture_index] = glb_r_load_external_texture(viewer, texture.source);
            } else {
                img_base[texture_index] = glb_r_decode_png(document, texture.source);
            }
        }
    }
    return img_base[texture_index];
}

fn glb_r_free_textures(GlbViewer* viewer) -> void {
    if (viewer == null) { return; }
    if (viewer.texture_images != null) {
        Image** img_base = cast<Image**>(viewer.texture_images);
        if (viewer.document != null) {
            for (int i = 0; i < viewer.document.texture_count; i = i + 1) {
                Image* image = img_base[i];
                if (image != null) {
                    image_destroy(image);
                    img_base[i] = null;
                }
            }
        }
        free(viewer.texture_images);
        viewer.texture_images = null;
    }
    if (viewer.texture_attempted != null) {
        free(viewer.texture_attempted);
        viewer.texture_attempted = null;
    }
}

fn glb_r_transform_normal(GlbVertex* vertex, GlbNode* node,
                          float* out_x, float* out_y, float* out_z) -> void {
    float x = vertex.normal_x;
    float y = vertex.normal_y;
    float z = vertex.normal_z;
    if (node != null && node.has_world_matrix && node.world_matrix != null) {
        glb_mat4_transform_normal(node.world_matrix, x, y, z, &x, &y, &z);
    } else if (node != null) {
        float qx = node.rotation_x; float qy = node.rotation_y;
        float qz = node.rotation_z; float qw = node.rotation_w;
        float ix = qw * x + qy * z - qz * y;
        float iy = qw * y + qz * x - qx * z;
        float iz = qw * z + qx * y - qy * x;
        float iw = 0.0 - qx * x - qy * y - qz * z;
        x = ix * qw + iw * (0.0 - qx) + iy * (0.0 - qz) - iz * (0.0 - qy);
        y = iy * qw + iw * (0.0 - qy) + iz * (0.0 - qx) - ix * (0.0 - qz);
        z = iz * qw + iw * (0.0 - qz) + ix * (0.0 - qy) - iy * (0.0 - qx);
    }
    float length = glb_r_sqrtf(x * x + y * y + z * z);
    if (length > 0.00001) { x = x / length; y = y / length; z = z / length; }
    *out_x = x; *out_y = y; *out_z = z;
}

fn glb_r_transform_position(GlbVertex* vertex, GlbNode* node,
                            float* out_x, float* out_y, float* out_z) -> void {
    float x = vertex.position_x;
    float y = vertex.position_y;
    float z = vertex.position_z;
    if (node == null) {
        *out_x = x; *out_y = y; *out_z = z;
        return;
    }
    if (node.has_world_matrix && node.world_matrix != null) {
        glb_mat4_transform_point(node.world_matrix, x, y, z, out_x, out_y, out_z);
        return;
    }
    glb_transform_point_by_node(node, x, y, z, out_x, out_y, out_z);
}

fn glb_r_world_to_camera(float wx, float wy, float wz,
                         float center_x, float center_y, float center_z, float scale,
                         float camera_distance,
                         float yaw_cos, float yaw_sin,
                         float pitch_cos, float pitch_sin,
                         float* cam_x, float* cam_y, float* cam_z) -> void {
    float x = (wx - center_x) * scale;
    float y = (wy - center_y) * scale;
    float z = (wz - center_z) * scale;

    float yaw_x = x * yaw_cos + z * yaw_sin;
    float yaw_z = (0.0 - x) * yaw_sin + z * yaw_cos;
    float pitch_y = y * pitch_cos - yaw_z * pitch_sin;
    float pitch_z = y * pitch_sin + yaw_z * pitch_cos;
    *cam_x = yaw_x;
    *cam_y = pitch_y;
    *cam_z = pitch_z + camera_distance;
}

fn glb_r_sample_bilinear(char* data, int tw, int th, int stride, float u, float v,
                         int* out_r, int* out_g, int* out_b, int* out_a) -> void {
    float fu = u * cast<float>(tw - 1);
    float fv = v * cast<float>(th - 1);
    int x0 = glb_r_clampi(cast<int>(fu), 0, tw - 1);
    int y0 = glb_r_clampi(cast<int>(fv), 0, th - 1);
    int x1 = x0 + 1; if (x1 >= tw) { x1 = tw - 1; }
    int y1 = y0 + 1; if (y1 >= th) { y1 = th - 1; }
    float fx = fu - cast<float>(x0);
    float fy = fv - cast<float>(y0);
    if (fx < 0.0) { fx = 0.0; } if (fx > 1.0) { fx = 1.0; }
    if (fy < 0.0) { fy = 0.0; } if (fy > 1.0) { fy = 1.0; }

    char* row0 = data + y0 * stride;
    char* row1 = data + y1 * stride;
    char* p00 = row0 + x0 * 4;
    char* p10 = row0 + x1 * 4;
    char* p01 = row1 + x0 * 4;
    char* p11 = row1 + x1 * 4;

    float w00 = (1.0 - fx) * (1.0 - fy);
    float w10 = fx * (1.0 - fy);
    float w01 = (1.0 - fx) * fy;
    float w11 = fx * fy;

    float r = cast<float>(cast<int>(*(p00 + 0)) & 255) * w00
            + cast<float>(cast<int>(*(p10 + 0)) & 255) * w10
            + cast<float>(cast<int>(*(p01 + 0)) & 255) * w01
            + cast<float>(cast<int>(*(p11 + 0)) & 255) * w11;
    float g = cast<float>(cast<int>(*(p00 + 1)) & 255) * w00
            + cast<float>(cast<int>(*(p10 + 1)) & 255) * w10
            + cast<float>(cast<int>(*(p01 + 1)) & 255) * w01
            + cast<float>(cast<int>(*(p11 + 1)) & 255) * w11;
    float b = cast<float>(cast<int>(*(p00 + 2)) & 255) * w00
            + cast<float>(cast<int>(*(p10 + 2)) & 255) * w10
            + cast<float>(cast<int>(*(p01 + 2)) & 255) * w01
            + cast<float>(cast<int>(*(p11 + 2)) & 255) * w11;
    float a = cast<float>(cast<int>(*(p00 + 3)) & 255) * w00
            + cast<float>(cast<int>(*(p10 + 3)) & 255) * w10
            + cast<float>(cast<int>(*(p01 + 3)) & 255) * w01
            + cast<float>(cast<int>(*(p11 + 3)) & 255) * w11;

    *out_r = glb_r_clampi(cast<int>(r + 0.5), 0, 255);
    *out_g = glb_r_clampi(cast<int>(g + 0.5), 0, 255);
    *out_b = glb_r_clampi(cast<int>(b + 0.5), 0, 255);
    *out_a = glb_r_clampi(cast<int>(a + 0.5), 0, 255);
}

fn glb_r_draw_triangle(GlbViewer* viewer,
                       float x0, float y0, float inv_z0,
                       float x1, float y1, float inv_z1,
                       float x2, float y2, float inv_z2,
                       int color, Image* texture,
                       float uz0, float vz0, float uz1, float vz1, float uz2, float vz2,
                       float nx0, float ny0, float nz0,
                       float nx1, float ny1, float nz1,
                       float nx2, float ny2, float nz2) -> void {
    float area = glb_r_edgef(x0, y0, x1, y1, x2, y2);
    if (glb_r_absf(area) < 0.0001) { return; }

    int width = viewer.width;
    int height = viewer.height;
    int min_x = cast<int>(glb_r_minf(x0, glb_r_minf(x1, x2))) - 1;
    int min_y = cast<int>(glb_r_minf(y0, glb_r_minf(y1, y2))) - 1;
    int max_x = cast<int>(glb_r_maxf(x0, glb_r_maxf(x1, x2))) + 1;
    int max_y = cast<int>(glb_r_maxf(y0, glb_r_maxf(y1, y2))) + 1;
    min_x = glb_r_clampi(min_x, 0, width - 1);
    min_y = glb_r_clampi(min_y, 0, height - 1);
    max_x = glb_r_clampi(max_x, 0, width - 1);
    max_y = glb_r_clampi(max_y, 0, height - 1);
    if (min_x > max_x || min_y > max_y) { return; }

    float* depth_buf = viewer.depth_buffer;
    float inverse_area = 1.0 / area;
    float normal_sign = 1.0;
    if (area < 0.0) { normal_sign = -1.0; }

    bool has_tex = texture != null && image_is_valid(texture);
    char* tex_data = null;
    int tex_w = 0;
    int tex_h = 0;
    int tex_stride = 0;
    if (has_tex) {
        tex_data = texture.data;
        tex_w = texture.width;
        tex_h = texture.height;
        tex_stride = texture.stride;
    }

    float ldx = viewer.light_dir_x;
    float ldy = viewer.light_dir_y;
    float ldz = viewer.light_dir_z;
    float l_int = viewer.light_intensity;
    float amb_base = viewer.ambient_strength;

    int base_r = color / 65536;
    int base_g = (color / 256) - base_r * 256;
    int base_b = color - (color / 256) * 256;

    // Incremental edge steps
    float dx12 = x2 - x1; float dy12 = y2 - y1;
    float dx20 = x0 - x2; float dy20 = y0 - y2;
    float dx01 = x1 - x0; float dy01 = y1 - y0;

    float start_px = cast<float>(min_x) + 0.5;
    float start_py = cast<float>(min_y) + 0.5;
    float w0_row = glb_r_edgef(x1, y1, x2, y2, start_px, start_py);
    float w1_row = glb_r_edgef(x2, y2, x0, y0, start_px, start_py);
    float w2_row = glb_r_edgef(x0, y0, x1, y1, start_px, start_py);

    for (int y = min_y; y <= max_y; y = y + 1) {
        float w0 = w0_row;
        float w1 = w1_row;
        float w2 = w2_row;
        int row_off = y * width;
        for (int x = min_x; x <= max_x; x = x + 1) {
            int inside = 0;
            if (area > 0.0) {
                if (w0 >= 0.0 && w1 >= 0.0 && w2 >= 0.0) { inside = 1; }
            } else if (w0 <= 0.0 && w1 <= 0.0 && w2 <= 0.0) {
                inside = 1;
            }
            if (inside == 1) {
                float b0 = w0 * inverse_area;
                float b1 = w1 * inverse_area;
                float b2 = w2 * inverse_area;
                float inv_z = b0 * inv_z0 + b1 * inv_z1 + b2 * inv_z2;
                int pixel = row_off + x;
                float old_inv_z = depth_buf[pixel];
                if (inv_z > 0.0 && inv_z > old_inv_z) {
                    float z = 1.0 / inv_z;
                    int cr = base_r;
                    int cg = base_g;
                    int cb = base_b;
                    int draw_pixel = 1;
                    if (has_tex) {
                        float u = (b0 * uz0 + b1 * uz1 + b2 * uz2) * z;
                        float v = (b0 * vz0 + b1 * vz1 + b2 * vz2) * z;
                        u = u - glb_r_floorf(u);
                        v = v - glb_r_floorf(v);
                        int tr = 255; int tg = 255; int tb = 255; int ta = 255;
                        glb_r_sample_bilinear(tex_data, tex_w, tex_h, tex_stride, u, v, &tr, &tg, &tb, &ta);
                        if (ta < 128) {
                            draw_pixel = 0;
                        } else {
                            cr = tr * base_r / 255;
                            cg = tg * base_g / 255;
                            cb = tb * base_b / 255;
                        }
                    }
                    if (draw_pixel == 1) {
                        depth_buf[pixel] = inv_z;
                        float nx = (b0 * nx0 + b1 * nx1 + b2 * nx2) * normal_sign;
                        float ny = (b0 * ny0 + b1 * ny1 + b2 * ny2) * normal_sign;
                        float nz = (b0 * nz0 + b1 * nz1 + b2 * nz2) * normal_sign;
                        float ndotl = nx * ldx + ny * ldy + nz * ldz;
                        if (ndotl < 0.0) { ndotl = 0.0; }
                        float hemi = 0.5 + 0.5 * ny;
                        float sky_fill = amb_base * (0.60 + 0.40 * hemi);
                        float shade_r = sky_fill * 0.92 + ndotl * l_int * 1.12;
                        float shade_g = sky_fill * 0.97 + ndotl * l_int * 1.06;
                        float shade_b = sky_fill * 1.08 + ndotl * l_int * 0.96;
                        int out_r = glb_r_clampi(cast<int>(cast<float>(cr) * shade_r), 0, 255);
                        int out_g = glb_r_clampi(cast<int>(cast<float>(cg) * shade_g), 0, 255);
                        int out_b = glb_r_clampi(cast<int>(cast<float>(cb) * shade_b), 0, 255);
                        if (z > 12.0) {
                            float fog = glb_r_clampf((z - 12.0) / 14.0, 0.0, 0.50);
                            float inv_fog = 1.0 - fog;
                            out_r = cast<int>(cast<float>(out_r) * inv_fog + 24.0 * fog);
                            out_g = cast<int>(cast<float>(out_g) * inv_fog + 34.0 * fog);
                            out_b = cast<int>(cast<float>(out_b) * inv_fog + 48.0 * fog);
                        }
                        gui_put_pixel(x, y, gui_rgb(out_r, out_g, out_b));
                    }
                }
            }
            w0 = w0 + dy12;
            w1 = w1 + dy20;
            w2 = w2 + dy01;
        }
        w0_row = w0_row - dx12;
        w1_row = w1_row - dx20;
        w2_row = w2_row - dx01;
    }
}

fn glb_r_project_and_draw(GlbViewer* viewer,
                          float cx0, float cy0, float cz0, float u0, float v0, float nx0, float ny0, float nz0,
                          float cx1, float cy1, float cz1, float u1, float v1, float nx1, float ny1, float nz1,
                          float cx2, float cy2, float cz2, float u2, float v2, float nx2, float ny2, float nz2,
                          int color, Image* texture) -> void {
    float focal = cast<float>(viewer.height) * viewer.fov_scale;
    float half_w = cast<float>(viewer.width) * 0.5;
    float half_h = cast<float>(viewer.height) * 0.5;

    float inv_z0 = 1.0 / cz0;
    float inv_z1 = 1.0 / cz1;
    float inv_z2 = 1.0 / cz2;

    float sx0 = half_w + cx0 * focal * inv_z0;
    float sy0 = half_h - cy0 * focal * inv_z0;
    float sx1 = half_w + cx1 * focal * inv_z1;
    float sy1 = half_h - cy1 * focal * inv_z1;
    float sx2 = half_w + cx2 * focal * inv_z2;
    float sy2 = half_h - cy2 * focal * inv_z2;

    glb_r_draw_triangle(viewer,
                        sx0, sy0, inv_z0,
                        sx1, sy1, inv_z1,
                        sx2, sy2, inv_z2,
                        color, texture,
                        u0 * inv_z0, v0 * inv_z0,
                        u1 * inv_z1, v1 * inv_z1,
                        u2 * inv_z2, v2 * inv_z2,
                        nx0, ny0, nz0,
                        nx1, ny1, nz1,
                        nx2, ny2, nz2);
}

fn glb_r_clip_and_draw(GlbViewer* viewer,
                       float cx0, float cy0, float cz0, float u0, float v0, float nx0, float ny0, float nz0,
                       float cx1, float cy1, float cz1, float u1, float v1, float nx1, float ny1, float nz1,
                       float cx2, float cy2, float cz2, float u2, float v2, float nx2, float ny2, float nz2,
                       int color, Image* texture) -> void {
    float near_z = 0.15;
    int in0 = 0; if (cz0 >= near_z) { in0 = 1; }
    int in1 = 0; if (cz1 >= near_z) { in1 = 1; }
    int in2 = 0; if (cz2 >= near_z) { in2 = 1; }
    int count = in0 + in1 + in2;
    if (count == 0) { return; }
    if (count == 3) {
        glb_r_project_and_draw(viewer,
                               cx0, cy0, cz0, u0, v0, nx0, ny0, nz0,
                               cx1, cy1, cz1, u1, v1, nx1, ny1, nz1,
                               cx2, cy2, cz2, u2, v2, nx2, ny2, nz2,
                               color, texture);
        return;
    }

    // Rotate vertex order so v0 is guaranteed to be inside (for count == 1)
    // or v2 is guaranteed to be outside (for count == 2).
    if (count == 1) {
        if (in1 == 1) {
            glb_r_clip_and_draw(viewer,
                                cx1, cy1, cz1, u1, v1, nx1, ny1, nz1,
                                cx2, cy2, cz2, u2, v2, nx2, ny2, nz2,
                                cx0, cy0, cz0, u0, v0, nx0, ny0, nz0,
                                color, texture);
            return;
        }
        if (in2 == 1) {
            glb_r_clip_and_draw(viewer,
                                cx2, cy2, cz2, u2, v2, nx2, ny2, nz2,
                                cx0, cy0, cz0, u0, v0, nx0, ny0, nz0,
                                cx1, cy1, cz1, u1, v1, nx1, ny1, nz1,
                                color, texture);
            return;
        }
        float t1 = (near_z - cz0) / (cz1 - cz0);
        float t2 = (near_z - cz0) / (cz2 - cz0);
        float ax = cx0 + (cx1 - cx0) * t1; float ay = cy0 + (cy1 - cy0) * t1;
        float au = u0 + (u1 - u0) * t1; float av = v0 + (v1 - v0) * t1;
        float anx = nx0 + (nx1 - nx0) * t1; float an_y = ny0 + (ny1 - ny0) * t1; float anz = nz0 + (nz1 - nz0) * t1;

        float bx = cx0 + (cx2 - cx0) * t2; float by = cy0 + (cy2 - cy0) * t2;
        float bu = u0 + (u2 - u0) * t2; float bv = v0 + (v2 - v0) * t2;
        float bnx = nx0 + (nx2 - nx0) * t2; float bny = ny0 + (ny2 - ny0) * t2; float bnz = nz0 + (nz2 - nz0) * t2;

        glb_r_project_and_draw(viewer,
                               cx0, cy0, cz0, u0, v0, nx0, ny0, nz0,
                               ax, ay, near_z, au, av, anx, an_y, anz,
                               bx, by, near_z, bu, bv, bnx, bny, bnz,
                               color, texture);
        return;
    }

    // count == 2: rotate so v2 is outside
    if (in0 == 0) {
        glb_r_clip_and_draw(viewer,
                            cx1, cy1, cz1, u1, v1, nx1, ny1, nz1,
                            cx2, cy2, cz2, u2, v2, nx2, ny2, nz2,
                            cx0, cy0, cz0, u0, v0, nx0, ny0, nz0,
                            color, texture);
        return;
    }
    if (in1 == 0) {
        glb_r_clip_and_draw(viewer,
                            cx2, cy2, cz2, u2, v2, nx2, ny2, nz2,
                            cx0, cy0, cz0, u0, v0, nx0, ny0, nz0,
                            cx1, cy1, cz1, u1, v1, nx1, ny1, nz1,
                            color, texture);
        return;
    }
    float t02 = (near_z - cz0) / (cz2 - cz0);
    float t12 = (near_z - cz1) / (cz2 - cz1);

    float ax = cx0 + (cx2 - cx0) * t02; float ay = cy0 + (cy2 - cy0) * t02;
    float au = u0 + (u2 - u0) * t02; float av = v0 + (v2 - v0) * t02;
    float anx = nx0 + (nx2 - nx0) * t02; float an_y = ny0 + (ny2 - ny0) * t02; float anz = nz0 + (nz2 - nz0) * t02;

    float bx = cx1 + (cx2 - cx1) * t12; float by = cy1 + (cy2 - cy1) * t12;
    float bu = u1 + (u2 - u1) * t12; float bv = v1 + (v2 - v1) * t12;
    float bnx = nx1 + (nx2 - nx1) * t12; float bny = ny1 + (ny2 - ny1) * t12; float bnz = nz1 + (nz2 - nz1) * t12;

    glb_r_project_and_draw(viewer,
                           cx0, cy0, cz0, u0, v0, nx0, ny0, nz0,
                           cx1, cy1, cz1, u1, v1, nx1, ny1, nz1,
                           bx, by, near_z, bu, bv, bnx, bny, bnz,
                           color, texture);
    glb_r_project_and_draw(viewer,
                           cx0, cy0, cz0, u0, v0, nx0, ny0, nz0,
                           bx, by, near_z, bu, bv, bnx, bny, bnz,
                           ax, ay, near_z, au, av, anx, an_y, anz,
                           color, texture);
}

fn glb_r_render_triangle_indices(GlbViewer* viewer,
                                 GlbPrimitive* primitive, GlbNode* node,
                                 int ia, int ib, int ic,
                                 float center_x, float center_y, float center_z, float scale,
                                 float camera_distance,
                                 float yaw_cos, float yaw_sin,
                                 float pitch_cos, float pitch_sin,
                                 int color, Image* texture, int* rendered) -> void {
    if (ia < 0 || ib < 0 || ic < 0
        || ia >= primitive.vertex_count
        || ib >= primitive.vertex_count
        || ic >= primitive.vertex_count) {
        return;
    }

    GlbVertex* verts = primitive.vertices;
    GlbVertex* a = verts + ia * sizeof(GlbVertex);
    GlbVertex* b = verts + ib * sizeof(GlbVertex);
    GlbVertex* c = verts + ic * sizeof(GlbVertex);

    float wx0 = 0.0; float wy0 = 0.0; float wz0 = 0.0;
    float wx1 = 0.0; float wy1 = 0.0; float wz1 = 0.0;
    float wx2 = 0.0; float wy2 = 0.0; float wz2 = 0.0;
    glb_r_transform_position(a, node, &wx0, &wy0, &wz0);
    glb_r_transform_position(b, node, &wx1, &wy1, &wz1);
    glb_r_transform_position(c, node, &wx2, &wy2, &wz2);

    float cx0 = 0.0; float cy0 = 0.0; float cz0 = 0.0;
    float cx1 = 0.0; float cy1 = 0.0; float cz1 = 0.0;
    float cx2 = 0.0; float cy2 = 0.0; float cz2 = 0.0;
    glb_r_world_to_camera(wx0, wy0, wz0, center_x, center_y, center_z, scale,
                          camera_distance, yaw_cos, yaw_sin, pitch_cos, pitch_sin,
                          &cx0, &cy0, &cz0);
    glb_r_world_to_camera(wx1, wy1, wz1, center_x, center_y, center_z, scale,
                          camera_distance, yaw_cos, yaw_sin, pitch_cos, pitch_sin,
                          &cx1, &cy1, &cz1);
    glb_r_world_to_camera(wx2, wy2, wz2, center_x, center_y, center_z, scale,
                          camera_distance, yaw_cos, yaw_sin, pitch_cos, pitch_sin,
                          &cx2, &cy2, &cz2);

    if (cz0 < 0.15 && cz1 < 0.15 && cz2 < 0.15) { return; }

    float anx = 0.0; float an_y = 0.0; float anz = 0.0;
    float bnx = 0.0; float bny = 0.0; float bnz = 0.0;
    float cnx = 0.0; float cny = 0.0; float cnz = 0.0;
    glb_r_transform_normal(a, node, &anx, &an_y, &anz);
    glb_r_transform_normal(b, node, &bnx, &bny, &bnz);
    glb_r_transform_normal(c, node, &cnx, &cny, &cnz);

    *rendered = *rendered + 1;
    glb_r_clip_and_draw(viewer,
                        cx0, cy0, cz0, a.uv_x, a.uv_y, anx, an_y, anz,
                        cx1, cy1, cz1, b.uv_x, b.uv_y, bnx, bny, bnz,
                        cx2, cy2, cz2, c.uv_x, c.uv_y, cnx, cny, cnz,
                        color, texture);
}

fn glb_r_render_primitive(GlbViewer* viewer, GlbPrimitive* primitive, GlbNode* node,
                          int seed, int stride,
                          float center_x, float center_y, float center_z, float scale,
                          float camera_distance,
                          float yaw_cos, float yaw_sin,
                          float pitch_cos, float pitch_sin,
                          int* rendered) -> void {
    GlbDocument* document = viewer.document;
    if (!primitive.decoded) {
        if (!glb_decode_primitive(document, primitive)) { return; }
    }
    if (primitive.vertices == null
        || primitive.indices == null || primitive.index_count < 3) {
        return;
    }
    if (primitive.mode != GLB_MODE_TRIANGLES
        && primitive.mode != GLB_MODE_TRIANGLE_STRIP
        && primitive.mode != GLB_MODE_TRIANGLE_FAN) {
        return;
    }

    int* indices = primitive.indices;
    int color = glb_r_primitive_color(document, primitive, seed);
    Image* texture = glb_r_texture_image(viewer, primitive);
    int prim_tris = primitive.index_count / 3;
    int local_stride = 1;
    if (stride > 1 && prim_tris > 4000) {
        local_stride = (prim_tris + 3999) / 4000;
        if (local_stride > stride) { local_stride = stride; }
    }

    if (primitive.mode == GLB_MODE_TRIANGLE_FAN) {
        int fan_origin = indices[0];
        int tri_num = 0;
        for (int t = 1; t + 1 < primitive.index_count; t = t + 1) {
            if (tri_num - (tri_num / local_stride) * local_stride == 0) {
                glb_r_render_triangle_indices(viewer, primitive, node,
                                              fan_origin, indices[t], indices[t + 1],
                                              center_x, center_y, center_z, scale,
                                              camera_distance, yaw_cos, yaw_sin,
                                              pitch_cos, pitch_sin, color, texture, rendered);
            }
            tri_num = tri_num + 1;
        }
        return;
    }

    int t = 0;
    int tri_num = 0;
    while (t + 2 < primitive.index_count) {
        int ia = indices[t];
        int ib = indices[t + 1];
        int ic = indices[t + 2];
        if (primitive.mode == GLB_MODE_TRIANGLES) {
            t = t + 2;
        } else if (tri_num - (tri_num / 2) * 2 == 1) {
            int swap = ia;
            ia = ib;
            ib = swap;
        }
        if (tri_num - (tri_num / local_stride) * local_stride == 0) {
            glb_r_render_triangle_indices(viewer, primitive, node, ia, ib, ic,
                                          center_x, center_y, center_z, scale,
                                          camera_distance, yaw_cos, yaw_sin,
                                          pitch_cos, pitch_sin, color, texture, rendered);
        }
        tri_num = tri_num + 1;
        t = t + 1;
    }
}

fn glb_r_count_total_triangles(GlbDocument* document) -> int {
    if (document == null) { return 0; }
    int total = 0;
    GlbAccessor* accessors = document.accessors;
    if (document.node_count > 0 && document.nodes != null) {
        for (int n = 0; n < document.node_count; n = n + 1) {
            GlbNode* node = document.nodes + n * sizeof(GlbNode);
            if (node.mesh < 0 || node.mesh >= document.mesh_count) { continue; }
            GlbMesh* mesh = document.meshes + node.mesh * sizeof(GlbMesh);
            for (int p = 0; p < mesh.primitive_count; p = p + 1) {
                GlbPrimitive* prim = mesh.primitives + p * sizeof(GlbPrimitive);
                int count = 0;
                if (prim.decoded) {
                    count = prim.index_count;
                } else if (prim.indices_accessor >= 0 && prim.indices_accessor < document.accessor_count && accessors != null) {
                    GlbAccessor* acc = accessors + prim.indices_accessor * sizeof(GlbAccessor);
                    count = acc.count;
                } else if (prim.position_accessor >= 0 && prim.position_accessor < document.accessor_count && accessors != null) {
                    GlbAccessor* acc = accessors + prim.position_accessor * sizeof(GlbAccessor);
                    count = acc.count;
                }
                if (count >= 3) { total = total + count / 3; }
            }
        }
        return total;
    }
    for (int m = 0; m < document.mesh_count; m = m + 1) {
        GlbMesh* mesh = document.meshes + m * sizeof(GlbMesh);
        for (int p = 0; p < mesh.primitive_count; p = p + 1) {
            GlbPrimitive* prim = mesh.primitives + p * sizeof(GlbPrimitive);
            int count = 0;
            if (prim.decoded) {
                count = prim.index_count;
            } else if (prim.indices_accessor >= 0 && prim.indices_accessor < document.accessor_count && accessors != null) {
                GlbAccessor* acc = accessors + prim.indices_accessor * sizeof(GlbAccessor);
                count = acc.count;
            } else if (prim.position_accessor >= 0 && prim.position_accessor < document.accessor_count && accessors != null) {
                GlbAccessor* acc = accessors + prim.position_accessor * sizeof(GlbAccessor);
                count = acc.count;
            }
            if (count >= 3) { total = total + count / 3; }
        }
    }
    return total;
}

fn glb_r_clear_depth(GlbViewer* viewer) -> void {
    if (viewer == null || viewer.depth_buffer == null) { return; }
    float* depth_buf = viewer.depth_buffer;
    int total = viewer.width * viewer.height;
    for (int i = 0; i < total; i = i + 1) {
        depth_buf[i] = 0.0;
    }
}

fn glb_r_draw_background(GlbViewer* viewer) -> void {
    int w = viewer.width;
    int h = viewer.height;
    gui_fill_gradient_v(0, 0, w, h, gui_rgb(10, 18, 36), gui_rgb(30, 44, 64));
    int horizon = h * 65 / 100;
    gui_fill_rect(0, horizon, w, h - horizon, gui_rgb(22, 28, 34));
    gui_fill_gradient_v(0, horizon - 50, w, 70, gui_rgb(31, 48, 64), gui_rgb(22, 28, 34));
    for (int y = horizon + 20; y < h; y = y + 24) {
        gui_fill_rect(0, y, w, 1, gui_rgb(38, 48, 54));
    }
}

fn glb_r_draw_controls(GlbViewer* viewer) -> void {
    int panel_y = viewer.height - 65;
    int panel = gui_rgb(18, 27, 42);
    int border = gui_rgb(80, 116, 155);
    gui_fill_rounded_rect(14, panel_y, 320, 50, 6, panel);
    gui_draw_rounded_rect(14, panel_y, 320, 50, 6, border);
    gui_draw_text_fg(24, panel_y + 8, "[WASD] move  [Q/E] height  [J/L] sun",
                     gui_rgb(220, 232, 245), 255);
    gui_draw_text_fg(24, panel_y + 27, "[Arrows] orbit  [F] flip  [R] reset",
                     gui_rgb(160, 190, 215), 255);
}

// =============================================================================
// Public GLB Viewer / Rendering Engine API
// =============================================================================

fn glb_viewer_set_texture_dir(GlbViewer* viewer, string dir) -> void {
    if (viewer == null) { return; }
    viewer.texture_root_addr = cast<int>(dir);
    viewer.texture_root_set = 1;
}

fn glb_viewer_set_screenshot(GlbViewer* viewer, string ppm_path) -> void {
    if (viewer == null) { return; }
    viewer.screenshot_path = ppm_path;
}

fn glb_viewer_save_screenshot(GlbViewer* viewer, string ppm_path) -> bool {
    if (viewer == null) { return false; }
    if (gui_save_ppm(ppm_path) == 0) {
        print("Frame dumped: "); print(ppm_path); print("\n");
        return true;
    }
    return false;
}

fn glb_viewer_close(GlbViewer* viewer) -> void {
    if (viewer == null) { return; }
    if (viewer.depth_buffer != null) {
        free(viewer.depth_buffer);
        viewer.depth_buffer = null;
    }
    glb_r_free_textures(viewer);
    if (viewer.document != null) {
        glb_free(viewer.document);
        viewer.document = null;
    }
    free(viewer);
}

fn glb_viewer_set_light(GlbViewer* viewer, float dx, float dy, float dz) -> void {
    if (viewer == null) { return; }
    float len_sq = dx * dx + dy * dy + dz * dz;
    if (len_sq < 0.00001) {
        viewer.light_dir_x = 0.55;
        viewer.light_dir_y = 0.72;
        viewer.light_dir_z = 0.42;
        return;
    }
    float inv_len = 1.0 / glb_r_sqrtf(len_sq);
    viewer.light_dir_x = dx * inv_len;
    viewer.light_dir_y = dy * inv_len;
    viewer.light_dir_z = dz * inv_len;
}

fn glb_viewer_set_light_intensity(GlbViewer* viewer, float intensity, float ambient) -> void {
    if (viewer == null) { return; }
    viewer.light_intensity = glb_r_clampf(intensity, 0.0, 2.0);
    viewer.ambient_strength = glb_r_clampf(ambient, 0.0, 1.5);
}

fn glb_viewer_set_camera(GlbViewer* viewer,
                         float cx, float cy, float cz,
                         float distance, float yaw, float pitch) -> void {
    if (viewer == null) { return; }
    viewer.center_x = cx;
    viewer.center_y = cy;
    viewer.center_z = cz;
    viewer.camera_distance = distance;
    viewer.yaw = yaw;
    viewer.pitch = pitch;
}

fn glb_viewer_set_quality(GlbViewer* viewer, int triangle_budget) -> void {
    if (viewer == null) { return; }
    viewer.triangle_budget = triangle_budget;
}

fn glb_viewer_get_bounds(GlbViewer* viewer,
                         float* min_x, float* min_y, float* min_z,
                         float* max_x, float* max_y, float* max_z) -> bool {
    if (viewer == null || viewer.document == null || !viewer.document.has_bounds) {
        return false;
    }
    *min_x = viewer.document.bounds_min_x;
    *min_y = viewer.document.bounds_min_y;
    *min_z = viewer.document.bounds_min_z;
    *max_x = viewer.document.bounds_max_x;
    *max_y = viewer.document.bounds_max_y;
    *max_z = viewer.document.bounds_max_z;
    return true;
}

fn glb_viewer_open(string glb_path, int width, int height, string title) -> GlbViewer* {
    if (width <= 0) { width = 800; }
    if (height <= 0) { height = 600; }

    GlbViewer* viewer = new GlbViewer;
    if (viewer == null) { return null; }
    viewer.document = null;
    viewer.width = width;
    viewer.height = height;
    viewer.depth_buffer = null;
    viewer.texture_images = null;
    viewer.texture_attempted = null;
    viewer.texture_root_addr = 0;
    viewer.texture_root_set = 0;
    viewer.center_x = 0.0;
    viewer.center_y = 0.0;
    viewer.center_z = 0.0;
    viewer.scale = 1.0;
    viewer.camera_distance = 10.0;
    viewer.initial_yaw = -0.68;
    viewer.initial_pitch = -0.34;
    viewer.yaw = viewer.initial_yaw;
    viewer.pitch = viewer.initial_pitch;
    viewer.move_x = 0.0;
    viewer.move_y = 0.0;
    viewer.move_z = 0.0;
    viewer.flipped = 0;
    viewer.triangle_budget = GLB_RENDER_DEFAULT_BUDGET;
    viewer.last_triangles = 0;
    viewer.frame_count = 0;
    viewer.single_frame = 0;
    viewer.title = title;
    viewer.screenshot_path = "/tmp/glb_viewer_frame.ppm";
    viewer.fov_scale = 1.20710678;
    viewer.light_intensity = 0.82;
    viewer.ambient_strength = 0.44;
    glb_viewer_set_light(viewer, 0.55, 0.72, 0.42);

    if (gui_init_window(width, height, title) != 0) {
        print("ERROR: cannot initialize GUI backend\n");
        free(viewer);
        return null;
    }
    gui_read_mouse();
    gui_clear(gui_rgb(7, 14, 30));
    glb_r_draw_background(viewer);
    gui_draw_text_fg(16, 16, "GLB viewer | Loading model...",
                     gui_rgb(235, 240, 250), 255);
    gui_draw_text_fg(16, 38, glb_path, gui_rgb(170, 185, 205), 255);
    gui_present();
    gui_read_mouse();

    GlbDocument* document = glb_load(glb_path);
    if (document == null || !document.valid) {
        print("ERROR: ");
        if (document != null) { print(document.error); }
        print("\n");
        if (document != null) { glb_free(document); }
        free(viewer);
        return null;
    }
    viewer.document = document;

    if (document.node_count > 0) {
        glb_compute_world_matrices(document);
    }
    if (!glb_compute_bounds(document)) {
        print("ERROR: GLB contains no geometry\n");
        glb_viewer_close(viewer);
        return null;
    }

    float min_x = document.bounds_min_x; float min_y = document.bounds_min_y;
    float min_z = document.bounds_min_z; float max_x = document.bounds_max_x;
    float max_y = document.bounds_max_y; float max_z = document.bounds_max_z;
    viewer.center_x = (min_x + max_x) * 0.5;
    viewer.center_y = (min_y + max_y) * 0.5;
    viewer.center_z = (min_z + max_z) * 0.5;
    float span_x = max_x - min_x;
    float span_y = max_y - min_y;
    float span_z = max_z - min_z;
    float span = glb_r_maxf(span_x, glb_r_maxf(span_y, span_z));
    if (span < 0.001) { span = 1.0; }
    viewer.scale = 8.5 / span;
    float camera_radius = span * 0.8660254;
    viewer.camera_distance = camera_radius * 0.92 * viewer.scale;

    viewer.depth_buffer = alloc<float>(width * height * 2);
    if (viewer.depth_buffer == null) {
        print("ERROR: out of memory for depth buffer\n");
        glb_viewer_close(viewer);
        return null;
    }

    if (document.texture_count > 0) {
        viewer.texture_images = cast<char**>(alloc<Image*>(document.texture_count));
        viewer.texture_attempted = alloc<int>(document.texture_count);
        if (viewer.texture_images == null || viewer.texture_attempted == null) {
            print("ERROR: out of memory for texture cache\n");
            glb_viewer_close(viewer);
            return null;
        }
        Image** img_base = cast<Image**>(viewer.texture_images);
        int* att_base = viewer.texture_attempted;
        for (int ti = 0; ti < document.texture_count; ti = ti + 1) {
            img_base[ti] = null;
            att_base[ti] = 0;
        }
    }

    print("Bounds min_x="); print(min_x);
    print(" max_x="); print(max_x);
    print(" min_y="); print(min_y);
    print(" max_y="); print(max_y);
    print(" min_z="); print(min_z);
    print(" max_z="); print(max_z);
    print(" scale="); print(viewer.scale);
    print(" camera_distance="); print(viewer.camera_distance);
    print("\n");

    return viewer;
}

fn glb_viewer_render_frame(GlbViewer* viewer) -> int {
    if (viewer == null || viewer.document == null) { return 0; }
    GlbDocument* document = viewer.document;
    glb_r_clear_depth(viewer);
    gui_clear(gui_rgb(7, 14, 30));
    glb_r_draw_background(viewer);

    float view_yaw = viewer.yaw;
    if (viewer.flipped == 1) { view_yaw = viewer.yaw + 3.14159265; }
    float yaw_cos = glb_r_cosf(view_yaw);
    float yaw_sin = glb_r_sinf(view_yaw);
    float pitch_cos = glb_r_cosf(viewer.pitch);
    float pitch_sin = glb_r_sinf(viewer.pitch);

    float cx = viewer.center_x + viewer.move_x;
    float cy = viewer.center_y + viewer.move_y;
    float cz = viewer.center_z + viewer.move_z;

    int total_tris = glb_r_count_total_triangles(document);
    int stride = 1;
    if (viewer.triangle_budget > 0 && total_tris > viewer.triangle_budget) {
        stride = (total_tris + viewer.triangle_budget - 1) / viewer.triangle_budget;
        if (stride < 1) { stride = 1; }
    }

    int rendered = 0;
    int seed = 0;
    if (document.node_count > 0 && document.nodes != null) {
        for (int n = 0; n < document.node_count; n = n + 1) {
            GlbNode* node = document.nodes + n * sizeof(GlbNode);
            if (node.mesh < 0 || node.mesh >= document.mesh_count) { continue; }
            GlbMesh* mesh = document.meshes + node.mesh * sizeof(GlbMesh);
            for (int p = 0; p < mesh.primitive_count; p = p + 1) {
                GlbPrimitive* primitive = mesh.primitives + p * sizeof(GlbPrimitive);
                glb_r_render_primitive(viewer, primitive, node, seed, stride,
                                       cx, cy, cz, viewer.scale,
                                       viewer.camera_distance,
                                       yaw_cos, yaw_sin, pitch_cos, pitch_sin,
                                       &rendered);
                seed = seed + 1;
            }
        }
    } else {
        for (int m = 0; m < document.mesh_count; m = m + 1) {
            GlbMesh* mesh = document.meshes + m * sizeof(GlbMesh);
            for (int p = 0; p < mesh.primitive_count; p = p + 1) {
                GlbPrimitive* primitive = mesh.primitives + p * sizeof(GlbPrimitive);
                glb_r_render_primitive(viewer, primitive, null, seed, stride,
                                       cx, cy, cz, viewer.scale,
                                       viewer.camera_distance,
                                       yaw_cos, yaw_sin, pitch_cos, pitch_sin,
                                       &rendered);
                seed = seed + 1;
            }
        }
    }

    viewer.last_triangles = rendered;
    if (viewer.frame_count == 0) {
        print("First frame triangles=");
        print(rendered);
        print("\n");
    }

    gui_draw_text_fg(16, 16, "GLB viewer | Arrows orbit/pitch | ESC quit",
                     gui_rgb(235, 240, 250), 255);
    gui_draw_text_fg(16, 38, "Integrated GLB Renderer",
                     gui_rgb(170, 185, 205), 255);
    glb_r_draw_controls(viewer);
    if (viewer.frame_count == 0 && cast<char*>(viewer.screenshot_path) != null) {
        glb_viewer_save_screenshot(viewer, viewer.screenshot_path);
    }
    gui_present();
    viewer.frame_count = viewer.frame_count + 1;
    return rendered;
}

fn glb_viewer_handle_input(GlbViewer* viewer) -> bool {
    if (viewer == null) { return false; }
    if (gui_close_requested() != 0) { return false; }
    gui_read_mouse();
    while (gui_key_available() > 0) {
        int key = gui_key_poll();
        if (key == 27) { return false; }
        if (key == 130) { viewer.yaw = viewer.yaw - 0.08; }
        if (key == 131) { viewer.yaw = viewer.yaw + 0.08; }
        if (key == 128) { viewer.pitch = glb_r_clampf(viewer.pitch - 0.04, -1.20, 0.25); }
        if (key == 129) { viewer.pitch = glb_r_clampf(viewer.pitch + 0.04, -1.20, 0.25); }
        if (key == 119) { viewer.move_z = viewer.move_z + 0.35; }
        if (key == 115) { viewer.move_z = viewer.move_z - 0.35; }
        if (key == 97) { viewer.move_x = viewer.move_x - 0.35; }
        if (key == 100) { viewer.move_x = viewer.move_x + 0.35; }
        if (key == 113) { viewer.move_y = viewer.move_y + 0.20; }
        if (key == 101) { viewer.move_y = viewer.move_y - 0.20; }
        if (key == 102) { viewer.flipped = 1 - viewer.flipped; }
        if (key == 106) {
            float nlx = viewer.light_dir_x * 0.98 - viewer.light_dir_z * 0.199;
            float nlz = viewer.light_dir_x * 0.199 + viewer.light_dir_z * 0.98;
            glb_viewer_set_light(viewer, nlx, viewer.light_dir_y, nlz);
        }
        if (key == 108) {
            float nlx = viewer.light_dir_x * 0.98 + viewer.light_dir_z * 0.199;
            float nlz = 0.0 - viewer.light_dir_x * 0.199 + viewer.light_dir_z * 0.98;
            glb_viewer_set_light(viewer, nlx, viewer.light_dir_y, nlz);
        }
        if (key == 114) {
            viewer.yaw = viewer.initial_yaw;
            viewer.pitch = viewer.initial_pitch;
            viewer.move_x = 0.0;
            viewer.move_y = 0.0;
            viewer.move_z = 0.0;
            viewer.flipped = 0;
        }
    }
    return true;
}

fn glb_viewer_run_args(string default_path, int argc, char** argv) -> int {
    string path = default_path;
    int single_frame = 0;
    int tex_dir_addr = 0;
    if (argc > 1) { path = argv[1]; }
    if (argc > 2) {
        if (str_equals(argv[2], "--once")) {
            single_frame = 1;
        } else {
            tex_dir_addr = cast<int>(argv[2]);
        }
    }
    if (argc > 3 && str_equals(argv[3], "--once")) { single_frame = 1; }

    print("Loading GLB viewer scene: ");
    print(path);
    print("\n");

    GlbViewer* viewer = glb_viewer_open(path, 800, 600, "Magnetar GLB Viewer");
    if (viewer == null) { return 1; }
    if (tex_dir_addr != 0) {
        viewer.texture_root_addr = tex_dir_addr;
        viewer.texture_root_set = 1;
    }
    viewer.single_frame = single_frame;

    while (glb_viewer_handle_input(viewer)) {
        glb_viewer_render_frame(viewer);
        if (viewer.single_frame == 1) { break; }
        sleep_ms(16);
    }

    glb_viewer_close(viewer);
    return 0;
}

fn glb_viewer_run(string glb_path) -> int {
    print("Loading GLB viewer scene: ");
    print(glb_path);
    print("\n");
    GlbViewer* viewer = glb_viewer_open(glb_path, 800, 600, "Magnetar GLB Viewer");
    if (viewer == null) { return 1; }
    while (glb_viewer_handle_input(viewer)) {
        glb_viewer_render_frame(viewer);
        sleep_ms(16);
    }
    glb_viewer_close(viewer);
    return 0;
}
