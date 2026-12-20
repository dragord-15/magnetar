use "lib/json.mg";

fn main() -> int {
    string root = "[{\"mesh\":0},{\"mesh\":1},{\"mesh\":2}]";
    print("count="); print(json_array_count(root));
    for (int i = 0; i < 3; i = i + 1) {
        string item = json_array_get_raw(root, i);
        print(" item="); print(item); print(" mesh="); print(json_get_int(item, "mesh", -1)); print("\n");
        free(cast<char*>(item));
    }
    return 0;
}
