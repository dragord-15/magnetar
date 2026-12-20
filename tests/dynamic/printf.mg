extern "c" fn printf(string fmt) -> int from "libc.so.6";

fn main() -> int {
    printf("magnetar dynamic\n");
    return 0;
}
