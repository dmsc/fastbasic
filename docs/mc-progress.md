# MC code generation — progress log

Reference: `MC-CODEGEN-PLAN.md`, `MC-CODEGEN-CHECKLIST.md`

## 2026-11-23 — Stage 0: baseline, inventory, verification

Baseline commit: `4520295b2b3339acb35262668c0eab1c4c3998ef`

### 0.1 Baseline snapshot

- `make distclean` leaves `build/` empty (checked with `find build -type f`).
  `make clean` alone intentionally keeps `build/gen/*` and `build/compiler/*`;
  the baseline uses `make distclean` for a true clean tree.
- A full baseline is taken with `make -j8` **and then** `make -j8 test`:
  `make all` is what builds the sample programs, so a test-only tree does not
  contain them.
- `make -j8 test` from a clean tree: **165/165 tests passed**.
- Baseline hash set: `tools/check-baseline.sh` hashes 512 files
  (`build/bin/*.{xex,com,rom}`, `build/gen/{int,fp}/*.{asm,inc}`,
  `build/tests/*.{xex,com,rom,asm,atb}`).
- Two independent full clean builds produced **identical hashes**
  (`Baseline: 0 differences (512 files)`).
- `*.lib` archives are deliberately excluded: `ar65` stores object file
  modification times in the archive, so archives are not reproducible.
- Reference file used locally: `/tmp/opencode/mc-baseline-full.sha256`.

### 0.2 Baseline check script

- Added `tools/check-baseline.sh` (create with `-c`, compare without).
- On mismatch it prints a unified diff and separates missing/new files.
- Verified zero differences on the second clean build.

### 0.3 Token operand model and verification

- Added `src/compiler/mc-tokens.h` / `.cc`: the token→operand table used by
  the MC emitter and by the verifier.
- Added `-mc-check` to the cross compiler: it parses and optimizes normally,
  verifies the token stream, writes no output, and does not assemble/link.
- The verifier understands the `DATA` segment: bytes after a non-PROC label
  are data, not operands.
- Added `tools/check-mc-operands.sh` and `make check-mc-operands`.
- Result over the corpus (both `atari-int` and `atari-fp` where applicable):
  **226 program/target combinations passed**; expected compile-error tests are
  counted as passes. No operand-table mismatches.
- `docs/mc-token-inventory.md` contains the full table, including the `END`
  token (manually defined in `interpreter.asm`, not in `deftoken`).

### 0.4 Runtime exit-style inventory

- Documented in `docs/mc-token-inventory.md`.
- Confirmed the only `jsr next_instruction` is `EXE_USR_ADDR` in
  `src/interp/usr.asm`.
- All other exits use `jmp next_instruction`, `jmp next_ins_incsp`,
  `jmp next_ins_incsp_2`, fall-through, or a non-dispatch exit
  (`EXE_END`, `EXE_RET`).

### 0.5 Test harness notes (for Stage 3)

`testsuite/src/fbtest.c` does **not** use the one-step compiler driver for
cross tests.  For each variant it:

1. runs `build/bin/fastbasic -target-path:compiler -syntax-path:src/syntax
   -t:atari-{int,fp} -c -o <out>.asm <in>.bas`;
2. appends the optional companion `.asm` (`testsuite/tests/<name>.asm`);
3. runs `build/bin/ca65 -t atari -g [-D FASTBASIC_FP] -o <out>.o <out>.asm`;
4. runs `build/bin/ld65 -C build/compiler/fastbasic.cfg -o <out>.xex <out>.o
   build/compiler/fastbasic-{int,fp}.lib` (and the cart library/config for
   the ROM variant).

`Max-cycles` is read from the `.chk` header; default is 20,000,000.  The
cycle limit is passed to `sim65_set_cycle_limit()`.

Required MC-mode changes:

- pass `-mc` at the `.bas` → `.asm` step;
- assemble with `-D FB_MC`;
- link against `fastbasic-mc-{int,fp}.lib` and the MC config;
- write outputs to `build/tests-mc` (separate manifests and clean rules);
- skip editor tests, native-only paths, the cartridge/ROM variant, and any
  test whose companion `.asm` contains `TOK_` (only `interp-page-cross.asm`
  today);
- scale `Max-cycles` by a configurable factor (default 3);
- print cycle counts with `sim65_get_cycles()` for Stage 6.

## 2026-11-23 — Stage 1: interim MC runtime variant

- `src/interpreter.asm` under `FB_MC`:
  - no self-modifying ZP interpreter loop;
  - `move_loop` kept in the `INTERP` ZP area;
  - ZP state `sptr`, `cptr`, `mc_a`, `mc_x`, `mc_vec` added to `ZEROPAGE`;
  - interim dispatch trampolines `next_ins_incsp` (`inc sptr; ldy sptr; rts`)
    and `next_instruction` (`ldy sptr; rts`) in the `INTERP` ZP area;
  - `sptr` initialized before `clear_data`;
  - MC `start` ends with `jmp bytecode_start`;
  - manual `TOK_END`/`JUMPTAB` block removed in MC.
- `src/deftok.inc`: under `FB_MC`, only export `EXE_<name>`; no `JUMPTAB`,
  no `TOK_<name>`, no token limit.
- `src/interp/clearmem.asm`: MC `err_nomem` prints a normal length-prefixed
  string with `EXE_PRINT_STR` and then `jmp EXE_END`.
- `src/interp/usr.asm`: MC `usr_vec` ZP vector; `EXE_USR_CALL` is
  `jmp (usr_vec)`.
- `src/interp/mc_call.asm` added: generic shim for tokens with inline
  operands (`jsr MC_CALL`, `.word EXE_token`, operands).
- Bytecode build remains byte-identical (`Baseline: 0 differences`).

## 2026-11-23 — Stage 2: MC runtime libraries

- Added MC assembler flags (`-DFB_MC`, FP variant), MC source lists
  (`standalone.asm` + A800/FP runtime + `mc_call.asm`, no cartridge code),
  objects under `build/obj/mc-{int,fp}` and libraries
  `build/compiler/fastbasic-mc-{int,fp}.lib`.
- Added MC objects/folders to `OBJS`, `LSTS`, `BUILD_FOLDERS`, `all`, and the
  clean/distclean rules.
- `deps.mak`: MC objects depend on `src/deftok.inc`.
- `compiler/fastbasic.cfg`: `JUMPTAB` and `CODE` marked `optional = yes`
  (absent in MC builds; no bytecode change).
- `tools/check-baseline.sh` now also hashes generated `.inc` files.
- Verified:
  - both MC libraries build;
  - a hand-written MC program (`bytecode_start: lda #1; ldx #0; jmp EXE_END`)
    links and runs;
  - a hand-written program using `MC_CALL` + `EXE_BYTE_PUT` prints `A`;
  - `make clean` removes MC libs/objects, `make distclean` leaves `build/`
    empty;
  - full clean rebuild: 165/165 tests and 512/512 baseline hashes identical.

### Commits

- `97f136f` — compiler: add MC token operand verification.
- `3c04d3d` — docs: add MC baseline checker and token inventory.
- This stage — runtime/build: interim MC runtime and MC libraries.

### Next

- Stage 3: host MC emitter, shim fallback, minimal templates, USR templates,
  and `FBTEST_MC`/`test-mc`.
