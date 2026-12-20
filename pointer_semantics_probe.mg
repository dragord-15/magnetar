fn main() -> int {
    int* p = alloc<int>(4);
    p[0] = 10;
    p[1] = 20;
    p[2] = 30;
    print("sizeof="); print(sizeof(int));
    print(" p="); print(cast<int>(p));
    print(" p+1="); print(cast<int>(p + 1));
    print(" p+sizeof="); print(cast<int>(p + sizeof(int)));
    print(" values="); print(*(p + 1)); print("/"); print(*(p + sizeof(int))); print("\n");
    return 0;
}
