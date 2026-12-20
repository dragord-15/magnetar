use "lib/nn.mg";
use "lib/string.mg";
use "lib/file.mg";

const int CODEAI_VOCAB = 48;
const int CODEAI_CTX = 4;
const int CODEAI_HIDDEN = 64;

struct CodeAiModel {
    NeuralNetwork* net;
    float* x;
    float* y;
};

fn codeai_vocab() -> string {
    return "abcdefghijklmnopqrstuvwxyz0123456789 \n_{}();=+-/";
}

fn codeai_char_id(char c) -> int {
    char v = c;
    if (v >= 'A' && v <= 'Z') { v = cast<char>(cast<int>(v) + 32); }
    if (v == '\r' || v == '\t' || v == '\v' || v == '\f') { return 36; }
    string vocab = codeai_vocab();
    char* p = cast<char*>(vocab);
    int i = 0;
    while (*(p + i) != 0) {
        if (*(p + i) == v) { return i; }
        i = i + 1;
    }
    return 36;
}

fn codeai_id_char(int id) -> char {
    if (id < 0 || id >= CODEAI_VOCAB) { return ' '; }
    char* p = cast<char*>(codeai_vocab());
    return *(p + id);
}

fn codeai_zero_float(float* v, int n) -> void {
    for (int i = 0; i < n; i = i + 1) { v[i] = 0.0; }
}

fn codeai_make_input(CodeAiModel* m, int* ctx) -> void {
    float* x = m.x;
    codeai_zero_float(x, CODEAI_CTX * CODEAI_VOCAB);
    for (int k = 0; k < CODEAI_CTX; k = k + 1) {
        int id = ctx[k];
        if (id >= 0 && id < CODEAI_VOCAB) {
            x[k * CODEAI_VOCAB + id] = 1.0;
        }
    }
}

fn codeai_argmax(float* v, int n) -> int {
    int best = 0;
    float top = v[0];
    for (int i = 1; i < n; i = i + 1) {
        if (v[i] > top) { top = v[i]; best = i; }
    }
    return best;
}

fn codeai_init(CodeAiModel* m, float lr) -> void {
    m.net = new NeuralNetwork;
    nn_init(m.net, lr);
    nn_add_layer(m.net, CODEAI_CTX * CODEAI_VOCAB, CODEAI_HIDDEN, NN_ACT_RELU);
    nn_add_layer(m.net, CODEAI_HIDDEN, CODEAI_VOCAB, NN_ACT_SIGMOID);
    m.x = alloc<float>(CODEAI_CTX * CODEAI_VOCAB);
    m.y = alloc<float>(CODEAI_VOCAB);
    codeai_zero_float(m.x, CODEAI_CTX * CODEAI_VOCAB);
    codeai_zero_float(m.y, CODEAI_VOCAB);
}

fn codeai_free(CodeAiModel* m) -> void {
    if (m.x != null) { free(m.x); m.x = null; }
    if (m.y != null) { free(m.y); m.y = null; }
    if (m.net != null) { nn_free(m.net); free(m.net); m.net = null; }
}

fn codeai_params(CodeAiModel* m) -> int {
    int total = 0;
    for (int k = 0; k < m.net.num_layers; k = k + 1) {
        DenseLayer* l = nn_get_layer(m.net, k);
        if (l != null) {
            total = total + l.weights.rows * l.weights.cols + l.out_features;
        }
    }
    return total;
}

fn codeai_fit_text(CodeAiModel* m, string text, int epochs, int max_chars, int print_every) -> void {
    int n = len(text);
    char* p = cast<char*>(text);
    int ep = 1;
    while (ep <= epochs) {
        int ctx[4];
        for (int k = 0; k < CODEAI_CTX; k = k + 1) { ctx[k] = 0; }
        float epoch_loss = 0.0;
        int used = 0;
        int i = 0;
        while (i < n && used < max_chars) {
            char c = *(p + i);
            if (c != '\r') {
                int id = codeai_char_id(c);
                codeai_make_input(m, ctx);
                float* target = m.y;
                codeai_zero_float(target, CODEAI_VOCAB);
                target[id] = 1.0;
                epoch_loss = epoch_loss + nn_train_step(m.net, m.x, m.y);
                for (int k = 0; k < CODEAI_CTX - 1; k = k + 1) { ctx[k] = ctx[k + 1]; }
                ctx[CODEAI_CTX - 1] = id;
                used = used + 1;
            }
            i = i + 1;
        }
        if (print_every > 0 && (ep == 1 || ep == epochs || ep % print_every == 0)) {
            print("epoch ");
            print(ep);
            print("/");
            print(epochs);
            print(" loss ");
            if (used > 0) { print(epoch_loss / cast<float>(used)); }
            else { print(0.0); }
            print(" samples ");
            print(used);
            print("\n");
        }
        ep = ep + 1;
    }
}

fn codeai_eval_text(CodeAiModel* m, string text, int max_chars) -> float {
    int n = len(text);
    char* p = cast<char*>(text);
    int ctx[4];
    for (int k = 0; k < CODEAI_CTX; k = k + 1) { ctx[k] = 0; }
    int seen = 0;
    int correct = 0;
    int total = 0;
    int i = 0;
    while (i < n && total < max_chars) {
        char c = *(p + i);
        if (c != '\r') {
            int id = codeai_char_id(c);
            if (seen >= CODEAI_CTX) {
                float* out = m.y;
                codeai_make_input(m, ctx);
                nn_forward(m.net, m.x, out);
                if (codeai_argmax(out, CODEAI_VOCAB) == id) { correct = correct + 1; }
                total = total + 1;
            }
            for (int k = 0; k < CODEAI_CTX - 1; k = k + 1) { ctx[k] = ctx[k + 1]; }
            ctx[CODEAI_CTX - 1] = id;
            seen = seen + 1;
        }
        i = i + 1;
    }
    if (total <= 0) { return 0.0; }
    return cast<float>(correct) * 1.0 / cast<float>(total);
}

fn codeai_predict_next(CodeAiModel* m, string context, int* out_id) -> float {
    int ctx[4];
    for (int k = 0; k < CODEAI_CTX; k = k + 1) { ctx[k] = 0; }
    int n = len(context);
    char* p = cast<char*>(context);
    int start = n - CODEAI_CTX;
    if (start < 0) { start = 0; }
    int i = start;
    while (i < n) {
        char c = *(p + i);
        if (c != '\r') {
            int id = codeai_char_id(c);
            for (int k = 0; k < CODEAI_CTX - 1; k = k + 1) { ctx[k] = ctx[k + 1]; }
            ctx[CODEAI_CTX - 1] = id;
        }
        i = i + 1;
    }
    float* out = m.y;
    codeai_make_input(m, ctx);
    nn_forward(m.net, m.x, out);
    int best = codeai_argmax(out, CODEAI_VOCAB);
    *out_id = best;
    return out[best];
}

fn codeai_complete(CodeAiModel* m, string prompt, int nchars) -> string {
    string out = str_clone(prompt);
    int i = 0;
    while (i < nchars) {
        int id = 37;
        codeai_predict_next(m, out, &id);
        char buf[2];
        buf[0] = codeai_id_char(id);
        buf[1] = 0;
        out = str_concat(out, cast<string>(buf));
        i = i + 1;
    }
    return out;
}

fn codeai_str_to_float(string s, int* pos) -> float {
    char* p = cast<char*>(s);
    int n = len(s);
    int i = *pos;
    while (i < n) {
        char c = *(p + i);
        if ((c >= '0' && c <= '9') || c == '-' || c == '+' || c == '.') { break; }
        i = i + 1;
    }
    int sign = 1;
    if (i < n && *(p + i) == '-') { sign = 0 - 1; i = i + 1; }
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
    *pos = i;
    return cast<float>(sign) * value;
}

fn codeai_save(CodeAiModel* m, string path) -> bool {
    int fd = file_open(path, "w");
    if (fd < 0) { return false; }
    file_write_str(fd, "codeai\n");
    file_write_line(fd, int_to_str(CODEAI_VOCAB));
    file_write_line(fd, int_to_str(CODEAI_CTX));
    file_write_line(fd, int_to_str(CODEAI_HIDDEN));
    file_write_line(fd, int_to_str(m.net.num_layers));
    for (int k = 0; k < m.net.num_layers; k = k + 1) {
        DenseLayer* l = nn_get_layer(m.net, k);
        for (int r = 0; r < l.weights.rows; r = r + 1) {
            for (int c = 0; c < l.weights.cols; c = c + 1) {
                file_write_line(fd, float_to_str(mat_get(l.weights, r, c), 6));
            }
        }
        float* b = l.biases;
        for (int i = 0; i < l.out_features; i = i + 1) {
            file_write_line(fd, float_to_str(b[i], 6));
        }
    }
    file_close(fd);
    return true;
}

fn codeai_load(CodeAiModel* m, string path) -> bool {
    string text = file_read_all(path);
    if (len(text) < 16) { return false; }
    int pos = 0;
    int vocab = cast<int>(codeai_str_to_float(text, &pos));
    int ctx = cast<int>(codeai_str_to_float(text, &pos));
    int hidden = cast<int>(codeai_str_to_float(text, &pos));
    int layers = cast<int>(codeai_str_to_float(text, &pos));
    if (vocab != CODEAI_VOCAB || ctx != CODEAI_CTX || hidden != CODEAI_HIDDEN) { return false; }
    if (layers != m.net.num_layers) { return false; }
    for (int k = 0; k < layers; k = k + 1) {
        DenseLayer* l = nn_get_layer(m.net, k);
        for (int r = 0; r < l.weights.rows; r = r + 1) {
            for (int c = 0; c < l.weights.cols; c = c + 1) {
                mat_set(l.weights, r, c, codeai_str_to_float(text, &pos));
            }
        }
        float* b = l.biases;
        for (int i = 0; i < l.out_features; i = i + 1) {
            b[i] = codeai_str_to_float(text, &pos);
        }
    }
    return true;
}
