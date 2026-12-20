extern fn print_float(float v) -> void;
static float * gf;
static int * gi;
static char * gc;

fn fill() -> void {
    gf[0] = 12.5;
    gf[1] = 23.5;
    gf[2] = 34.5;
    gi[1] = 8;
    gc[1] = 66;
    gc[2] = 0;
}

fn main() {
    gf = alloc < float > (4);
    gi = alloc < int > (4);
    gc = alloc < char > (4);
    fill();
    print_float(gf[0]);
    print(" ");
    print_float(gf[1]);
    print(" ");
    print_float(gf[2]);
    print("|");
    print(gi[1]);
    print(" ");
    print(gc[1]);
    print("\n");
}
