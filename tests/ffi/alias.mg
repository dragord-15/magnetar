fn native_add(int a, int b) -> int {
    return a + b;
}

extern fn add(int a, int b) -> int as "native_add";

fn main() -> int {
    return add(20, 22);
}
