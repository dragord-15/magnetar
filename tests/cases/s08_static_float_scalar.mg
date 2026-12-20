extern fn print_float(float v) -> void;

static float A = 0.0;

fn main() {
    A = 0.051;
    print_float(A);
    print(" ");
    A = A - 0.016666668;
    print_float(A);
    print("\n");
}
