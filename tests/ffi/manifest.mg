extern "c" fn puts(string s) -> int from "libc";
extern "sysv" fn write(int fd, string buf, int len) -> int as "mag_write";
extern fn add(int a, int b) -> int as "native_add";
extern fn helper(int x) -> int;

fn main() -> int {
    return 0;
}
