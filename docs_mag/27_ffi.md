# FFI / extern functions

Magnetar supports typed foreign declarations with `extern fn`. The declaration
has no body; it tells the compiler that the symbol is supplied elsewhere.

## Syntax

```magnetar
extern fn helper(int x) -> int;
extern "c" fn putchar(int c) -> int;
extern fn add(int a, int b) -> int as "native_add";
extern "c" fn write(int fd, string buf, int len) -> int from "libc";
```

- `extern fn` uses the Magnetar stack ABI by default.
- `extern "c" fn` selects the platform C ABI. `"sysv"` and `"aapcs64"` are
  accepted as aliases for `"c"`.
- `as "symbol"` declares the linker symbol name when it differs from the
  Magnetar function name. Calls and object relocations use that symbol.
- `from "library"` records the shared-library name used by `--link`. It is also
  printed by `--ffi-list`.

## Inspecting declarations

```bash
./magc program.mg --ffi-list
```

Output columns are `name`, `abi`, `library`, and `symbol`. Missing library and
symbol values print as `-`.

## C ABI limits in this version

`extern "c"` currently supports:

- integer, bool, char, byte, word, dword, qword, and pointer parameters;
- up to six parameters;
- integer, bool, char, and pointer return values.

Float/any/struct parameters and float/any/struct returns are rejected with a
diagnostic instead of generating a wrong call sequence. Variadic C calls are
not supported yet.

## Linking behavior

Known Magnetar externs keep their existing builtin stubs. A `C ABI` extern that
has no definition and no safe stub is a hard error: the compiler never emits a
wrong-ABI stub silently.

Magnetar object files and the `mag` linker remain the supported way to combine
translation units:

```bash
./magc -c lib_object.mg -o lib_object.o --entry native_add
./magc -c main_object.mg -o main_object.o
./mag lib_object.o main_object.o -o app
```

## Dynamic linking

`--link` produces a dynamic ELF on x86_64. Every `from "..."` declaration adds
a `DT_NEEDED` entry; called C ABI externs get `.dynsym` entries and
`R_X86_64_GLOB_DAT` relocations resolved through `/lib64/ld-linux-x86-64.so.2`.

```bash
./magc program.mg --link -o program
readelf -d program
readelf -l program
readelf --dyn-syms program
readelf -r program
```

`--link` is ELF-only, x86_64-only, and cannot be combined with `-c`. Dynamic
`dlopen` remains unsupported.
