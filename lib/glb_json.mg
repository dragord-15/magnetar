// ============================================================================
// Small JSON adapters used by the GLB loader
// ============================================================================
// glTF metadata is JSON, while the actual vertex data is binary.  Magnetar's
// json.mg deliberately exposes a lightweight json_value-value API; these helpers keep
// the GLB parser independent from a heavier DOM representation.

use "glb_types.mg";
use "json.mg";
use "string.mg";

fn glb_strdup(string source) -> string {
    char* empty = alloc<char>(1);
    if (empty == null) { return ""; }
    *empty = cast<char>(0);
    if (cast<char*>(source) == null) {
        return cast<string>(empty);
    }
    int n = len(source);
    char* out = alloc<char>(n + 1);
    if (out == null) { return cast<string>(empty); }
    char* p = cast<char*>(source);
    for (int i = 0; i < n; i = i + 1) {
        *(out + i) = *(p + i);
    }
    *(out + n) = cast<char>(0);
    free(empty);
    return cast<string>(out);
}

// Return a JSON json_value value and report whether the returned string is heap-owned.
// json_get_raw() returns the literal "" when a key is absent, so callers must
// release only values for which owned == 1.
fn glb_json_raw(string object, string key, int* owned) -> string {
    if (!json_has_key(object, key)) {
        *owned = 0;
        return "";
    }
    *owned = 1;
    return json_get_raw(object, key);
}

fn glb_json_release(string value, int owned) -> void {
    if (owned == 1) {
        char* ptr = cast<char*>(value);
        if (ptr != null) { free(ptr); }
    }
}

fn glb_json_copy_slice(char* data, int start, int end) -> string {
    if (data == null || start < 0 || end < start) { return ""; }
    char* out = alloc<char>(end - start + 1);
    if (out == null) { return ""; }
    for (int i = start; i < end; i = i + 1) {
        *(out + i - start) = *(data + i);
    }
    *(out + end - start) = cast<char>(0);
    return cast<string>(out);
}

fn glb_json_skip_space(char* data, int length, int* position) -> void {
    while (*position < length) {
        int c = cast<int>(*(data + *position)) & 255;
        if (c != 32 && c != 9 && c != 10 && c != 13) { return; }
        *position = *position + 1;
    }
}

fn glb_json_string_end(char* data, int length, int start) -> int {
    int position = start + 1;
    while (position < length) {
        int c = cast<int>(*(data + position)) & 255;
        if (c == 92) {
            position = position + 2;
        } else if (c == 34) {
            return position + 1;
        } else {
            position = position + 1;
        }
    }
    return length;
}

fn glb_json_value_end(char* data, int length, int start) -> int {
    if (start >= length) { return start; }
    int first = cast<int>(*(data + start)) & 255;
    if (first == 34) { return glb_json_string_end(data, length, start); }
    if (first != 123 && first != 91) {
        int primitive_end = start;
        while (primitive_end < length) {
            int c = cast<int>(*(data + primitive_end)) & 255;
            if (c == 44 || c == 125 || c == 93) { break; }
            primitive_end = primitive_end + 1;
        }
        return primitive_end;
    }

    int depth = 0;
    int position = start;
    int in_string = 0;
    while (position < length) {
        int c = cast<int>(*(data + position)) & 255;
        if (in_string == 1) {
            if (c == 92) {
                position = position + 2;
            } else if (c == 34) {
                in_string = 0;
                position = position + 1;
            } else {
                position = position + 1;
            }
        } else if (c == 34) {
            in_string = 1;
            position = position + 1;
        } else {
            if (c == 123 || c == 91) { depth = depth + 1; }
            if (c == 125 || c == 93) {
                depth = depth - 1;
                position = position + 1;
                if (depth == 0) { return position; }
                continue;
            }
            position = position + 1;
        }
    }
    return length;
}

// json_get_raw() intentionally supports nested objects but finds the first
// textual key. GLB roots may contain a nested scenes[].nodes key before the
// root nodes array, so this helper scans only direct children of the root.
fn glb_json_root_raw(string object, string key, int* owned) -> string {
    *owned = 0;
    if (object == null || key == null) { return ""; }
    char* data = cast<char*>(object);
    int length = len(object);
    int position = 0;
    glb_json_skip_space(data, length, &position);
    if (position >= length || (cast<int>(*(data + position)) & 255) != 123) {
        return "";
    }
    position = position + 1;
    while (position < length) {
        glb_json_skip_space(data, length, &position);
        if (position >= length || (cast<int>(*(data + position)) & 255) == 125) {
            break;
        }
        if ((cast<int>(*(data + position)) & 255) != 34) { break; }
        int key_start = position + 1;
        int key_end_quote = glb_json_string_end(data, length, position);
        int key_end = key_end_quote - 1;
        position = key_end_quote;
        glb_json_skip_space(data, length, &position);
        if (position >= length || (cast<int>(*(data + position)) & 255) != 58) { break; }
        position = position + 1;
        glb_json_skip_space(data, length, &position);
        int value_start = position;
        int value_end = glb_json_value_end(data, length, value_start);
        int matches = 0;
        int key_length = len(key);
        if (key_end - key_start == key_length) {
            string current_key = glb_json_copy_slice(data, key_start, key_end);
            matches = str_equals(current_key, key);
            free(cast<char*>(current_key));
        }
        if (matches == 1) {
            *owned = 1;
            return glb_json_copy_slice(data, value_start, value_end);
        }
        position = value_end;
        glb_json_skip_space(data, length, &position);
        if (position < length && (cast<int>(*(data + position)) & 255) == 44) {
            position = position + 1;
        }
    }
    return "";
}

fn glb_json_string(string object, string key) -> string {
    if (!json_has_key(object, key)) {
        return glb_strdup("");
    }
    string value = json_get_string(object, key, "");
    string result = glb_strdup(value);
    free(cast<char*>(value));
    return result;
}

fn glb_pow10(int exponent) -> float {
    // Keep this a plain multiply/divide loop. The previous exponentiation-by-
    // squaring version was miscompiled by the current Magnetar backend and
    // returned e^popcount(e) instead of 10^exponent for |exponent| > 0.
    int steps = exponent;
    if (steps < 0) { steps = 0 - steps; }
    if (steps > 320) { steps = 320; }
    float result = 1.0;
    int i = 0;
    if (exponent < 0) {
        while (i < steps) {
            result = result / 10.0;
            i = i + 1;
        }
    } else {
        while (i < steps) {
            result = result * 10.0;
            i = i + 1;
        }
    }
    return result;
}

// Parse a JSON number without relying on a libc strtod binding.
fn glb_parse_float(string token) -> float {
    if (cast<char*>(token) == null) { return 0.0; }
    char* p = cast<char*>(token);
    int n = len(token);
    int i = 0;
    while (i < n && (*(p + i) == ' ' || *(p + i) == '\t' || *(p + i) == '\n' || *(p + i) == '\r')) {
        i = i + 1;
    }

    int sign = 1;
    if (i < n && *(p + i) == '-') { sign = -1; i = i + 1; }
    else if (i < n && *(p + i) == '+') { i = i + 1; }

    float value = 0.0;
    while (i < n && *(p + i) >= '0' && *(p + i) <= '9') {
        value = value * 10.0 + cast<float>(cast<int>(*(p + i)) - 48);
        i = i + 1;
    }
    if (i < n && *(p + i) == '.') {
        i = i + 1;
        float scale = 0.1;
        while (i < n && *(p + i) >= '0' && *(p + i) <= '9') {
            value = value + cast<float>(cast<int>(*(p + i)) - 48) * scale;
            scale = scale / 10.0;
            i = i + 1;
        }
    }

    int exponent = 0;
    if (i < n && (*(p + i) == 'e' || *(p + i) == 'E')) {
        i = i + 1;
        int exponent_sign = 1;
        if (i < n && *(p + i) == '-') { exponent_sign = -1; i = i + 1; }
        else if (i < n && *(p + i) == '+') { i = i + 1; }
        while (i < n && *(p + i) >= '0' && *(p + i) <= '9') {
            if (exponent < 1000) {
                exponent = exponent * 10 + cast<int>(*(p + i)) - 48;
                if (exponent > 1000) { exponent = 1000; }
            }
            i = i + 1;
        }
        exponent = exponent * exponent_sign;
    }
    return cast<float>(sign) * value * glb_pow10(exponent);
}

fn glb_json_float(string object, string key, float fallback) -> float {
    int owned = 0;
    string json_value = glb_json_raw(object, key, &owned);
    if (owned == 0) { return fallback; }
    float value = glb_parse_float(json_value);
    glb_json_release(json_value, owned);
    return value;
}

fn glb_json_read_floats(string array_text, float* output, int capacity) -> int {
    if (output == null || capacity <= 0) { return 0; }
    int count = json_array_count(array_text);
    if (count > capacity) { count = capacity; }
    for (int i = 0; i < count; i = i + 1) {
        string item = json_array_get_raw(array_text, i);
        output[i] = glb_parse_float(item);
        if (len(item) > 0) { free(cast<char*>(item)); }
    }
    return count;
}

fn glb_json_read_ints(string array_text, int* output, int capacity) -> int {
    if (output == null || capacity <= 0) { return 0; }
    int count = json_array_count(array_text);
    if (count > capacity) { count = capacity; }
    for (int i = 0; i < count; i = i + 1) {
        string item = json_array_get_raw(array_text, i);
        output[i] = str_to_int(item);
        if (len(item) > 0) { free(cast<char*>(item)); }
    }
    return count;
}

fn glb_json_vec2(string object, string key, GlbVec2 fallback) -> GlbVec2 {
    int owned = 0;
    string json_value = glb_json_raw(object, key, &owned);
    if (owned == 0) { return fallback; }
    // Stack float arrays do not survive being passed to another function in the
    // current Magnetar runtime, so decode into a heap scratch buffer.
    float* values = alloc<float>(2);
    if (values == null) {
        glb_json_release(json_value, owned);
        return fallback;
    }
    values[0] = fallback.x;
    values[1] = fallback.y;
    glb_json_read_floats(json_value, values, 2);
    glb_json_release(json_value, owned);
    GlbVec2 result;
    result.x = values[0];
    result.y = values[1];
    free(values);
    return result;
}

fn glb_json_vec3(string object, string key, GlbVec3 fallback) -> GlbVec3 {
    int owned = 0;
    string json_value = glb_json_raw(object, key, &owned);
    if (owned == 0) { return fallback; }
    float* values = alloc<float>(3);
    if (values == null) {
        glb_json_release(json_value, owned);
        return fallback;
    }
    values[0] = fallback.x;
    values[1] = fallback.y;
    values[2] = fallback.z;
    glb_json_read_floats(json_value, values, 3);
    glb_json_release(json_value, owned);
    GlbVec3 result;
    result.x = values[0];
    result.y = values[1];
    result.z = values[2];
    free(values);
    return result;
}

fn glb_json_vec4(string object, string key, GlbVec4 fallback) -> GlbVec4 {
    int owned = 0;
    string json_value = glb_json_raw(object, key, &owned);
    if (owned == 0) { return fallback; }
    float* values = alloc<float>(4);
    if (values == null) {
        glb_json_release(json_value, owned);
        return fallback;
    }
    values[0] = fallback.x;
    values[1] = fallback.y;
    values[2] = fallback.z;
    values[3] = fallback.w;
    glb_json_read_floats(json_value, values, 4);
    glb_json_release(json_value, owned);
    GlbVec4 result;
    result.x = values[0];
    result.y = values[1];
    result.z = values[2];
    result.w = values[3];
    free(values);
    return result;
}

fn glb_json_matrix(string object, string key, int* present) -> float* {
    *present = 0;
    int owned = 0;
    string json_value = glb_json_raw(object, key, &owned);
    if (owned == 0) { return null; }
    int count = json_array_count(json_value);
    if (count < 16) {
        glb_json_release(json_value, owned);
        return null;
    }
    float* matrix = alloc<float>(16);
    if (matrix == null) {
        glb_json_release(json_value, owned);
        return null;
    }
    glb_json_read_floats(json_value, matrix, 16);
    glb_json_release(json_value, owned);
    *present = 1;
    return matrix;
}

fn glb_json_string_array(string array_text, string** output) -> int {
    int count = json_array_count(array_text);
    if (count <= 0) {
        *output = null;
        return 0;
    }
    string* values = alloc<string>(count);
    if (values == null) {
        *output = null;
        return 0;
    }
    for (int i = 0; i < count; i = i + 1) {
        string item = json_array_get(array_text, i);
        values[i] = glb_strdup(item);
        if (len(item) > 0) { free(cast<char*>(item)); }
    }
    *output = values;
    return count;
}
