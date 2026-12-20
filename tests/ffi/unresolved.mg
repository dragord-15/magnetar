extern "c" fn mag_missing_symbol(int x) -> int from "does_not_exist";

fn main() -> int {
    return mag_missing_symbol(1);
}
