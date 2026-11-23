# MC code generation — progress log

Reference: `MC-CODEGEN-PLAN.md`, `MC-CODEGEN-CHECKLIST.md`

## 2026-11-23 — Stage 0: baseline, inventory, verification

Baseline commit: `4520295b2b3339acb35262668c0eab1c4c3998ef`

### 0.1 Baseline snapshot

- `make distclean` leaves `build/` empty (checked with `find build -type f`).
  `make clean` alone intentionally keeps `build/gen/*` and `build/compiler/*`;
  the baseline uses `make distclean` for a true clean tree.
- `make -j8 test` from a clean tree: **165/165 tests passed**.
- Baseline hash set: `tools/check-baseline.sh` hashes 486 files
  (`build/bin/*.{xex,com,rom}`, `build/gen/{int,fp}/*.asm`,
  `build/tests/*.{xex,com,rom,asm,atb}`).
- Two independent `make distclean && make -j8 test` runs produced **identical
  hashes** (`Baseline: 0 differences (486 files)`).
- `*.lib` archives are deliberately excluded: `ar65` stores object file
  modification times in the archive, so archives are not reproducible.
- Reference file used locally: `/tmp/opencode/mc-baseline1.sha256`.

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

### Commits

- `97f136f` — compiler: add MC token operand verification.
- This commit — baseline checker, inventory and progress docs.

### Next

- Stage 1: interim MC runtime variant (zero-page trampolines, `FB_MC` guards,
  MC-start, native memory-error print, `usr_vec`, `mc_call.asm`).
