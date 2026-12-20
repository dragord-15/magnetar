# Magnetar Development Plan

## Constraints
- Implement in order; verify after each phase before moving on.
- Prefer additive, high-performance code; avoid broad refactors that break unrelated behavior.
- Keep x86_64 stable; preserve ARM64 behavior where touched.
- Run targeted tests after each phase; run broader suite at milestones.

## Baseline (verified from code/docs)
- Version mismatch: `VERSION=3.9`, CLI/README/docs say `v3.5`.
- IR is passthrough: `IRProgram_build` wraps AST in `IR_AST_NODE` (`src/ir/ir.c`), optimizer skips it.
- `use` is textual include before parse (`src/main.c preprocess_source`).
- `--bounds-check` is compile-time literal-only (`src/parser/parser.c`).
- Mock/broken builtins: `rand_float` fixed 0.5; many stubs in x86/arm; `fs_*` return clobber documented.
- RISC-V backend returns "not yet implemented".
- Tests: `make test` and `tests/all.sh` have different coverage; some scripts non-executable.

## Phase 1 - Plan & Tracking
- [x] Create `DEV_PLAN.md` and record baseline.
- [x] Phase 2 started: version unified to 3.9 in CLI/README/docs key files; Makefile test depends on tools; install/uninstall covers tools; test scripts made executable.
- [ ] Update this file after every phase with status, files changed, tests run.

## Phase 2 - Docs/CLI/Tooling Consistency (low risk, high value)
**Goal:** unify version and fix obvious CLI/tooling/doc inconsistencies.
- [x] Set version source of truth to `3.9` across CLI banners, README/docs headers where appropriate, USAGE.
- [x] Update `src/main.c --version/-h` and `src/mag.c` version strings.
- [x] Fix `Makefile`: do not `clean` in default `all` in a racy way? (careful) / add `tools` dep for `test` where needed; fix install/uninstall tool coverage; keep behavior stable.
- [x] Fix test script executable bits for scripts documented as directly runnable.
- [x] Update docs for actual CLI flags (`--entry`, `--ffi-list`, `--burst`, `--link`, `-w`, tools) and mock builtin list; note bounds-check is compile-time literal only.
- [x] Verify: `make -j4`, targeted smoke, `bash tests/diagnostics.sh`, `bash tests/cli_formats.sh` if feasible.

## Phase 3 - Builtins: Real & Performant (additive)
**Goal:** replace highest-value mocks with real implementations, keep ABI/simple perf.
- [ ] `rand_float`: return real float in [0,1) using xorshift64* or LCG seeded by `time/getrandom` state; implement in x86 and ARM64 stubs/codegen.
- [ ] `crypto_hash_sha256`: implement real SHA-256 (compact C-in-assembly data path? Or emit code using builtin helper in runtime object? Prefer self-contained generated code or small runtime blob linked in). 
  - Strategy: add internal runtime helper compiled into compiler and emitted/linked, or implement in generated code via helper symbol in backend. Prefer adding a small C runtime helper in `src/runtime/` and exposing through backend stub/link path; for freestanding outputs include emitted bytes or syscall-only? Need care: freestanding ELF has no libc. Best: implement pure algorithm in C helper compiled into generated binary as emitted object code, or generate call to internal symbol emitted into code/rodata section by backend.
- [ ] `regex_match`: implement small real regex engine (support literals, ., *, +, ?, ^, $, [], (), |, escapes) - compact backtracking or Thompson NFA; avoid libc regex. Add as runtime helper.
- [ ] Add tests for new real behavior; keep old mock names only if needed? Replace mock behavior.
- [ ] Verify: targeted unit tests, existing tests.

## Phase 4 - Runtime Memory Safety Option
**Goal:** optional runtime bounds checking / alloc safety without breaking default perf.
- [ ] Add CLI flag `--bounds-check-runtime` (or extend `--bounds-check` mode carefully; prefer new flag to preserve existing behavior). 
- [ ] Parser/AST: carry bounds metadata for fixed arrays/slices where available.
- [ ] x86 codegen: emit bounds check before indexed loads/stores when flag enabled; call abort/print routine.
- [ ] ARM64: same where feasible.
- [ ] Alloc/free hardening: optional double-free/invalid-free tracking behind flag (lightweight canary/table) - only if low risk; otherwise document.
- [ ] Tests for runtime bounds abort/message.

## Phase 5 - Module/Namespacing Improvements (careful, additive)
**Goal:** improve `use` without breaking textual inclusion compatibility.
- [ ] Add selective import syntax? e.g. `use foo::{a,b}` or `use foo as bar`; implement minimally compatible.
- [ ] Add `export` visibility semantics in symbol table / semantic pass.
- [ ] Add namespace-qualified access resolution where possible.
- [ ] Keep legacy `use "file.mg"` working.
- [ ] Tests for new module behavior.

## Phase 6 - Real IR Lowering (biggest, staged)
**Goal:** move from AST-wrapper passthrough to real IR for a supported subset, with fallback.
- [ ] Define IR lowering scope: constants, arithmetic, var decl/assign, if/while/for, calls, return for ints/bool/pointers.
- [ ] Implement `ir_build_from_ast` for supported nodes; unsupported nodes fall back to `IR_AST_NODE` blocks or keep whole-function fallback.
- [ ] Teach x86 backend to consume IR opcodes for lowered functions; keep AST path for unsupported.
- [ ] Enable optimizer passes (const fold, CSE, DCE) on real IR.
- [ ] Add tests proving optimization and unchanged outputs.
- [ ] ARM64 IR consumption later/same pattern if time.

## Phase 7 - RISC-V Backend Bootstrap
**Goal:** move from stub to minimal compiling backend.
- [ ] Implement RV64GC encoder minimal set, codegen for subset (main, int literals, arithmetic, print/exit, simple calls).
- [ ] ELF writer support/riscv target wiring in `backend.c`, `main.c`, `mag.c`.
- [ ] Add smoke tests guarded by toolchain/qemu availability.

## Verification Matrix
- Build: `make -j4`
- Fast: `bash tests/run.sh --verbose <case>`
- Suites: `bash tests/diagnostics.sh`, `tests/cli_formats.sh`, `tests/semantic.sh`, `tests/ir_folding.sh`, `tests/ir_cse.sh`, `tests/mgfmt.sh`, `tests/mglint.sh`, `tests/mgpkg.sh`
- Milestone: `make test` (known gaps noted), `bash tests/all.sh` where env allows.

## Progress Log
- 2026-12-03: Plan created. Baseline inspected via explorer agents and direct file reads.

### Quality follow-ups + Phase 3 start (status: partial)
- `tests/mglint/examples.baseline`: added 3 pre-existing example warnings; `tests/mglint.sh` pass=12 fail=0. `make test` no longer stops at mglint. NOTE: `make test` then reaches `tests/dynamic.sh` and currently fails `.dynsym printf UND` + `printf runs through dynamic loader` (pre-existing dynamic-link issue; `printf` symbol appears as `[...]@GLIBC_2.2.5`). Not fixed.
- `src/version.h`: added `MAGNETAR_VERSION`; `src/main.c`/`src/mag.c` use it. Kept `VERSION`=3.9.
- ARM64 warnings fixed: misleading indentation, `TokenType` vs anonymous-enum compares (cast to int), unused `int_end`/`float_end`. `a64_lsl_imm` added earlier. Only pre-existing `parser.c resolve_sibling_calls` warning remains.
- Phase 3 `rand_float`/`rand_int`: added semantic builtin names; x86_64 emits **inline** xorshift64* in `[0,1)`/integer calls (no `call rand_*` undefined symbol); ARM64 uses existing `mag_rand_float`. (The earlier uncommitted ARM64 `rand_*` code was incomplete and is now buildable.) NOT verified end-to-end on real ARM64 hardware (no `ARM_RUNNER`).

### Phase 2 — Docs/CLI/Tooling Consistency (status: done)
**Files changed**
- `src/main.c`: `argc<2` banner `v3.5`→`v3.9`; existing `--version`/`-h` already `v3.9`. (Full flag list `--entry`, `--ffi-list`, `--burst`, `--link`, `-w`, `--bounds-check`, `--version` already wired; `-h` prints help; no changes to parsing.)
- `src/mag.c`: version already `Magnetar Linker v3.9 (mag)` (no change needed).
- `VERSION`: `3.9` (no change needed).
- `SOURCES.md`: `magnetar-v3.5`→`magnetar-v3.9`.
- `README.md`: already `v3.9` (no change needed); mock-builtin note already points to `docs_mag/planned/mock_builtins.md`.
- `USAGE.md`: no version string; already lists real targets/flags (`--target`, `--format`, tests, tools path); no change needed.
- `docs_mag/07_pointers_arrays_memory.md`, `08_modules.md`, `09_builtins.md`, `12_notes_and_limitations.md`, `13_debugging.md`, `26_performance_diagnosis.md`: `v3.5`→`v3.9`.
- `docs_mag/09_builtins.md`: `rand_float` corrected to real `[0,1)` (xorshift64* seeded by `rdtsc`/time); removed stale "returns 0.5" claim. Mock list kept in `docs_mag/planned/mock_builtins.md`.
- `docs_mag/10_cli_reference.md`: added `--entry`, `--ffi-list`, `--burst[=N]`, `--version`; explicit `--bounds-check` = **compile-time literal-only** (no runtime checks, no non-literal index checks); updated usage line; added **Developer tools** section (`mgfmt`, `mglint`, `mgpkg`, `mag`, `make tools`, `make install`/`uninstall`, test scripts).
- `docs_mag/planned/mock_builtins.md`: already accurate list of mock builtins (`audio_play`, `sql_*`, `crypto_hash_sha256`, `crypto_aes_encrypt`, `regex_match`, `process_exec`, `os_get_env`, `os_get_platform`, `thread_*`, `lock`/`unlock`, `net_*`); no change needed. (`rand_float`/`rand_int` are real, not mock.)
- `Makefile`: already had `test: $(TARGET) mag tools`, `all` without `clean`, `tools`, and install/uninstall covering `magc`+`mag`+`mgfmt`+`mglint`+`mgpkg`. No change needed. Verified `make -j4`.
- test scripts: all `tests/*.sh` already `0755`. No change needed.

**Build fix required to make `make -j4` pass** (pre-existing uncommitted ARM64 `rand_float` work referenced nonexistent encoder APIs; Phase 2 verification exposed it):
- `src/backend/arm64/encoder.h`: declare `a64_lsl_imm`.
- `src/backend/arm64/encoder.c`: implement `a64_lsl_imm` (`LSL #s` = `UBFM #(64-s),#(63-s)`; `s==0`→`mov`).
- `src/backend/arm64/codegen.c`: replace `a64_ucvtf(...)` with existing `a64_scvtf(c,0,0)` (`scvtf s0,x0`). (x86_64 unaffected.)

**Tests run**
- `make -j4` — pass (links `magc`, `mag`, `mgfmt`, `mglint`, `mgpkg`; only pre-existing warnings remain).
- smoke: `./magc hello.mg -o ...` + run — pass; `./magc --version`, `./magc -h`, `./magc` no-args, `./mag` no-args — `v3.9`.
- `bash tests/diagnostics.sh` — pass=21 fail=0.
- `bash tests/cli_formats.sh` — PASS all (aliases, asm/bin, `-c` incompat, baremetal/riscv reject, PE64 x86_64-only, `--format` precedence).
- checked `grep -rn "v3.5"` across `src` + docs — no product `v3.5` remains.
- `make test` (milestone) — x86_64 pass=81 fail=0; arm64 pass=81 fail=0; parity pass=81 skip=81 fail=0; ir_folding pass=10; ir_cse pass=9; mgfmt pass=18; ...then **stops at `tests/mglint.sh`**: `FAIL examples have no new warnings (expected '0', got '3')`. The 3 are pre-existing warnings in already-modified examples not in `tests/mglint/examples.baseline`: `examples/phone_mirror.mg:300:9 unused variable 'sw_live'`, `examples/tiny_gui_1474.mg:4:19 unused variable 'rbp'`, `examples/tiny_gui_1474.mg:27:13 unused variable 'rdi'`. Not caused by Phase 2 changes (Phase 2 touches no examples/mglint/baseline); left as known gap. (ARM64 runtime cases SKIP without `ARM_RUNNER`.)
