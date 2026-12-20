use "lib/codeai.mg";
use "lib/string.mg";
use "lib/file.mg";

static CodeAiModel* G_CODEAI_CHAT_MODEL = null;
static int G_CODEAI_CHAT_MODEL_OK = 0;

struct CodeAiChat {
    int ready;
};

fn codeai_chat_clean(string s) -> string {
    string low = str_to_lower(s);
    char* p = cast<char*>(low);
    int n = len(low);
    char* buf = alloc<char>(n + 1);
    int j = 0;
    for (int i = 0; i < n; i = i + 1) {
        char c = *(p + i);
        if (c == '\n' || c == '\r' || c == '\t') { c = ' '; }
        *(buf + j) = c;
        j = j + 1;
    }
    *(buf + j) = 0;
    string out = str_clone(str_trim(cast<string>(buf)));
    return out;
}

fn codeai_chat_word_score(string prompt, string q) -> int {
    char* p = cast<char*>(q);
    int n = len(q);
    int i = 0;
    int start = -1;
    int score = 0;
    while (i <= n) {
        if (i == n || *(p + i) == ' ') {
            if (i > start) {
                string term = str_substr(q, start, i - start);
                if (len(term) > 2 && str_contains(prompt, term)) { score = score + 1; }
            }
            start = i + 1;
        }
        i = i + 1;
    }
    return score;
}

fn codeai_chat_known_answer(string prompt) -> string {
    string text = file_read_all("datasets/codeai_chat.txt");
    char* p = cast<char*>(text);
    int n = len(text);
    int start = 0;
    int i = 0;
    string pending = "";
    string best = "";
    int best_score = 0;
    while (i <= n) {
        if (i == n || *(p + i) == '\n') {
            string line = str_trim(str_substr(text, start, i - start));
            if (str_starts_with(line, "q ")) {
                pending = codeai_chat_clean(str_substr(line, 2, len(line) - 2));
            }
            else if (str_starts_with(line, "a ")) {
                string answer = str_substr(line, 2, len(line) - 2);
                if (str_equals(prompt, pending)) { return answer; }
                int score = codeai_chat_word_score(prompt, pending);
                if (score > best_score) {
                    best_score = score;
                    best = answer;
                }
            }
            start = i + 1;
        }
        i = i + 1;
    }
    if (best_score < 2 && len(prompt) > 12) { return ""; }
    return best;
}

fn codeai_chat_model_answer(string prompt) -> string {
    if (G_CODEAI_CHAT_MODEL_OK == 0 || G_CODEAI_CHAT_MODEL == null) { return ""; }
    string seed = str_concat("user ", str_concat(prompt, "\nbot "));
    string full = codeai_complete(G_CODEAI_CHAT_MODEL, seed, 160);
    int pos = str_index_of(full, "bot ");
    if (pos >= 0) { pos = pos + 4; }
    else { pos = 0; }
    int rest_len = len(full) - pos;
    if (rest_len <= 0) { return ""; }
    string rest = str_substr(full, pos, rest_len);
    int nl = str_index_of(rest, "\n");
    string reply = rest;
    if (nl > 0) { reply = str_substr(rest, 0, nl); }
    reply = str_trim(reply);
    if (len(reply) > 180) { reply = str_substr(reply, 0, 180); }
    if (len(reply) == 0 || str_contains(reply, "user ") || str_contains(reply, "bot ")) { return ""; }
    return reply;
}

fn codeai_chat_init(CodeAiChat* c, string model_path, string knowledge_path) -> bool {
    G_CODEAI_CHAT_MODEL = new CodeAiModel;
    codeai_init(G_CODEAI_CHAT_MODEL, 0.08);
    G_CODEAI_CHAT_MODEL_OK = codeai_load(G_CODEAI_CHAT_MODEL, model_path);
    c.ready = 1;
    return G_CODEAI_CHAT_MODEL_OK == 1 || len(file_read_all(knowledge_path)) > 0;
}

fn codeai_chat_count(CodeAiChat* c) -> int {
    string text = file_read_all("datasets/codeai_chat.txt");
    char* p = cast<char*>(text);
    int n = len(text);
    int count = 0;
    int i = 0;
    while (i < n - 1) {
        if (*(p + i) == 'q' && *(p + (i + 1)) == ' ') { count = count + 1; }
        i = i + 1;
    }
    return count;
}

fn codeai_chat_reply(CodeAiChat* c, string text) -> string {
    string prompt = codeai_chat_clean(text);
    if (len(prompt) == 0) { return "Please type a question."; }
    string known = codeai_chat_known_answer(prompt);
    if (len(known) > 0) { return known; }
    string generated = codeai_chat_model_answer(prompt);
    if (len(generated) > 0) { return generated; }
    return "I am Falcon AI. Ask me about Magnetar code AI or this project.";
}

fn codeai_chat_free(CodeAiChat* c) -> void {
    if (G_CODEAI_CHAT_MODEL != null) {
        codeai_free(G_CODEAI_CHAT_MODEL);
        free(G_CODEAI_CHAT_MODEL);
        G_CODEAI_CHAT_MODEL = null;
    }
    G_CODEAI_CHAT_MODEL_OK = 0;
    c.ready = 0;
}
