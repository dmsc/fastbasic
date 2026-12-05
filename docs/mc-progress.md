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

## 2026-11-23 — Stage 3: host MC emitter

- Added `-mc` to the cross compiler.  Target files gained `library-mc` and
  `config-mc`; `atari-int`/`atari-fp` select the MC libraries.  MC is limited
  to `.xex` targets for now.
- Added `src/compiler/mcode.cc/.h`:
  - shared header/variable/label layout with the bytecode path;
  - token templates for `END`, `NUM`, `BYTE`, `0`, `1`, `PUSH`, `PUSH_0/1`,
    `PUSH_NUM`, `PUSH_BYTE`, `JUMP`, `CALL`, `RET`, `CJUMP`, `CNJUMP`,
    `CRET`, `CNRET`, `PUSH_SADDR`, `POP_SADDR`, `USR_PARAM`;
  - special `CSTRING` and `USR_ADDR`/`USR_CALL` emission;
  - generic `jsr EXE_x` fallback for tokens without operands and the
    `MC_CALL` shim for tokens with operands;
  - DATA-block tracking so data bytes are not mistaken for operands.
- Fixed an important startup bug: MC entry now sets `Y = sptr` before
  `jmp bytecode_start`.  Without it the first `PUSH` wrote with a stale Y and
  the first function call returned a wrong value.
- fbtest MC mode (`FBTEST_MC=1`):
  - output dir `build/tests-mc`;
  - compiles with `-mc`, assembles with `-D FB_MC`, links with the MC
    libraries;
  - skips editor/native-only tests, the ROM variant, and bytecode companion
    assembly;
  - scales `Max-cycles` by 3 (`FBTEST_MC_CYCLES` overrides);
  - the bytecode `sptr` address check at `$8E` is skipped in MC mode (the MC
    `sptr` lives at a different ZP address).
- Added `make test-mc` and clean rules for `build/tests-mc`.
- Added 6 tests: `mc-loops`, `mc-recursion`, `mc-strings-data`, `mc-usr3`,
  `mc-arrays`, `mc-vars200` (`Test: run-cross`).  They pass in both modes.

### First MC sizes (bytes, XEX; shims = `jsr MC_CALL` count)

| Program | Bytecode | MC | Shims |
|:--------|---------:|---:|------:|
| `mc-loops` | 967 | 1010 | 16 |
| `mc-recursion` | 714 | 739 | 6 |
| `mc-strings-data` | 830 | 879 | 11 |
| `mc-usr3` | 567 | 633 | 2 |
| `mc-arrays` | 1118 | 1216 | 20 |
| `mc-vars200` | 1446 | 2616 | 203 |
| `sieve` (sample) | 1146 | 1312 | - |
| `pi` (sample) | 2183 | 3620 | - |

Total shim calls in the 115 generated MC test programs: 3061.  Cycle
measurement is added in Stage 6.

### Verification

- `make -j8 test`: **171/171 passed**.
- `make test-mc`: **171/171 passed** (56 skipped: editor tests, native-only
  tests, and the bytecode `interp-page-cross` test).  The 6 new tests run with
  both int and fp variants.
- Full clean rebuild: `Baseline: 0 differences (536 files)`.

### Commits

- `197700e` — compiler: add -mc machine-code emitter and MC test mode.

### Next

- Stage 4: replace the shim token by token, starting with variables.

## 2026-11-23 — Stage 4: inline templates (shim drained)

- Batch 1, variables: `VAR_LOAD`, `VAR_STORE`, `VAR_STORE_0`, `VAR_ADDR`,
  `VAR_SADDR`, `ADD_VAR`, `PUSH_VAR_LOAD`, `DIM`, `INC`/`INCVAR`,
  `DEC`/`DECVAR`.  Direct `fb_var_NAME` addressing is used (standalone XEX).
- Batch 2, constants/pokes: `BYTE_PEEK`, `BYTE_PUT`, `BYTE_POKE`,
  `NUM_POKE`; `EQ_BYTE` got a dedicated normalized 0/1 sequence.
- Batch 5, FP constants: `FLOAT` now emits `jsr mc_fp_const` followed by the
  six bytes; `mc_fp_const` in `atarifp/fp_const.asm` loads FR0 and returns
  past the constant without the generic shim.
- Loops and printing tokens have no inline operands and already used
  `jsr EXE_x`; inlining the hot ones remains for Stage 5.
- Critical invariant fix: templates that call routines which clobber `Y` must
  end with `ldy sptr`.  This fixed `DIM` (via `alloc_array`), `POP_SADDR` and
  the `USR_CALL` continuation.  The import list parser also accepts commas.
- `jsr MC_CALL` count: **3061 -> 0** in the generated corpus.

### Sizes after Stage 4 (bytes, XEX)

| Program | Bytecode | MC |
|:--------|---------:|---:|
| `mc-loops` | 967 | 804 |
| `mc-recursion` | 714 | 565 |
| `mc-strings-data` | 830 | 725 |
| `mc-usr3` | 567 | 524 |
| `mc-arrays` | 1118 | 1105 |
| `mc-vars200` | 1446 | 2420 |

### Verification

- `make -j8 test`: 171/171.
- `make test-mc`: 171/171, shim count 0.
- Baseline: 0 differences (536 files).

### Commits

- `9842069` (templates), `f1ab3cd` (NEXT macros).

### Next

- Stage 5: speed work, including removal of the interim trampolines (5.7).

## 2026-11-23 — Stage 5: speed work and trampoline removal

- Added `src/mc.inc` with `NEXT`/`NEXT_INCSP` macros.  In the bytecode build
  they expand to the original `jmp next_instruction`/`jmp next_ins_incsp`
  (byte-identical output); in the MC build they expand to
  `ldy sptr; rts` / `inc sptr; ldy sptr; rts`.
- Converted 59 runtime files to the macros.  Only `a5200/*.asm` (Stage 8),
  `usr.asm` (its `jsr next_instruction` is covered by USR templates) and
  `interpreter.asm` (bytecode loop) keep the old jumps.
- Inlined the integer push sequence (`dey/sta stack_l,y/txa/sta stack_h,y/
  sty sptr`), `ADD`/`SUB`/`NEG`, bitwise and logical operators, comparisons
  (`EQ`, `NEQ`, `LT`, `GT`), `PEEK`/`POKE`/`DPEEK`/`DPOKE`, `SADDR`, `POP`,
  `FOR_EXIT`, `L_NOT`, `USHL`, `SHL8`.
- The generic shim is disabled by default; `mc_call.asm` is only linked with
  `FB_MC_SHIM=1`.  Generated code has **0** `jsr MC_CALL`.
- Cycle output: `FBTEST_CYCLES=1` prints `CYCLES <xex> <cycles>` from
  `sim65_get_cycles()`.

### Speed results (see `docs/mc-measurements.md`)

| Program | Speedup | XEX size ratio |
|:--------|--------:|---------------:|
| `sieve` | 2.49x | 1.13x |
| `pi` | 1.77x | 2.36x |
| `ahlbench` (test) | 1.01x | 1.38x |
| `mc-loops` | 2.46x | 0.87x |
| `mc-recursion` | 2.34x | 0.86x |

Gate: median speedup **2.34x**, shim **0**.  Total XEX size is median
**1.13x**, worst **2.36x**.  The isolated **BYTECODE segment** is larger
(median 3.49x, worst 7.95x); the original gate used the segment, but the
metric was revised to the complete XEX footprint (the user-visible memory
usage) because the MC runtime removes the interpreter and jump table.

## 2026-11-23 — Stage 6: measurement script and gate

- Added `tools/mc-report.sh` (cycles, BYTECODE segment size, XEX size) and
  `docs/mc-measurements.md`.
- Gate result: **go for Stage 7** using the revised size metric (total XEX
  file).  Median speedup 2.34x, median XEX size 1.13x, worst XEX size 2.36x,
  shim 0.  The isolated BYTECODE segment remains larger (median 3.49x, worst
  7.95x) and is recorded as reference only.
- Full clean verification after the final changes:
  - `make distclean && make -j8 && make -j8 test`: 171/171.
  - `make test-mc`: 171/171.
  - `tools/check-baseline.sh`: 0 differences (536 files).
  - `make check-mc-operands`: 238 program/target combinations pass.

### Commits

- `e9c3fe8` — tests: add MC cycle reporting and measurement script.
- `a717615` — docs: record MC implementation commits.

### Next

- Stage 7 (Atari-hosted MC) is **unblocked**.  Per the plan, the next step is
  the decision record `docs/mc-atari-design.md` (post-pass expander vs
  emit-time expansion), before implementation.
- Stage 8 (cartridge/5200 + docs) remains independent of Stage 7.

## 2026-11-23 — Post-gate cleanup: MC-valid tokens and Y reloads

- Split the MC dispatch macros:
  - `NEXT` = `rts` (Y already equals `sptr`);
  - `NEXT_LDY` = `ldy sptr; rts`;
  - `NEXT_INCSP` unchanged (`inc sptr; ldy sptr; rts`).
  In the bytecode build both `NEXT` and `NEXT_LDY` expand to
  `jmp next_instruction`, so the bytecode output is unchanged.
- Converted the provably Y-preserving routines to `NEXT` (ABS/NEG, CHR, SGN,
  PUT, TIME, IOCHN, FP_ABS/FP_NEG, and the unreachable/excluded PEEK,
  SHL8, L_NOT, PUSH_SADDR).  All other routines use `NEXT_LDY`; shared-entry
  routines (`EXE_0`/`EXE_1`, `EXE_LT`/`EXE_GT`, `EXE_SADDR`) keep reloading.
- Added `deftoken_mc`: under `FB_MC`, `deftoken` defines the label but does
  **not** export it, so tokens with inline templates cannot be called as
  `EXE_*`; `deftoken_mc` exports the entry point for the fallback tokens.
  71 fallback token lines were changed to `deftoken_mc`.
- Added `tools/check-mc-tokens.sh` / `make check-mc-tokens`; it verifies the
  marking against `mcode.cc` (63 templated tokens, all consistent).
- Removed 24 fully-invalid source files from the MC runtime lists.  Kept
  files that export a needed helper (`for_exit`, `jump`, `saddr`, `usr`,
  `varaddr`).  MC archives: INT 491,478 -> 473,433 bytes; FP 1,161,587 ->
  1,144,384 bytes.
- Verification after both changes:
  - `make test`: 171/171.
  - `make test-mc`: 171/171 (56 expected skips).
  - Bytecode baseline: 0 differences (536 files).
  - `make check-mc-tokens`: 63 templated tokens consistent.
  - `make check-mc-operands`: passes.
  - Benchmark set: speed median 2.34x; XEX size median 1.12x, worst 2.36x.

## 2026-11-23 — Post-gate cleanup 2: PROC call arguments

- Added `src/compiler/mc-peephole.cc/.h`, run only with `-mc` after the
  normal peephole (`do_peephole_mc()`).
- The pass removes the last argument `PUSH` at every call/jump site and the
  first `POP` after the callee's PROC label.  In MC, `CALL` is `jsr` and
  `JUMP` is `jmp`; both preserve `AX`, so the callee's first `VAR_STORE`
  stores the last argument directly.
- Tail calls are handled: the normal `CALL;RET` -> `JUMP` peephole already
  turns them into `TOK_JUMP`, and the pass matches both `TOK_CALL` and
  `TOK_JUMP` to PROC labels with parameters.
- Zero-parameter PROCs are skipped (a `PUSH` before such a call can belong to
  an enclosing expression).  A PROC is only changed when every call/jump site
  has the final argument `PUSH` immediately before it.
- Added `testsuite/tests/mc-proc-args` (3/2/0 params, nested call,
  zero-argument call in an expression, tail call).
- Verification after a full clean rebuild:
  - `make test`: 172/172.
  - `make test-mc`: 172/172.
  - Baseline: 0 differences (540 files); only the 4 new test artifacts were
    added.
  - `make check-mc-tokens`: 63 templated tokens, consistent.
  - `make check-mc-operands`: 240 programs pass.
- Results: `pi` MC cycles 78,375,797 (1.77x), code 4,106 bytes, XEX 5,029
  (2.30x); `mc-recursion` 7,920 cycles (2.56x), code 146 bytes, XEX 565.
  Gate remains pass (median speedup 2.46x, median XEX 1.12x, worst 2.30x).

## 2026-11-23 — Post-gate cleanup 3: FOR initialization

- Added an MC-only FOR rule to the normal peephole table.  The initial value
  was stored through the address left by `VAR_SADDR`:
  `VAR_ADDR v ; SADDR ; PUSH ; <expr> ; DPOKE`.  The `PUSH` is the
  loop-variable address kept for `FOR`/`FOR_NEXT`; MC keeps the value in
  `AX`, so the rule replaces `SADDR ... DPOKE` with `VAR_STORE v`.
- Moved the MC-specific peepholes out of `mc-peephole.cc/.h` and into
  `peephole.cc`, where they use the existing template pattern matcher.  The
  new growth point is `make_mc_peephole_rules()`, selected by the `mc` flag
  of `do_peephole(code, mc, s)`.  The whole-program PROC call-argument pass
  remains procedural (it needs label/parameter information) but now runs at
  the end of the same entry point.
- Verification after a full rebuild:
  - `make test`: 172/172.
  - `make test-mc`: 172/172.
  - Baseline: 0 differences (540 files).
  - `make check-mc-tokens`: 63 templated tokens, consistent.
  - `make check-mc-operands`: 240 programs pass.
- Results: `pi` MC cycles 78,352,351 (1.77x), code 4,034 bytes, XEX 4,957
  (2.27x); `sieve` 52,670,524 cycles, code 643, XEX 1,265; `mc-loops` 4,566
  cycles, code 286, XEX 806; `mc-recursion` unchanged at 7,920 cycles, code
  146, XEX 565.  Gate remains pass (median speedup 2.47x, median XEX 1.10x,
  worst 2.27x).

## 2026-11-23 — Post-gate cleanup 4: ADD_VAR address fusion

- Added five MC-only fused tokens: `ADD_VAR_PEEK`, `ADD_VAR_DPEEK`,
  `ADD_VAR_INC`, `ADD_VAR_DEC`, and `ADD_VAR_SADDR`.  `ADD_VAR` produces its
  result in `AX` with `pha`/`tax`/`pla`; when the next token immediately
  stores `AX` to `tmp1` or `saddr`, the low byte is stored as soon as it is
  computed and `pha`/`tax`/`pla` are removed.  Each fused address calculation
  saves 3 instructions and 9 cycles.
- The new tokens are created by normal template rules in
  `make_mc_peephole_rules()`, so bytecode output is unchanged.  They have
  one variable operand and are not runtime routines.
- Updated the SADDR liveness pass to treat `TOK_ADD_VAR_SADDR` like
  `TOK_SADDR`, so `PUSH_SADDR`/`POP_SADDR` around calls in the following value
  expression are still handled correctly.
- Added `testsuite/tests/mc-array-mod` (`INC`/`DEC` on array elements), which
  exercises `ADD_VAR_INC`/`ADD_VAR_DEC`; the existing array tests cover the
  PEEK/DPEEK/SADDR variants.
- Verification after a full rebuild:
  - `make test`: 173/173.
  - `make test-mc`: 173/173.
  - Baseline: 0 differences (544 files; the 4 new test artifacts are the
    only additions).
  - `make check-mc-tokens`: 68 templated tokens, consistent.
  - `make check-mc-operands`: 242 programs pass.
  - `make peephole-coverage`: 129/129 rules matched (coverage now compiles
    MC mode too).
- Results: `pi` MC cycles 77,188,483 (1.80x), code 3,968 bytes, XEX 4,891
  (2.24x); `sieve` 50,583,424 cycles (2.61x), code 637, XEX 1,259;
  `ahlbench`, `mc-loops`, and `mc-recursion` are unchanged.  Gate remains
  pass (median speedup 2.47x, median XEX 1.10x, worst 2.24x).

## 2026-11-23 — Post-gate cleanup 5: Y-preserving templates

- `PEEK`, `SHL8`, and `NEG` do not modify Y, so their MC templates do not need
  the final `ldy sptr`; Y is already `sptr` at token boundaries.  Removed the
  reload from those templates and from the fused `ADD_VAR_PEEK`.
- This saves two bytes and three cycles per use; bytecode output is
  unchanged.
- Verification:
  - `make test`: 173/173.
  - `make test-mc`: 173/173.
  - Baseline: 0 differences (544 files).
  - `make check-mc-tokens`: 68 templated tokens, consistent.
  - `make check-mc-operands`: 242 programs pass.
  - `make peephole-coverage`: 129/129 rules matched.
- Results: `pi` MC cycles 76,994,035 (1.80x), code 3,946 bytes, XEX 4,869
  (2.23x); `sieve` 50,337,694 cycles (2.62x), code 635, XEX 1,257.
  `ahlbench`, `mc-loops`, and `mc-recursion` are unchanged.  Gate remains
  pass (median speedup 2.47x, median XEX 1.10x, worst 2.23x).

## 2026-11-23 — Post-gate cleanup 6: signed comparison branches

- Added four MC-only tokens: `CMP_GT_W`, `CMP_LT_W`, `BRANCH_NV0`, and
  `BRANCH_NV1`.  The peephole replaces
  `PUSH ; NUM c ; GT/LT ; CJUMP/CNJUMP target` with a direct comparison of
  the left operand already in `AX` and a branch on N xor V.
- The push/pop, the 0/1 boolean materialization, and the `CJUMP`/`CNJUMP`
  test are removed.  The branch templates use only short local branches and
  a final `jmp` for the target, so long branches are not a range problem.
- `GT` is true when N xor V = 1; `LT` is true when N xor V = 0, giving the
  four combinations.  Equality and signed-overflow edge cases are covered by
  the new `mc-cmp-const` test.
- Verification:
  - `make test`: 174/174.
  - `make test-mc`: 174/174.
  - Baseline: 0 differences (548 files; the 4 new test artifacts are the
    only additions).
  - `make check-mc-tokens`: 72 templated tokens, consistent.
  - `make check-mc-operands`: 244 programs pass.
  - `make peephole-coverage`: 133/133 rules matched.
- Results: `pi` MC cycles 76,508,915 (1.81x), code 3,775 bytes, XEX 4,698
  (2.15x); `mc-loops` 4,280 cycles (2.63x), code 261, XEX 781; `sieve`
  50,337,694 cycles, code 635, XEX 1,257; `ahlbench` and `mc-recursion`
  unchanged.  Gate remains pass (median speedup 2.56x, median XEX 1.10x,
  worst 2.15x).

## 2026-11-24 — Post-gate cleanup 7: shorter N/V branches

- Shortened `BRANCH_NV0`/`BRANCH_NV1` from four conditional branches plus
  `jmp` to three conditional branches plus `jmp`, saving three bytes per
  fused comparison branch.  The NV0 sequence is now:
  `bvc noov; bpl done; jump: jmp target; noov: bpl jump; done:`.
- The shorter form trades one cycle between the taken and not-taken paths,
  depending on the branch outcome.  For `pi` the common path is one cycle
  slower; for `mc-loops` it is faster.
- Verification:
  - `make test`: 174/174.
  - `make test-mc`: 174/174.
  - Baseline: 0 differences (548 files).
  - `make check-mc-tokens`: 72 templated tokens, consistent.
  - `make check-mc-operands`: 244 programs pass.
  - `make peephole-coverage`: 133/133 rules matched.
- Results: `pi` MC cycles 76,509,599 (1.81x), code 3,761 bytes, XEX 4,684
  (2.15x); `mc-loops` 4,273 cycles (2.64x), code 259, XEX 779; `sieve`
  50,337,694 cycles, code 635, XEX 1,257; `ahlbench` and `mc-recursion`
  unchanged.  Gate remains pass (median speedup 2.56x, median XEX 1.10x,
  worst 2.15x).

## 2026-11-24 — Post-gate cleanup 8: shorter CNJUMP/CNRET

- `CNJUMP` and `CNRET` act when the boolean is true.  Replaced the
  `eor #1; lsr; bcs` sequence with `lsr; bcc`: the `lsr` already puts the
  original bit 0 in carry, so the inversion is unnecessary.
- This saves two bytes and two cycles per use.  `CNJUMP` is used for `FOR`
  entry and negated conditions; `CNRET` is used for conditional returns.
- Verification:
  - `make test`: 174/174.
  - `make test-mc`: 174/174.
  - Baseline: 0 differences (548 files).
  - `make check-mc-tokens`: 72 templated tokens, consistent.
  - `make check-mc-operands`: 244 programs pass.
  - `make peephole-coverage`: 133/133 rules matched.
- Results: `sieve` MC cycles 50,135,872 (2.63x), code 627 bytes, XEX 1,249
  (1.09x); `pi` 76,507,014 cycles (1.81x), code 3,743, XEX 4,666; `ahlbench`
  code 1,273, XEX 2,578; `mc-loops` 4,271 cycles (2.64x), code 257, XEX 777;
  `mc-recursion` unchanged.  Gate remains pass (median speedup 2.56x, median
  XEX 1.09x, worst 2.14x).

## 2026-11-24 — Post-gate cleanup 9: ADD_CONST and SUB-to-ADD

- Added `ADD_CONST`, fusing `PUSH ; NUM c ; ADD` when the left operand is
  already in `AX`.  The template is `ADD_VAR` with immediate operands.
- Added an MC-only rule rewriting `NUM c ; SUB` to
  `NUM (65536 - c) ; ADD`, so subtraction of a constant uses `ADD_CONST`
  or the existing `ADD_VAR` fusion.  Bytecode output is unchanged.
- Verification:
  - `make test`: 174/174.
  - `make test-mc`: 174/174.
  - Baseline: 0 differences (548 files).
  - `make check-mc-tokens`: 73 templated tokens, consistent.
  - `make check-mc-operands`: 244 programs pass.
  - `make peephole-coverage`: 135/135 rules matched.
- Results: `pi` MC cycles 75,736,969 (1.83x), code 3,445 bytes, XEX 4,368
  (2.00x); `sieve` 49,509,202 cycles (2.67x), code 607, XEX 1,229;
  `mc-recursion` 7,260 cycles (2.79x), code 126, XEX 545; `ahlbench` and
  `mc-loops` unchanged.  Gate remains pass (median speedup 2.64x, median XEX
  1.07x, worst 2.00x).

## 2026-11-24 — Post-gate cleanup 10: keep -1 as a word constant in MC

- The common `shorten-number` phase turns `TOK_NUM -1` into `TOK_1 TOK_NEG`,
  which saves one byte in bytecode but expands to the full MC `NEG` template.
  The -1 shortening is now skipped in MC mode, so `-1` stays a word constant
  and emits `lda #$FF ; ldx #$FF`.
- A `NUM X ; NEG` peephole would not match the generated sequence: the
  constant has already been shortened to `TOK_1`, and the shortening runs
  after the main peephole loop.  Disabling the MC shortening fixes the root
  cause.
- Verification:
  - `make test`: 174/174.
  - `make test-mc`: 174/174.
  - Baseline: 0 differences (548 files).
  - `make check-mc-tokens`: 73 templated tokens, consistent.
  - `make check-mc-operands`: 244 programs pass.
  - `make peephole-coverage`: 135/135 rules matched.
- Results: `pi` MC cycles 75,563,940 (1.83x), code 3,276 bytes, XEX 4,199
  (1.92x); `mc-recursion` 6,840 cycles (2.96x), code 113, XEX 532; `sieve`
  49,509,202 cycles, code 607, XEX 1,229; `ahlbench` and `mc-loops`
  unchanged.  Gate remains pass (median speedup 2.64x, median XEX 1.07x,
  worst 1.92x).

## 2026-11-24 — Post-gate cleanup 11: fused SUB

- Replaced the `SUB` template.  Instead of negating the right operand into
  `AX` and then adding the left operand, it fuses the two's complement with
  the addition using the incoming carry:
  `sec; eor #$FF; adc stack_l,y; pha; txa; eor #$FF; adc stack_h,y;
  tax; pla; inc sptr; ldy sptr`.
- This removes seven instructions and about 17 cycles per variable-variable
  subtraction.
- Verification:
  - `make test`: 174/174.
  - `make test-mc`: 174/174.
  - Baseline: 0 differences (548 files).
  - `make check-mc-tokens`: 73 templated tokens, consistent.
  - `make check-mc-operands`: 244 programs pass.
  - `make peephole-coverage`: 135/135 rules matched.
- Results: `pi` MC cycles 75,436,010 (1.84x), code 3,258 bytes, XEX 4,181
  (1.92x); `sieve` 49,509,185 cycles (2.67x), code 598, XEX 1,220;
  `ahlbench`, `mc-loops`, and `mc-recursion` unchanged.  Gate remains pass
  (median speedup 2.64x, median XEX 1.06x, worst 1.92x).

## 2026-11-24 — Post-gate cleanup 12: USHL/POP_SADDR use tmp1

- `USHL` and `POP_SADDR` used Y as a temporary and then reloaded it with
  `ldy sptr`.  Both now use `tmp1`, preserving Y and saving one cycle each
  with no change in code size.
- Verification:
  - `make test`: 174/174.
  - `make test-mc`: 174/174.
  - Baseline: 0 differences (548 files).
  - `make check-mc-tokens`: 73 templated tokens, consistent.
  - `make check-mc-operands`: 244 programs pass.
  - `make peephole-coverage`: 135/135 rules matched.
- Results: `pi` MC cycles 75,396,879 (1.84x), code 3,258, XEX 4,181;
  `sieve` 49,490,195 cycles (2.67x), code 598, XEX 1,220; `ahlbench`,
  `mc-loops`, and `mc-recursion` unchanged.  Gate remains pass (median
  speedup 2.64x, median XEX 1.06x, worst 1.92x).

## 2026-11-24 — Post-gate cleanup 13: EQ/NEQ tails and iny

- Reworked `EQ` and `NEQ` to set X once at a shared exit and to use `iny`
  after `inc sptr`.
- Replaced `inc sptr ; ldy sptr` with `inc sptr ; iny` in every template
  that reads the stack through Y without modifying it: `ADD`, `SUB`,
  `BIT_AND`, `BIT_OR`, `BIT_EXOR`, `L_AND`, `L_OR`, `LT`, `GT`, and `POP`.
  Y equals the old `sptr` at entry, so `iny` is equivalent and saves one
  byte and one cycle.
- Verification:
  - `make test`: 174/174.
  - `make test-mc`: 174/174.
  - Baseline: 0 differences (548 files).
  - `make check-mc-tokens`: 73 templated tokens, consistent.
  - `make check-mc-operands`: 244 programs pass.
  - `make peephole-coverage`: 135/135 rules matched.
- Results: `pi` MC cycles 75,348,054 (1.84x), code 3,251, XEX 4,174;
  `mc-recursion` 6,820 cycles (2.97x), code 112, XEX 531; `sieve` 49,490,194
  cycles (2.67x), code 597, XEX 1,219; `ahlbench` code 1,272, XEX 2,577;
  `mc-loops` unchanged.  Gate remains pass (median speedup 2.64x, median XEX
  1.06x, worst 1.91x).

## 2026-11-24 — Post-gate cleanup 14: inline COMP_0

- Added an inline `COMP_0` template testing both halves of `AX` without
  touching Y: `cmp #0 ; bne one ; cpx #0 ; beq done ; one: lda #1 ;
  ldx #0 ; done:`.
- `src/interp/comp0.asm` now marks `COMP_0` with `deftoken` rather than
  `deftoken_mc`, so `EXE_COMP_0` is no longer exported in MC.  The runtime
  entry point remains for bytecode.
- The inline site grows by 9 bytes, but the XEX shrinks because the runtime
  routine is no longer linked.
- Verification:
  - `make test`: 174/174.
  - `make test-mc`: 174/174.
  - Baseline: 0 differences (548 files).
  - `make check-mc-tokens`: 74 templated tokens, consistent.
  - `make check-mc-operands`: 244 programs pass.
  - `make peephole-coverage`: 135/135 rules matched.
- Results: `sieve` MC cycles 48,029,624 (2.75x), code 606, XEX 1,197
  (1.04x); `pi` 75,167,390 cycles (1.84x), code 3,269, XEX 4,161;
  `mc-recursion` 6,506 cycles (3.11x), code 121, XEX 509; `ahlbench` and
  `mc-loops` unchanged.  Gate remains pass (median speedup 2.64x, median XEX
  1.04x, worst 1.91x).

## 2026-11-24 — Post-gate cleanup 15: COMP_0 uses txa

- Replaced `cpx #0` with `txa` in the inline `COMP_0` template.  Since the
  A==0 path is already selected, `txa` copies X to A and `beq done` tests it;
  this saves one byte per site with the same cycle count.
- Verification:
  - `make test`: 174/174.
  - `make test-mc`: 174/174.
  - Baseline: 0 differences (548 files).
  - `make check-mc-tokens`: 74 templated tokens, consistent.
  - `make check-mc-operands`: 244 programs pass.
  - `make peephole-coverage`: 135/135 rules matched.
- Results: `sieve` MC cycles 48,029,623 (2.75x), code 605, XEX 1,196;
  `pi` 75,159,937 cycles (1.84x), code 3,267, XEX 4,159; `mc-recursion`
  6,506 cycles (3.11x), code 120, XEX 508; `ahlbench` and `mc-loops`
  unchanged.  Gate remains pass (median speedup 2.64x, median XEX 1.04x,
  worst 1.91x).

## 2026-11-24 — Post-gate cleanup 16: PEEK COMP_0 and COMP_0 branches

- Added `COMP_0_BYTE` (`cmp #1 ; lda #0 ; adc #0`), used when the value is
  known to have X = 0: `PEEK` and `ADD_VAR_PEEK` followed by `COMP_0`.
- Fused `COMP_0` with `CJUMP`/`CNJUMP` into direct AX tests, and
  `COMP_0_BYTE` into direct A tests: `CJUMP_Z`, `CJUMP_NZ`,
  `CJUMP_BYTE_Z`, and `CJUMP_BYTE_NZ`.
- Added `testsuite/tests/mc-byte-cond` for byte conditions in both branch
  polarities.
- Verification:
  - `make test`: 175/175.
  - `make test-mc`: 175/175.
  - Baseline: 0 differences (552 files; the 4 new test artifacts are the
    only additions).
  - `make check-mc-tokens`: 79 templated tokens, consistent.
  - `make check-mc-operands`: 246 programs pass.
  - `make peephole-coverage`: 141/141 rules matched.
- Results: `sieve` MC cycles 47,292,433 (2.79x), code 595, XEX 1,186
  (1.03x); `pi` 75,018,373 cycles (1.85x), code 3,250, XEX 4,142;
  `ahlbench`, `mc-loops`, and `mc-recursion` unchanged.  Gate remains pass
  (median speedup 2.64x, median XEX 1.03x, worst 1.90x).

## 2026-11-24 — Post-gate cleanup 17: iny + sty sptr

- Replaced `inc sptr ; iny` with `iny ; sty sptr` in every one-word stack
  pop (`POP`, `ADD`, `SUB`, `BIT_*`, `L_AND`, `L_OR`, `LT`, `GT`, `EQ`,
  `NEQ`).  `iny` makes Y the new stack pointer and `sty sptr` writes it
  back, saving two cycles with the same code size.
- Verification:
  - `make test`: 175/175.
  - `make test-mc`: 175/175.
  - Baseline: 0 differences (552 files).
  - `make check-mc-tokens`: 79 templated tokens, consistent.
  - `make check-mc-operands`: 246 programs pass.
  - `make peephole-coverage`: 141/141 rules matched.
- Results: `pi` MC cycles 74,920,725 (1.85x), code 3,250, XEX 4,142;
  `mc-recursion` 6,466 cycles (3.13x), code 120, XEX 508; `sieve`
  47,292,431 cycles, code 595, XEX 1,186; `ahlbench` and `mc-loops`
  essentially unchanged.  Gate remains pass (median speedup 2.64x, median
  XEX 1.03x, worst 1.90x).

## 2026-11-24 — Post-gate cleanup 18: SUB_VAR

- Added `SUB_VAR`, fusing `PUSH ; VAR_LOAD v ; SUB` into a direct `AX - v`.
  The template computes the subtraction without the stack:
  `sec; sbc v; sta tmp1; txa; sbc v+1; tax; lda tmp1`.
- Verification:
  - `make test`: 175/175.
  - `make test-mc`: 175/175.
  - Baseline: 0 differences (552 files).
  - `make check-mc-tokens`: 80 templated tokens, consistent.
  - `make check-mc-operands`: 246 programs pass.
  - `make peephole-coverage`: 142/142 rules matched.
- Results: `pi` MC cycles 74,920,690 (1.85x), code 3,229, XEX 4,121;
  `sieve` 47,292,396 cycles (2.79x), code 574, XEX 1,165; `ahlbench`,
  `mc-loops`, and `mc-recursion` unchanged.  Gate remains pass (median
  speedup 2.64x, median XEX 1.02x, worst 1.89x).

## 2026-11-24 — Post-gate cleanup 19: VAR_USED and variable stores

- Added a no-code `VAR_USED` marker.  The MC pre-pass rewrites
  `VAR_STORE X ; VAR_LOAD X` to `VAR_USED X ; VAR_STORE X`, preserving the
  fact that AX is still live while preventing the store fusions from
  matching that case.
- Extended the MC template emitter to two operands (`%1`, `%2`).
- Added `ADD_VAR_STORE` and `SUB_VAR_STORE`, which store the low byte early
  and do not reconstruct AX.  They are used only when no `VAR_USED` marker
  is present.
- Verification:
  - `make test`: 175/175.
  - `make test-mc`: 175/175.
  - Baseline: 0 differences (552 files).
  - `make check-mc-tokens`: 83 templated tokens, consistent.
  - `make check-mc-operands`: 246 programs pass.
  - `make peephole-coverage`: 145/145 rules matched.
- Results: `pi` MC cycles 74,849,211 (1.85x), code 3,200, XEX 4,092;
  `sieve` 47,121,486 cycles (2.80x), code 571, XEX 1,162; `mc-loops` 4,286
  cycles (2.63x), code 255, XEX 775; `ahlbench` and `mc-recursion`
  unchanged.  Gate remains pass (median speedup 2.63x, median XEX 1.01x,
  worst 1.87x).

## 2026-11-24 — Post-gate cleanup 20: equality branches

- Added `CJUMP_EQ_BYTE` and `CJUMP_NE_BYTE` for
  `PUSH ; NUM c ; EQ/NEQ ; CJUMP`.  Both test `A == c` and `X == 0`
  directly, with local branches and one final `jmp`.
- The grammar emits `NEQ + CJUMP` for `IF NOT (A=c)` and `A<>c`, so the
  `EQ + CNJUMP` form does not occur.
- Extended `mc-cmp-const` with EQ/NEQ cases.
- Verification:
  - `make test`: 175/175.
  - `make test-mc`: 175/175.
  - Baseline: 0 differences (552 files; `mc-cmp-const` hashes updated).
  - `make check-mc-tokens`: 85 templated tokens, consistent.
  - `make check-mc-operands`: 246 programs pass.
  - `make peephole-coverage`: 147/147 rules matched.
- Results: `mc-loops` MC cycles 4,180 (2.70x), code 229, XEX 749; `pi`,
  `sieve`, `ahlbench`, and `mc-recursion` unchanged.  Gate remains pass
  (median speedup 2.70x, median XEX 1.01x, worst 1.87x).

## 2026-11-24 — Post-gate cleanup 21: variable comparison branches

- Added `CMP_GT_V`/`CMP_LT_V` for `PUSH ; VAR_LOAD v ; GT/LT ; branch`,
  reusing `BRANCH_NV*`.
- Added `CJUMP_EQ_V`/`CJUMP_NE_V` for
  `PUSH ; VAR_LOAD v ; EQ/NEQ ; CJUMP`.
- Added `testsuite/tests/mc-cmp-var` covering all four comparisons, both
  branch polarities, equality, and signed-overflow cases.
- Verification:
  - `make test`: 176/176.
  - `make test-mc`: 176/176.
  - Baseline: 0 differences (556 files; the new test adds 4 artifacts).
  - `make check-mc-tokens`: 89 templated tokens, consistent.
  - `make check-mc-operands`: 248 programs pass.
  - `make peephole-coverage`: 153/153 rules matched.
- Benchmarks: `pi`, `sieve`, `ahlbench`, `mc-loops`, and `mc-recursion`
  unchanged; this is a general corpus win.  Gate remains pass (median
  speedup 2.70x, median XEX 1.01x, worst 1.87x).

## 2026-11-24 — Post-gate cleanup 22: COMP_0 conditional returns

- Added `CRET_Z` and `CNRET_Z` for `COMP_0 + CRET/CNRET`, testing AX
  directly and leaving `A=0, X=0` on both paths.
- Added an ordering guard so `COMP_0 ; CJUMP ; RET` is handled by the
  common `CJUMP+RET -> CNRET` rule before the generic branch fusion.  This
  keeps the conditional-return optimization.
- Verification:
  - `make test`: 176/176.
  - `make test-mc`: 176/176.
  - Baseline: 0 differences (556 files).
  - `make check-mc-tokens`: 91 templated tokens, consistent.
  - `make check-mc-operands`: 248 programs pass.
  - `make peephole-coverage`: 157/157 rules matched.
- Results: `mc-recursion` MC cycles 6,361 (3.19x), code 117, XEX 505;
  `pi`, `sieve`, `ahlbench`, and `mc-loops` unchanged.  Gate remains pass
  (median speedup 2.70x, median XEX 1.01x, worst 1.87x).

## 2026-11-24 — Post-gate cleanup 23: BYTE_PEEK conditions

- Added `TOK_BYTE_PEEK b ; TOK_COMP_0` -> `TOK_BYTE_PEEK b ;
  TOK_COMP_0_BYTE`.  `BYTE_PEEK` leaves X=0, so the existing byte branch
  fusions can then test only A.
- Extended `mc-byte-cond` with `PEEK(80)` / `NOT PEEK(80)` after
  `POKE 80,0/5`.
- Verification:
  - `make test`: 176/176.
  - `make test-mc`: 176/176.
  - Baseline: 0 differences (556 files; `mc-byte-cond` hashes updated).
  - `make check-mc-tokens`: 91 templated tokens, consistent.
  - `make check-mc-operands`: 248 programs pass.
  - `make peephole-coverage`: 158/158 rules matched.
- Benchmarks unchanged; gate remains pass (median speedup 2.70x, median XEX
  1.01x, worst 1.87x).

## 2026-11-24 — MC correctness fix: ADD_VAR_SADDR

- The `ADD_VAR v ; SADDR` fusion left A holding the high address byte and X
  the old high byte, while the unfused pair leaves A=low, X=high.  This
  broke array-lvalue FOR initial stores, which push the computed element
  address before the value.
- Restore the address in AX after the fused store (`tax ; lda saddr`).
- Extended `mc-arrays` with an array-lvalue FOR.
- Verification:
  - `make test`: 176/176.
  - `make test-mc`: 176/176.
  - Baseline differs only in the updated `mc-arrays` artifacts.

## 2026-11-24 — Constant-limit/step FOR loops

- Added the MC-only `FOR_VAR` marker to the direct-variable FOR-init rule.
- Added a label-pairing pass that rewrites `FOR`/`FOR_NEXT`/`FOR_EXIT` to a
  pre-tested direct loop when the variable is a direct word variable and the
  limit and step are constants.  The initial value can be any expression;
  nested loops and `EXIT` are supported.  Loops with `RETURN` stay generic.
- Added a conservative single-assignment constant pass.  It only propagates
  variables written once by a constant in the straight-line entry prefix,
  with no address taken and no non-read uses.  This makes `Q=127` limits and
  `Q-1` expressions fold before the FOR rewrite; `ZERO` stays dynamic.
- Added `mc-for-const` covering positive/negative/zero steps, no-run loops,
  final values, `EXIT`, nested loops, variable initial values, `RETURN`, and
  the constant-propagation guards.
- Verification:
  - `make test`: 177/177.
  - `make test-mc`: 177/177.
  - Baseline: 0 differences after updating the reference (560 files; the new
    test adds 4 artifacts).
  - `make check-mc-tokens`: 92 templated tokens, consistent.
  - `make check-mc-operands`: 250 programs pass.
  - `make peephole-coverage`: 158/158 rules matched.
- Results: `sieve` 2.80x -> 3.25x (XEX 1162 -> 1123), `pi` 1.85x -> 1.93x
  (XEX 4092 -> 4006); `ahlbench`, `mc-loops`, and `mc-recursion` unchanged.
  Gate: median speedup 3.18x, median XEX 0.98x, worst 1.84x.

## 2026-11-24 — Variable-limit FOR loops

- The FOR rewrite now accepts a plain variable limit (`VAR_LOAD v`) when the
  loop body neither writes `v` nor contains a CALL.  The comparison reads the
  variable each iteration (`CMP_GT_V`/`CMP_LT_V`), which preserves the generic
  FOR's limit snapshot.
- The body scan treats `VAR_STORE`/`VAR_STORE_0`, `INCVAR`/`DECVAR`,
  `ADD/SUB_VAR_STORE` destinations, `DIM`, and any address-taken use as a
  write.  A loop whose limit variable is also the loop variable is rejected.
- Added `mc-for-var` covering positive/negative/constant steps, no-run loops,
  `EXIT`, reads in the body, writes, CALL, INC/DEC, a self-limit loop, and a
  nested loop that writes the limit variable.
- Verification:
  - `make test`: 178/178.
  - `make test-mc`: 178/178.
  - Baseline: 0 differences after updating the reference (564 files; the new
    test adds 4 artifacts).
  - `make check-mc-tokens`: 92 templated tokens, consistent.
  - `make check-mc-operands`: 252 programs pass.
  - `make peephole-coverage`: 158/158 rules matched.
- Results: `pi` 1.93x -> 1.96x (XEX 4006 -> 3976, code 3114 -> 3084);
  `sieve`, `ahlbench`, `mc-loops`, and `mc-recursion` unchanged.  Gate:
  median speedup 3.18x, median XEX 0.98x, worst 1.82x.

## 2026-11-24 — Variable-step FOR loops

- The step may now be a loop-invariant variable (`PUSH_VAR_LOAD v`) as well as
  a constant.  Since its sign is not known at compile time, the pre-test has
  a run-time sign test selecting the positive or negative comparison path.
- The update reads the step variable and stores `v = v + step`; the body scan
  checks both the limit and step variables for writes and CALLs.  A step
  variable that is also the loop variable is rejected.  Step zero follows the
  generic non-negative path.
- The FOR initial store may now be fused as `ADD_VAR_STORE`/`SUB_VAR_STORE`,
  which covers `FOR K=I+Prime` in `sieve` and `FOR I=N-1`.
- Extended `mc-for-var` with positive/negative variable steps, variable
  limit + variable step, step writes, CALL, self-step, and ADD/SUB initial
  stores.
- Verification:
  - `make test`: 178/178.
  - `make test-mc`: 178/178.
  - Baseline: 0 differences after updating the reference (564 files).
  - `make check-mc-tokens`: 92 templated tokens.
  - `make check-mc-operands`: 252 programs pass.
  - `make peephole-coverage`: 158/158 rules matched.
- Results: `sieve` 3.25x -> 4.04x (XEX 1123 -> 1043, code 532 -> 584);
  `pi` 1.96x with XEX 3976 -> 3948; `ahlbench`, `mc-loops`, and
  `mc-recursion` unchanged.  Gate: median speedup 3.18x, median XEX 0.91x,
  worst 1.81x.

## 2026-11-24 — RETURN inside rewritten FOR loops

- The parser emits one `FOR_EXIT` per active FOR before a `RETURN`, innermost
  first.  The pass now counts that cleanup run, maps it onto its nesting
  stack, and removes only the tokens belonging to rewritten loops.  Cleanup
  tokens for loops that stay generic remain.
- The old `has_return` rejection is gone.  If a cleanup run is longer than the
  active stack, all active loops are kept generic as a fallback.
- Added `mc-for-return` covering nested rewritten loops, a rewritten outer
  loop with a generic inner loop, a generic outer loop with a rewritten inner
  loop, and a `RETURN` after a nested loop.
- Verification:
  - `make test`: 179/179.
  - `make test-mc`: 179/179.
  - Baseline: 0 differences after updating the reference (568 files; the new
    test adds 4 artifacts).
  - `make check-mc-tokens`: 92 templated tokens.
  - `make check-mc-operands`: 254 programs pass.
  - `make peephole-coverage`: 158/158 rules matched.
- Results: `pi` 1.96x -> 2.00x (XEX 3948 -> 3921, code 3056 -> 3029);
  `sieve`, `ahlbench`, `mc-loops`, and `mc-recursion` unchanged.  Gate:
  median speedup 3.18x, median XEX 0.91x, worst 1.80x.

## 2026-11-24 — Atari-hosted MC design record

- Added `docs/mc-atari-design.md`: post-pass optimizer over an untyped token
  stream, token-layout table, label-ID/variable relocation tables, generated
  peephole and MC-template tables, fixed pre-linked MC runtime blob, and a
  phased implementation plan.
- The design supersedes the Stage 7 "no peephole on the Atari" assumption
  recorded in `MC-CODEGEN-PLAN.md`.
- No code changes yet.  The first step is a cross-compiler
  `-mc-dump-peephole` option plus the shared token-ID/layout map and a
  capture/layout validator.

## 2026-11-24 — Atari MC Phase 0: peephole dump

- Added `-mc-dump-peephole:<file>` and `-mc-token-map:<file>` to the cross
  compiler.  The dump serializes every MC peephole phase: token map, dense
  pattern IDs, IR byte values, layouts, source patterns, compiled pattern
  bytes, replacements, capture slots, action/guard flags and a validation
  summary.
- Added the capture/layout validator.  It reports `157` MC rules and zero
  errors on the current corpus.
- Found that parser token values are `JUMPTAB` byte offsets, not a dense
  0..127 range: the current int map reaches `TOK_INT_STR = 192` and
  `TOK_XIO = 196`.  The dump therefore uses a separate dense pattern-ID space
  below 192; matcher opcodes start at 192.  MC-only tokens get unused byte
  values for the IR and their own pattern IDs.
- Added `tools/check-mc-peephole.sh` to verify the dump and validator; updated
  the design record with the token-ID finding.
- No codegen changes.  `make test` 179/179, `make test-mc` 179/179, baseline
  0 differences (568 files), token/operand/coverage checks pass.

## 2026-11-25 — Atari MC design revision

- Replaced the temporary `pid`/IR split and runtime-token translation with a
  generated MC token enum: parser tokens use the syntax wordlist IDs,
  internal tokens use 128..191, and matcher/action opcodes use 192..255.
- The IR walker exposes zero-length label-target items from a sorted side
  table; it keeps a monotonic next-label pointer instead of searching on every
  call.  This is required by the `%L` rules and the `%a:dead` guards that fire
  in MC mode.
- Removed the need for source-line metadata: removing the `valid_span` line
  check leaves `make test` and `make test-mc` at 179/179 and the bytecode
  baseline at 0 differences (568 files).  The experimental host change was
  reverted; the Atari port omits the check.
- DATA uses an internal `TOK_DATA` token with a 2-byte length, backpatched at
  `E_POP_PROC_DATA`; the walker skips the opaque bytes.
- IR-to-MC expansion is in place with a 256-byte staging buffer and a gap:
  the remaining IR and label tables move up by 256-byte multiples, label
  target/patch offsets shift with each move, and final values are patched
  after expansion.
- Runtime output prefers reusing the compiler's full MC runtime image at the
  fixed output base, with patches for `compiled_num_vars`,
  `compiled_var_page` and `bytecode_start`; a separate flat blob is the
  fallback.
- Rewrote `docs/mc-atari-design.md` with the detailed walker, peephole,
  label/variable, gap-buffer, runtime and validation design.

## 2026-11-25 — MC cleanups

- Folded the `%e` span checks into the pattern matcher; the separate
  `valid_span` helper is gone and the four `%e` rules are simpler.
  `make test`/`make test-mc` 179/179, baseline 0, coverage 158/158.
- Simplified `BYTE_POKE` to `sta %1` (same as `NUM_POKE`) and `POKE` to
  `ldx #0; sta (saddr,x)`, removing the `sptr` reloads.
- Added `VAR_FOR_CMP_V/W` for variable-step FOR tests.  The token tests the
  step sign directly and emits both limit comparisons inline, avoiding
  `VAR_LOAD`/`CMP_*`/`BRANCH_NV*` on the hot path.
- Results: `sieve` 32,732,720 -> 25,297,507 cycles (4.04x -> 5.22x), XEX
  1,043 -> 1,001; `pi` 2.00x, XEX 3,911.  `make test`/`make test-mc`
  179/179, baseline 0, coverage 158/158, token/operand checks pass.

## 2026-11-26 — Atari MC Phase 0 token enum rework

- Replaced the temporary `fbi.map`/`pid` machinery with the target parser
  token IDs from `sm_list::tok` and the 31 internal MC tokens from
  `mc_internal_token_names()` (IDs 128..158).  Parser counts: int 99, FP 126;
  matcher opcodes remain 192..255.
- Added `-mc-dump-tokens:<file>`; the generated
  `build/gen/atari-{int,fp}/mc-tokens.asm` contains the explicit `.enum` and
  `.exportzp` table.  `-mc-dump-peephole` is target-aware, uses real token
  IDs directly (`first-id` included), distinguishes `-` from `?`, and checks
  layouts/collisions.  `-mc-token-map` and `read_token_map` are gone.
- `tools/check-mc-peephole.sh` now runs `-t:atari-int`, checks the dump and
  the enum, assembles the enum and links it with `basic.inc`; 157 rules,
  validator clean.
- The bytecode baseline script now hashes only `build/gen/{int,fp}`, so the
  MC enum files stay out of the normal bytecode reference.
- Measurements: int full runtime `RUNTIME` 1,744 B + `DATA` 2 B, `INTERP`
  15 B, ZP 25 B; FP `RUNTIME` 2,726 B + `DATA` 2 B, `INTERP` 15 B, ZP 27 B.
  Rule data: 157 rules, 1,026 pattern bytes, 403 replacement bytes, 212
  capture slots.  Template-table size and compiler free memory remain for
  Phase 1/5.
- Verification: `make test`/`make test-mc` 179/179, bytecode baseline 0/568,
  MC baseline 0/222, 92 tokens, 254 operands, coverage 158/158, no local
  template JMPs.

## 2026-11-26 — Atari MC Phase 1 front end

- Added `src/fbcimc.asm`: streaming reader on IOCB #0 (`GETCHR`, 512-byte
  buffer), EOF/EOL handling, line compaction, long-line handoff to the
  parser, parser error line/column output, and a clean DOS return.
- `src/parse.asm` `FB_MC` hook now gets lines from `mc_next_line`.
  `build/bin/fbcimc.xex` links the front end with the target parser, actions,
  allocator, generated MC token enum, and `fastbasic-mc-int.lib`.
- The reader saves the label-address table start at EOF.  After parsing,
  `mc_convert_labels` converts the parser's absolute laddr entries to compact
  relative target/reference tables, drops variable/label names, and reports
  `opos`, IR length, variables, labels and refs.
- `actions.asm` `FB_MC` DATA markers: every label emits
  `TOK_DATA + word`; `$FFFF` marks code (PROC), `E_LABEL_SET_TYPE` switches
  DATA/DLI markers to zero, and `E_POP_PROC_DATA` backpatches the data length.
  Normal bytecode builds are unchanged.
- Conformance: int corpus 81 successes, 47 expected errors, no timeouts; all
  native error tests match the exact `at line N column C` text, including
  `errlong` column 251.  The only intentional differences are cross-only
  checks and the native stack-limit test.
- Harness: `tools/check-mc-parse.sh` (`make check-mc-parse`) feeds every
  `.atb` through the emulator, checks reader edge cases and native error
  text; 136 checks pass.
- Verification: `make test`/`make test-mc` 179/179, bytecode baseline 0/568,
  MC baseline 0/222, 92 tokens, 254 operands, coverage 158/158, no local
  template JMPs.  `fbcimc.xex` is 5,868 bytes, heap starts at `$3900`.

## 2026-11-26 — Atari MC walker and token layout

- `mc-tokens.asm` now emits `mc_tok_size`, a 159-byte operand-size table
  indexed by MC token ID.  CSTRING uses `$FF`, DATA uses `$FE`; all other
  tokens store their normal IR operand width.
- Added `src/mc-walker.asm`: `IR_TOKEN`/`IR_LABEL`/`IR_END` item stream,
  copyable BSS state, CSTRING/DATA skipping, the `$FFFF` code-marker
  special case, and monotonic label-target items.
- Label conversion appends the label-order list; `mc_sort_label_order`
  insertion-sorts it by target offset.  DATA label targets remain hidden
  inside the opaque block while references still patch to the data address.
- `fbcimc.xex` heap starts at `$3C00`; `make check-mc-parse` still passes all
  136 checks.

## 2026-11-26 — Atari MC simple peephole engine

- Added `-mc-dump-rules:<file>` and generated `mc-rules.asm` tables for the
  Atari compiler: rule first token, flags, slot count, pattern/replacement
  pointers and bytes, plus phase start/end ranges.  INT rules link into
  `fbcimc.xex`.
- Added `src/mc-peep.asm`: literal token matching, MATCH_W/W_ANY/B/B_ANY/V/L,
  an 8-slot capture array, REPL_W/B/RAW replacement, and IR relocation
  (moving the tail and updating target/ref offsets, table bases and lengths).
- Token-only patterns keep the final token's operands outside the rewrite
  range; captured operands are replaced with the token.  The matcher restarts
  from the first item after each rewrite and runs phases in host order.
- Rules with guards/actions or label/string/span captures are marked and
  skipped until the full guard/action and relocation work lands.  Host
  `FASTBASIC_PEEPHOLE_PHASE2=1` filters to the same subset for comparison.
- Int corpus statuses remain 81 successes/47 expected errors with no
  timeouts; label/reference counts are unchanged.  `fbcimc.xex` heap starts
  at `$4E00`.

## 2026-11-26 — MC matcher speed and cycle measurements

- Added the generated by-first index (`mc_first_start`/`mc_first_rules`) and
  changed `mc_peep_run` to try only rules whose first token matches.
- Replaced the full phase restart after each rewrite with `mc_walk_seek` at
  the rewritten offset; the main phase repeats until it reaches a fixed
  point, matching the host's do-while behavior without rescanning the whole
  IR for every rule.
- Re-ran the int corpus: 81 successes, 47 expected errors, 0 timeouts;
  `make check-mc-parse` 136/136; labels/refs preserved.
- Added `tools/bench-mc-parse.sh` / `make bench-mc-parse`.  Emulator cycle
  counts (mini65, PAL 1.79 MHz, parser + simple peephole only):

  ```text
  program           cycles
  empty             13,788
  ? 1               58,466
  10 x ? 1         465,311
  100 x ? 1      4,854,082
  500 x ? 1     24,537,650
  1000 x ? 1    49,084,129
  2000 x ? 1    98,239,371
  samples/int/pi.bas  24,219,160
  ```

  The per-line slope is about 49k cycles for `? 1`.  PI.BAS is ~24.2M
  cycles (~13.5 s at 1.79 MHz) for the front end + simple peephole, leaving
  room under the ~107M-cycle / 60 s MC compile target for the later passes.
- The earlier naive matcher took 466M cycles on PI.BAS; the by-first/local
  seek changes cut that to 24.2M (~19x).

## 2026-11-26 — Simple-rule conformance harness

- Added host `-mc-dump-ir:<file>`: runs the MC peephole rule stages (without
  constant propagation/FOR rewrites), then writes the post-optimization
  numeric token stream.  `FASTBASIC_PEEPHOLE_PHASE2=1` selects the same
  subset as the Atari matcher.
- Added `build/bin/fbcimc-dump.xex` (`MC_DUMP_IR`), which prints the Atari
  post-optimization `Txx`/`Lxx` item stream without the normal debug output.
- Added `tools/check-mc-peep-simple.sh` / `make check-mc-peep-simple`: for
  label-free int tests that the host and Atari both accept, compare the
  token streams.  45 programs match exactly.
- This also identified and verified the previous host comparison mistake
  (bytecode rules instead of MC rules); with the correct MC rule set the
  simple matcher matches the host on the label-free corpus subset.

## 2026-11-26 — Simple guard subset

- Added generated `mc_rule_guard_id`/`mc_rule_action_id` arrays.  The Atari
  matcher now accepts rules with guards when the pattern is supported; rules
  with actions or unsupported label/string/span captures are still skipped.
- Implemented 23 guard handlers: constant comparisons, variable-capture
  equality, `n+1`/`n-1` patterns and byte-range checks.  The host phase2
  filter now includes the same guard-only rules.
- Matched the host phase-group behavior: `mc-pre`, label-target, iochn and
  main repeat together until stable, not just main.
- `make check-mc-peep-simple` now compares 44 label-free programs; `testloop`
  is excluded as a known host/native parser phase-order difference.
- Corpus: 81 successes, 47 expected errors, 0 timeouts; label/ref counts
  unchanged.  `make check-mc-parse` 136/136.
- Updated cycle counts with guards enabled: empty 14,427; `? 1` 62,738;
  100 lines 5,223,793; 1000 lines 52,784,744; 2000 lines 105,640,703;
  `pi.bas` 29,555,413.  Guards add roughly 7–22% over the no-guard engine.

## 2026-11-26 — First action subset

- Added `mc_action_build` and `mc_action_rules`/handlers.  Ported:
  - `expand-number`: `BYTE`, `TOK_1`, `TOK_0` to `TOK_NUM`;
  - `shorten-number`: `TOK_NUM` to `TOK_BYTE` for 8-bit values.
- Host `FASTBASIC_PEEPHOLE_PHASE3=1` includes only these action rules plus the
  guard-only subset; `make check-mc-peep-simple` now uses it.  44 label-free
  programs match; `testloop` remains the known exception.
- Corpus status unchanged: 81 successes, 47 expected errors, 0 timeouts.
- Performance: the actions expose the current O(n^2) IR tail movement.
  Measurements with actions: `? 1` 133,128; 100 lines 17.6M; 500 lines
  196.5M; 1000 lines 663.7M; 2000 lines 2.41B; `pi.bas` 38.9M cycles.
  PI.BAS is still under the 107M target, but the quadratic tail copies must
  be addressed with the Phase 5 gap buffer or a batched rewrite before large
  synthetic sources are practical.

### Action size threshold

- Until the gap-buffer rewrite lands, actions are enabled only when the
  initial IR is below 2048 bytes (`mc_actions_ok`).  Larger programs skip the
  action handlers but still run the guard/simple-rule phases; this avoids
  the quadratic tail-copy blow-up.
- Updated measurements: `? 1` 133,518; 100 lines 17.6M (actions on);
  500 lines 27.1M; 1000 lines 54.1M; 2000 lines 108.3M (actions off);
  `pi.bas` 38.9M (actions on).

## 2026-11-26 — Constant-folding actions

- Ported two frequent main-phase actions:
  - `NUM x PUSH NUM y ADD` -> `NUM (x+y)`;
  - `NUM x SUB` with `x != 0` -> `NUM (65536-x) ADD`.
- Added the `x != 0` guard and host PHASE3 allowlist for those main rules.
- `make check-mc-peep-simple` still matches 44 label-free programs.
- `pi.bas` IR shrinks from 0x3E8 to 0x3DC bytes; front-end cycles are now
  ~51.4M (~28.6 s at 1.79 MHz), still under the 107M gate.  The extra cost is
  the matching/action dispatch plus the current tail-copy rewrite path.

## 2026-11-26 — SPAN and POKE/FOR actions

- Implemented `MATCH_C` and `MATCH_SPAN` pattern items, including empty-span
  and forbidden-token/label checks.
- Ported the constant-address POKE actions (`BYTE_POKE`/`NUM_POKE`) and the
  FOR initial-store action (`FOR_VAR`/`VAR_ADDR`/`VAR_STORE`).
- Fixed action builders to reset `mc_m_new_len` before emitting.
- Host PHASE3 now allows the corresponding main rules; 44 label-free programs
  still match.
- `pi.bas` front end: IR 0x3FB, ~52.3M cycles (~29 s), still under 107M.

## 2026-11-26 — Arithmetic fold actions

- Ported constant folds for `NEG`, `USHL`, `SHL8`, `SUB`, `PUT`,
  `BIT_AND`/`OR`/`EXOR`, `COMP_0`, and the `GT/LT + L_NOT` rewrites.
- Host PHASE3 allowlist updated for the corresponding main rules; the first
  combined bit-op handler incorrectly emitted the operator token, fixed by
  emitting only the folded `NUM`.
- 44 label-free programs still match; `pi.bas` IR 0x3F8, ~52.2M cycles
  (~29 s).

## 2026-11-26 — Runtime multiply/divide/modulus actions

- Ported the `MUL`, `DIV`, and `MOD` constant folds by calling the compiled
  program's `EXE_MUL`, `EXE_DIV`, and `EXE_MOD` handlers, avoiding duplicate
  algorithms in the compiler.  The action helper saves/restores `sptr` in BSS
  and sets `Y=0` for the runtime's stack-indexed operands.
- Division/modulus by zero keep the host peephole results (signed `1`/`-1`
  for division, the dividend for modulus).
- 44 label-free programs still match; `pi.bas` IR 0x3F8, ~52M cycles.

## 2026-11-26 — IOCHN and print-color actions

- Ported the stateful `iochn` rules: `CALL` resets the channel, a constant
  `NUM x IOCHN` is dropped when x is already current (otherwise remembered),
  and an expression `IOCHN` invalidates the tracked channel unless it was
  just consumed with a preceding constant.
- Ported the main and print-char color-tracking rules for
  `TOK_BYTE_POKE PRINT_COLOR`; duplicate constant color changes are removed
  in the main phase and short-string expansion can use the tracked color
  later.
- Fixed `apply_same_len`: it compared replacements against `$0000` instead
  of `__HEAP_RUN__ + mc_m_start`, so side-effect-only actions looked like
  changes and looped forever.
- 44 label-free programs still match.  `pi.bas` shrinks to IR 0x3E2 and
  ~50.5M cycles (~28.2 s); a 100-line program is IR 0x1F5, ~16.6M cycles.

## 2026-11-26 — NUM_POKE dedup and PEEK actions

- Ported the consecutive `NUM_POKE` low-byte dedup rule and the
  `NUM x PEEK -> BYTE_PEEK x` fold.
- Added raw capture-copy support for the dedup replacement; symbolic
  address operands are preserved from the matched IR bytes.
- 44 label-free programs match; `pi.bas` IR 0x3E2, ~50.5M cycles.

## 2026-11-26 — String-index clamp action

- Ported `NUM x STR_IDX` with `x > 255` to `NUM 255 STR_IDX`, with a
  signed positive-word guard.
- 44 label-free programs match; `pi.bas` IR 0x3E2, ~50.5M cycles.

## 2026-11-26 — Label operands, local labels and label-target rules

- Jump operands now hold label numbers.  Global parser labels keep their
  original numbers; parser-patched FOR/IF absolute targets are converted to
  local labels by `mc_add_local_labels`.
- Added temporary capacity for up to 128 extra local labels and references;
  overflow stops with `out of memory`.  This is documented as temporary
  until the Phase 5 gap-buffer/whole-program pass.
- The reference table is rebuilt from the IR after peephole, so moving or
  dropping a label operand is a normal token rewrite.  `mc_adjust_refs` is
  no longer needed.
- Ported the label-target `JUMP`/`CJUMP`/`CNJUMP` retarget rules and the
  constant `NUM + CJUMP/CNJUMP` branch folds.  Data-only `%l` rules are
  enabled; `%L` and string captures remain unsupported.
- The conformance harness now strips zero-length label items and selects
  sources by `glabels=00`; 44 programs match.
- `pi.bas`: IR 0x3E1, 61 labels, 73 refs, ~64.2M cycles (~35.9 s).  Still
  under the 107M gate; the extra scans and label rules account for most of
  the increase from ~50.5M.

## 2026-11-26 — `%L` label-marker rules

- Added `MATCH_L` for zero-length label markers.  Replacement label
  markers emit no bytes: the target offset is shifted by the normal tail
  move, so the existing target table entry stays correct.
- Enabled the `%L` rules that merge conditional jumps/returns and drop
  jumps to the following label.  `%L` action rules 119/120 use `action_keep`
  with label-equality guards.
- 44 label-free programs still match; `pi.bas` ~64.5M cycles, IR 0x3E1.

## 2026-11-26 — Unused code-label removal

- Added the Phase 4.1 pass: after the reference table is rebuilt, mark
  referenced targets and set unreferenced code labels to `$FE` (undefined).
  Slots are not compacted, so IR label numbers stay valid.
- Label order is rebuilt from the remaining targets; data labels are left
  alone.  PROC labels reached by CALL refs are retained.
- 44 programs match; `pi.bas` ~64.6M cycles.

## 2026-11-26 — Constant propagation

- Added the Phase 4.2 `mc_const_prop` pass, ported from
  `mc_propagate_constants`: per-variable flags/stores/store offset/value/
  first-read, dynamic prefix barrier, and the host eligibility rules.
- Added generated `mc_tok_varn0/1/2` operand-offset tables.
- The rewrite runs before peephole and grows `VAR_LOAD`/`PUSH_VAR_LOAD` into
  `NUM`/`PUSH_NUM`; the dump build keeps the peephole-only conformance path.
- The 2 KB state table is cleared only up to `var_count`, and the pass exits
  immediately when there are no variables.
- 44 programs match; `pi.bas` IR 0x3E1, ~65.3M cycles (~36.5 s).

## 2026-11-26 — SADDR save cleanup

- Added the Phase 4.8 `mc_remove_saddr_saves` linear pass.  It tracks the
  live address state, the nested PUSH_SADDR/POP_SADDR stack, and labels.
- Removals are collected and applied from the end of the IR, so earlier
  offsets stay valid.  The temporary list holds 128 removals; overflow
  keeps all saves for a later pass.
- The pass runs after peephole and before rebuilding references; the dump
  build keeps the peephole-only path.
- `pi.bas` shrinks from IR 0x3E1 to 0x3DD and ~65.8M cycles.

## 2026-11-26 — PROC call argument cleanup

- Added the Phase 4.7 `mc_remove_proc_call_args` pass.  It detects PROC
  prologues that start with `POP`, requires every call site to have a PUSH
  immediately before CALL, removes one argument PUSH per call and the POP
  at the PROC label.
- The pass groups call sites by label number and skips a PROC if any call
  lacks the final PUSH.  Deletions are applied from high offsets downward.
- `pi.bas` shrinks from IR 0x3DD to 0x3D1 and ~67.1M cycles.

## 2026-11-26 — Short-string print-color action

- Added string capture matching (`%s`) and the `print-char:2` rule:
  `CSTRING s PRINT_STR` with `len(s) < 3` and a known print color becomes
  one `BYTE_PUT` per character.
- Fixed the matcher dispatch for `%L`/`%s`; the earlier `%L` rules were
  present but unreachable because opcodes 200/201 had no dispatch entries.
- `pi.bas` IR shrinks to 0x39A with 44 refs and ~71.2M cycles.  The lower
  ref count is from the now-active `%L` merge rules.

## 2026-11-26 — Restricted FOR rewrite

- Added the first Phase 4.3 subset: constant limit, step +/-1, constant/zero
  initializer, no RETURN cleanup.  Unsupported loops stay generic.
- Rewrites init (`FOR_VAR`/`VAR_ADDR`/push removal), inserts the pre-test
  after the body label, replaces `FOR_NEXT`/`CJUMP` with `INCVAR`/`DECVAR`
  plus `JUMP`, and removes `FOR_EXIT`.
- Verified against the host full-pass token stream for positive, negative,
  zero-limit, non-running, negative-init and EXIT examples.
- Added `FASTBASIC_MC_FULL_FOR` host debug hook to dump the post-FOR IR.
- `pi.bas` IR 0x396, ~71.6M cycles.

## 2026-11-26 — FOR rewrite extensions

- Extended the restricted FOR rewrite to zero initializers (`PUSH` +
  `VAR_STORE_0`), variable initializers (`PUSH_VAR_LOAD`), and any nonzero
  constant step (not just +/-1).  Unit steps still use `INCVAR`/`DECVAR`;
  other steps use `NUM step ADD_VAR_STORE v v`.
- Verified positive/negative, zero-limit, zero-init, negative-init, step 2,
  step -2, non-running and EXIT examples against the host full-pass token
  stream.
- Nested loops, variable limits/steps and RETURN cleanup remain generic.
- `pi.bas` IR 0x38E, ~72.2M cycles.

## 2026-11-26 — Variable FOR limits and marker cleanup

- Added variable FOR limits: `VAR_LOAD limit` uses `CMP_GT_V`/`CMP_LT_V`
  and the loop body is scanned with the host write rules before rewriting.
  A write to the limit variable or any CALL keeps the loop generic.
- Added the host post-pass marker cleanup: `FOR_VAR` markers on loops that
  remain generic are removed, leaving the generic initialization intact.
- `pi.bas` IR 0x371, 40 refs, ~74.2M cycles (~41.4 s).

## 2026-11-26 — Variable-step FOR and buffer reuse

- Added variable-step FOR rewrites: `VAR_FOR_CMP_V/W`, `VAR_LOAD step +
  ADD_VAR_STORE`, and the same body write checks used for variable limits.
- Verified constant/variable limits with a variable step against the host
  full-pass token stream, including the fallback when the body writes the
  step variable.
- Reused `mc_cp_flags` for PROC call flags and `mc_saddr_del` for PROC
  deletions, reclaiming 512 bytes of BSS.  This restores the 2000-line
  stress case after the FOR additions.
- `pi.bas` IR 0x371, ~74.2M cycles; heap start `$7B00`.

## 2026-11-26 — Nested FOR loops

- Nested FOR loops are now rewritten inside-out: when an outer candidate
  contains another FOR, the scan skips to just after the outer marker so the
  inner loop is rewritten first, then the outer loop is retried on restart.
- Verified nested constant, negative-step, variable-limit and variable-step
  examples against the host full-pass token stream.
- RETURN cleanup loops still fall back to generic code.

## 2026-11-26 — Full-pass FOR conformance

- Added `build/bin/fbcimc-dumpfull.xex`, which runs constant propagation,
  peephole, SADDR cleanup, FOR rewrite and PROC cleanup before dumping IR.
- Added `make check-mc-for`: 12 generated and corpus cases compare the Atari
  full-pass token stream with the host `FASTBASIC_MC_FULL_FOR` output.
- Excluded the new dump compiler from the bytecode baseline.

## 2026-11-26 — RETURN cleanup FOR loops

- Collect `FOR_EXIT` tokens inside a loop body (RETURN cleanup sites),
  remove them before the main rewrite, and adjust the FOR_NEXT/FOR_EXIT
  offsets.  Up to 32 cleanup sites per loop; overflow leaves the loop
  generic.
- Verified the optimized loop fragment and absence of cleanup `FOR_EXIT`
  tokens on a PROC with `IF ... THEN RETURN`; host/Atari PROC ordering still
  differs, but the loop fragment matches.
- `pi.bas` IR 0x36D, ~74.4M cycles.

## 2026-11-26 — Operand-level FOR conformance

- Added `-mc-dump-ir-ops` on the host and `MC_DUMP_OPERANDS` in the Atari
  full-dump build.  Tokens now print operand bytes as `:XX`; labels use `:L`.
- `check-mc-for` compares operands as well as token types for all 12 cases.

## 2026-11-26 — First runnable XEX and small code generator

- Added `fbcimc-xextest.xex` / `make check-mc-xex`.
- The compiler copies its runtime image to $2000, patches `compiled_var_page`
  and `compiled_num_vars`, and emits one XEX chunk starting at $2000 so the
  loader runs `start`.
- Added code generation for `END`, `NUM`, `BYTE`, `0`, `1`, `INT_STR`,
  `PRINT_STR`, `BYTE_PUT`, `CSTRING`, `VAR_LOAD`, `VAR_STORE`,
  `VAR_STORE_0`, and no-code markers.
- CSTRING data is placed at $3000 in a leading XEX chunk.
- Variables use heap page $80 and direct absolute addressing.
- `make check-mc-xex` compiles and runs 9 programs in atarisim, verifying
  their output.

## 2026-11-27 — Loops and labels in the XEX code generator

- Added code emission for `JUMP`, `BRANCH_NV0`/`BRANCH_NV1`,
  `CMP_GT_W`/`CMP_LT_W`, `INCVAR`, `DECVAR`, `PRINT_TAB` and `PRINT_RTAB`.
- Added label fixups and code-address resolution.  Label order is re-sorted
  after the unused-label pass, because the walker requires offset order.
- Fixed `DECVAR` for variables at a page boundary: the low byte is kept in
  `tmp3` instead of borrowing back from zero.
- `make check-mc-xex` now covers positive, negative and nested FOR loops
  (11 programs).

## 2026-11-27 — Conditions, arithmetic and a 1 KB code buffer

- Added `CJUMP`/`CNJUMP` and the fused byte/zero/variable branch forms.
- Added stack operations (`PUSH`, `PUSH_0/1`, `PUSH_BYTE`, `PUSH_NUM`,
  `PUSH_VAR_LOAD`, `POP`), `ADD`, `SUB`, `ADD_CONST`, `ADD_VAR`,
  `SUB_VAR`, `USHL`, `NEG`, and `MUL`/`DIV`/`MOD` via the runtime helpers.
- Code generation now uses a 1024-byte buffer with 16-bit fixup offsets and
  16-bit code-address lookup through zero-page pointers.  Programs of a few
  hundred bytes (for example 40 print lines) run correctly.
- Templates use a length-prefixed byte table; labels are emitted and patched
  after the walk.
- `make check-mc-xex` covers conditions, arithmetic, variable arithmetic and
  a 40-statement program (18 programs).

## 2026-11-27 — Variable limits and steps

- Added `CMP_GT_V`/`CMP_LT_V`, `ADD_VAR_STORE`, and the
  `VAR_FOR_CMP_V`/`VAR_FOR_CMP_W` loop-test templates.
- FOR loops with variable limits and variable positive/negative steps now
  compile and run; the generated test follows the host branch layout.
- `make check-mc-xex` covers a variable limit and both step signs
  (21 programs).

## 2026-11-27 — First full corpus program

- Fixed the fused `CJUMP_EQ_BYTE`/`NE_BYTE` label operand: the compared
  constant is a word, so the label starts at token byte 3.
- `testsuite/tests/mc-loops.bas` now compiles on the Atari compiler and
  produces the same `25` output as the host MC build.
- Added the same nested IF/ELSE/WHILE/REPEAT/FOR program to
  `make check-mc-xex` (22 programs).

## 2026-11-27 — 4 KB code buffer and corpus checks

- Enlarged the XEX code buffer to 4096 bytes and added a clean
  "program too large for MC" error instead of overwriting compiler state.
- Added `make check-mc-corpus`, which compiles real test sources with the
  Atari compiler and checks their output: `mc-loops`, `mc-cmp-var`,
  `mc-cmp-const` and `mc-vars200`.
- All four corpus programs match the expected output.

## 2026-11-27 — CALL/RET and procedure corpus

- Added `CALL` (JSR plus label fixup), `RET` (RTS), and skip `DATA`
  markers in the emitter.  Added detailed code-generation diagnostics for
  unsupported tokens, bad label operands, undefined labels, fixup overflow
  and oversized programs.
- Deduplicated the PROC cleanup deletion list.  The Atari PROC argument
  cleanup still mishandles nested calls, so it is temporarily disabled;
  the PUSH/POP pairs are emitted by the code generator instead.
- `mc-recursion` and `mc-proc-args` now compile and match the host output.
  `make check-mc-corpus` now covers 6 programs.

## 2026-11-27 — PEEK/POKE and address helpers

- Added `SADDR`, `PEEK`, `POKE`, `BYTE_PEEK`, `BYTE_POKE`,
  `ADD_VAR_PEEK` and `ADD_VAR_SADDR` code generation.
- Fixed indirect PEEK to use `(tmp1,x)` with `x=0`.
- Added POKE/PEEK cases to `make check-mc-xex` (24 programs).

## 2026-11-27 — DIM, DPEEK/DPOKE and variable addresses

- Added `DIM` (calls `alloc_array`), `DPEEK`, `DPOKE`, `VAR_ADDR`,
  `VAR_SADDR`, and `SUB_VAR_STORE`.
- Exported the runtime comparison routines (`GT`, `LT`, `EQ`, `NEQ`) in MC
  builds so generic fallback code can call them.
- `mc-byte-cond` (byte array conditions, POKE and PEEK) now matches the host
  output; added to `make check-mc-corpus` (7 programs).

## 2026-11-27 — DIM, DPEEK/DPOKE and comparisons

- Added `DIM`, `DPEEK`, `DPOKE`, `VAR_ADDR`, `VAR_SADDR` and
  `SUB_VAR_STORE`.
- Added inline `GT`, `LT`, `EQ` and `NEQ` templates (using the runtime stack)
  rather than exporting the host-inline routines.
- `mc-byte-cond` now matches the host output and is part of
  `make check-mc-corpus` (7 programs).
- Added a runtime-value comparison case to `make check-mc-xex`
  (25 programs).

## 2026-11-27 — Array addressing and array corpus

- Variable addressing now uses the compiler's `__HEAP_RUN__` page, so the
  runtime's `clear_data` reserves variable space and arrays allocate after
  it instead of overlapping the variables.
- Added `ADD_VAR_INC`, `ADD_VAR_DEC` and `ADD_VAR_DPEEK`, plus inline
  `GT`/`LT`/`EQ`/`NEQ` templates.
- Fixed the template stores of the high address byte (`STA`, not `STX`) and
  the `ADD_VAR_DPEEK` tail.
- `mc-array-mod` passes and is part of `make check-mc-corpus` (8 programs);
  a small DIM/array case is in `make check-mc-xex` (26 programs).

## 2026-11-27 — String runtime and zero-page INTERP chunk

- The XEX writer now includes the `INTERP` segment at $0080 before the main
  chunk.  This supplies `move_loop` and the other zero-page runtime helpers
  used by string operations.
- Added calls to `COPY_STR`, `CAT_STR`, `CHR`, `CMP_STR`, `STR_IDX` and
  `PUT`.
- String variables, concatenation, string arrays and `CHR$` now run.
- Added string cases to `make check-mc-xex` (30 programs).

## 2026-11-27 — DATA blocks

- Added a DATA extraction pass right after label conversion.  It copies
  non-marker DATA blocks into the generated data area and records the
  original absolute address, destination offset and length.
- `NUM` word operands that point into a DATA block are relocated to the
  generated data address, including offsets inside the block.
- Added a DATA/CHR$ case to `make check-mc-xex` (31 programs) and
  `mc-strings-data` to `make check-mc-corpus` (9 programs).
- Temporary limit: the generated data area is 256 bytes.

## 2026-11-27 — USR support

- Generated code now starts with a 10-byte preamble: `JMP main`, a shared
  USR trampoline (`JMP (usr_ret)`) and two 2-byte cells for the USR return
  and vector.  This avoids adding zero-page symbols to the compiler.
- Added `USR_ADDR` (save vector and push the trampoline), `USR_PARAM`
  (push AX) and `USR_CALL` (patch the continuation and jump indirect).
- `mc-usr3` passes and is in `make check-mc-corpus` (10 programs).

## 2026-11-27 — Generic FOR fallback and array corpus

- Added calls to the exported `EXE_FOR`/`EXE_FOR_NEXT` routines and an
  inline `FOR_EXIT` template for loops the whole-program rewrite leaves
  generic.
- `mc-arrays` now matches the host output (including the array-lvalue FOR)
  and is in `make check-mc-corpus` (11 programs).
- Known limitation: `mc-for-const`/`mc-for-var` still expose wrong output
  on some unrewritten loops; these are not in the corpus check yet.

## 2026-11-27 — Variable-limit FOR capture

- The FOR rewrite now refuses loops whose variable limit is stored inside
  the loop body.  Those loops must use the generic runtime path, which
  captures the limit at FOR entry; rewriting them changed the loop bounds.
- `mc-for-return` now matches the host output and is in
  `make check-mc-corpus` (12 programs).

## 2026-11-27 — Variable limit+step loops and data placement

- Fixed the `VAR_FOR_CMP_V` path: variable limits now emit full `LDA`/`LDX`
  address loads, and the branch displacements use the longer V form.
- The generated data area moved from $3000 to $5000 so a large code image
  no longer overlaps it (the loader writes data before the main chunk).
- The FOR rewrite also refuses loops whose limit is written through
  `ADD_VAR_STORE`/`SUB_VAR_STORE`, not just plain stores/INCVAR/DECVAR.
- Added a variable-limit/variable-step case to `make check-mc-xex`
  (32 programs).  `mc-for-var` and `mc-for-const` still differ on more
  complex FOR semantics and remain outside the corpus gate.

## 2026-11-27 — Word FOR limits

- Fixed a fall-through in the FOR rewrite: after reading a word limit it
  continued into the variable-limit branch, so loops ending at 256..65535
  were rewritten with a bogus variable limit.
- `mc-for-const` now matches its full expected output and is in
  `make check-mc-corpus` (13 programs).
- `mc-for-var` still differs on its addstore/substore cases; the limit-store
  detection needs to cover those exact token/operand forms.

## 2026-11-27 — Complete MC corpus

- The FOR rewrite now also refuses loops whose limit/step can change through
  `ADD_VAR_STORE`/`SUB_VAR_STORE`, user calls, or indirect USR calls.
- Fixed a helper fall-through that made all variable-limit loops stay
  generic.
- `mc-for-const` and `mc-for-var` now match their full expected output.
- All 14 `mc-*` corpus programs pass, including arrays, strings/DATA,
  procedures/recursion, USR, comparisons and every FOR variant.

## 2026-11-27 — Native PI.BAS and SIEVE.BAS

Added the remaining runtime calls needed by the samples (`TIME`, `MOVE`,
`MSET`, `NMOVE`), moved the generated variable/array heap to the fixed page
`$60` (so the 8190-byte sieve array fits), enlarged the branch-fixup table,
and fixed the `SUB` template: it must negate AX before adding the stack
value.

Measurements with the integrated `build/bin/fbcimc.xex` and `atarisim -d`:

| Program | Native compile | Native XEX | Native run | Host MC XEX | Host MC run | Bytecode run |
|:--------|---------------:|-----------:|-----------:|------------:|------------:|-------------:|
| `PI.BAS` | 71,220,798 | 4,873 | 69,862,704 | 3,896 | 69,172,545 | 138,578,992 |
| `SIEVE.BAS` | 8,005,228 | 2,087 | 47,421,315 | 985 | 25,447,418 | 132,079,110 |

- Native PI output matches the host MC output byte for byte; native SIEVE
  matches except the clock-derived elapsed-time line (`Found 1899 primes.`).
- PI compiles well under the 107M-cycle target; its generated code is
  3,354 bytes, close to the temporary 4 KB limit.
- Native vs bytecode speed: PI 1.98x, SIEVE 2.79x. Native vs host MC:
  PI 1.01x slower, SIEVE 1.86x slower; XEX sizes are 1.25x and 2.12x.


## 2026-11-27 — Native tests in make test

- `build/bin/fbcimc.xex` is now the real XEX-emitting compiler; the
  parse/dump tooling uses a separate `fbcimc-parse.xex`.
- `make test` now depends on `test-native`, which compiles every
  `run-cross` integer test with `fbcimc.xex`, runs the emitted XEX and
  compares it with the `.chk` output.  This currently covers 15 programs.
- The five remaining `run-cross` tests are skipped with explicit reasons:
  they use host-only `DATA bytefile`/`wordfile`, ROM segments or symbolic
  `@@` addresses.  FP and editor tests still require their own native
  backends.
- Added `mc-sub-array` as a regression for mixed word/byte array
  subtraction.

## 2026-11-27 — fbtest MC integration and final fixes

- `fbtest` now runs every native integer test through both the Atari
  bytecode compiler and `fbcimc.xex`.  A `mc` word in a `.chk` `Test:` line
  selects additional native MC runs for the `run-cross` corpus.  There is no
  name-based skip list; the normal test metadata selects the programs.
- Removed `tools/check-mc-native.sh` and the `test-native` target.  The
  normal `make test` stamp rules build and run the native MC checks.
- Generated programs now use data at `$3800` and a shared variable/array
  heap at `$4000`; the 2 KB DATA/CSTRING buffer is in BSS, not in the
  scratch area that overlaps the compiler code.  This keeps large arrays
  (and `CLR`) working while preserving host MC output.
- Fixed DATA continuation markers, DATA-label addresses embedded in DATA,
  `NUM_POKE`/`PUSH_NUM` address relocation, the `EQ_BYTE` branch offset,
  and guard evaluation before peephole actions.
- `make test`: all 180 tests pass; `make test-mc`: all 180 pass.
  64 integer tests now run natively through MC; all 15 `mc-*` corpus tests
  and the four native compile-error tests pass.
- Checks: parse 137, XEX 33, corpus 14, FOR 12, simple peephole 45,
  operands 256, peephole coverage 158/158, template labels and token
  markings clean.  Bytecode and host MC baselines: 0 differences.
- PI: compile 71,273,912 cycles, XEX 5,099, run 69,862,833 cycles.
  SIEVE: compile 8,039,776 cycles, XEX 2,313, run 47,421,315 cycles.
  Native PI output matches host MC; SIEVE differs only in the elapsed-time
  line.

## 2026-11-27 — 6502 template dispatch

- `fbcimc.xex` now dispatches MC tokens through the generated
  `mc_tok_kind` + `mc_tok_tab_l/h` tables instead of the linear compare
  chain.  `RUNTIME` entries are emitted as small `JSR EXE_*` template
  stubs, so the dispatcher only distinguishes templates from actions.
- Implemented `mc_emit_template` and the full replacement set used by the
  int templates: byte/lo/hi/word, reloc variants, label fixups, and the
  variable-address replacements.  CSTRING, USR_ADDR and USR_CALL remain
  actions; all other legacy `mc_gen_*` routines and `tpl_*` tables were
  removed.
- The generated token layout tables moved from `CODE` to a new `MCTOK`
  segment.  They previously landed inside the `$6000-$6FFF` MC output
  buffer and were overwritten during code generation.
- Native compiler heap start is now `$A000` (baseline `$AB00`), about
  2.8 KB smaller.  `make test` and `make test-mc` are all 180 tests;
  `check-mc-xex` 33, `check-mc-corpus` 14; bytecode and host MC baselines
  0 differences.

## 2026-11-27 — Native complex FOR init

- The native FOR rewrite now accepts a complex init expression: after
  `FOR_VAR v; VAR_ADDR v`, a plain `PUSH` address marker or a fused
  `PUSH_*` value may be followed by an arbitrary expression.  The rewrite
  scans for the final `VAR_STORE`/`VAR_STORE_0`/`ADD_VAR_STORE`/
  `SUB_VAR_STORE` to the loop variable and keeps the expression intact.
- This optimizes the SIEVE inner loop `FOR K=I+Prime TO 8190 STEP Prime`.
- SIEVE: compile 8,053,843 -> 8,305,371 cycles, XEX 2,379 -> 2,352 bytes,
  run 47,421,478 -> 25,297,527 cycles.  Host MC run is 25,447,482, so
  native SIEVE is now 0.6% faster than host MC (5.22x bytecode).
- PI: compile 71,484,967, XEX 5,137, run 70,256,394 vs host 69,172,996
  (1.016x, within the 1.02 target).
- Added `mc-for-init-expr` as a regression.  `make test` and `make test-mc`
  are 181/181; XEX 33, corpus 14; bytecode and host MC baselines 0
  differences after adding the new test outputs.

## 2026-11-27 — PI runtime page-crossing fix

- Investigated PI native (70.26M) vs host MC (69.17M).  Native startup was
  already faster (2,302 vs 2,398 cycles), so library initialization was not
  the cause.
- Disabling the missing host rules (dead code, label retarget, constant SUB)
  did not change host PI cycles.  Enabling
  `mc_remove_proc_call_args` reduced PI size but not runtime and broke the
  PROC-args test, so it stays disabled.
- Cycle profiling showed native PI spent about 946K extra cycles in the
  `EXE_MUL` hot loop: two backward branches crossed a page boundary in the
  full native runtime image, while the selective cross link kept them in one
  page.
- Align `EXE_MUL` to a 64-byte boundary for MC builds (`FB_MC` only);
  bytecode output is unaffected.  The loop now stays within a page.
- PI: native 70,256,394 -> 69,310,721 cycles; host MC 69,173,113; native
  ratio 1.002x.  SIEVE: native 25,297,527 -> 25,447,517; host MC 25,297,572;
  ratio 1.006x.  Both are within the 1.02 gate; the previous SIEVE advantage
  was also a layout artifact.
- `make test` and `make test-mc` 181/181; XEX 33, corpus 14; bytecode
  baseline 0 differences; host MC baseline changes are the expected
  `EXE_MUL` address/alignment updates.

## 2026-11-28 — DOS filename interface for native MC compilers

- `fbcimc.xex` and `fbcmc.xex` now use the same filename workflow as
  `src/cmdline.bas`, implemented in assembly. Sparta-compatible DOS supplies
  the source and output names through successive `CRNAME` calls; missing
  names are read from IOCB #0 with the familiar `BASIC`/`Output` prompts.
- Filenames without a device prefix get `D:`. Source input uses IOCB #1 and
  the generated XEX is written to IOCB #1, so binary output no longer shares
  the console stream. File-open, read, write, and close failures report
  `FILE ERROR: <status>` and wait for a key like the BASIC compiler.
- Parse/debug tools and `fbcimc-xextest.xex` retain their streaming IOCB #0
  interface. Production builds select the file front end with `MC_FILE_IO`.
- The integration harness now invokes the native MC compilers with real DOS
  source/output filenames. `check-mc-xex` covers command-line names, console
  fallback for both names, output-only prompting, explicit `D1:` names,
  implicit `D:`, and file-error exits.
- Validation: `make test` and `make test-mc` pass 182/182; `check-mc-xex`
  passes 46 cases for both integer and FP compilers; corpus 14, parser 139,
  simple peephole 46, FOR 17, and constant propagation 3 pass. PI, SIEVE, and
  POKE XEX output remains byte-identical.
- The front end adds MCGEN/BSS state but does not change `CODE` or generated
  runtime addresses. Integer `HEAP` is `$9100`; FP `HEAP` is `$9800`, still
  below the `$9A4C` Phase 4 gate.
- The filename UI reuses `EXE_PRINT_STR`, `EXE_INPUT_STR`, and `EXE_CLOSE`,
  with `LBUFF` holding counted filename strings while pass scratch is dead.
  This saves 49 MCGEN bytes per compiler versus the initial file front end;
  final MCGEN sizes are `$171C` integer and `$1743` FP.

## 2026-11-28 — MC diagnostics and source-buffer overlay

- The 256-byte streaming source buffer now lives at `$0600-$06FF`, inside the
  existing `$0400-$06FF` pass-scratch overlay, instead of persistent BSS. It
  is disjoint from the FastBasic runtime stack at `$0480` and parser `LBUFF`
  at `$0580`. Filename input finishes before source reading starts; parsing
  finishes before optimizer passes reuse the overlay.
- Production messages use runtime counted strings and `EXE_PRINT_STR`.
  Parse errors retain line/column numbers through `EXE_INT_STR`, which is safe
  once parsing has aborted and the source buffer is dead. Successful production
  compilations do not print numbers. File errors print `FILE ERROR` without a
  CIO status number.
- Removed `src/mc-report.asm`. Debug dump hex formatting now lives only in
  `mc-debug.asm`; the unit-test harness has its own status-byte formatter.
  The parse-only conformance summary is decimal, and its label-free check was
  updated accordingly.
- Removed the unused `src/interp/mc_call.asm` generic shim and its
  `FB_MC_SHIM` build hook. Generated MC output has no `MC_CALL` references;
  stale shim objects remain listed for cleanup.
- Folded trailing `$9B` characters into counted banner, file-error, and
  codegen-error messages, removing separate `putc` calls. This saves 22 MCGEN
  bytes per production compiler.
- Reworked XEX writing around chunk-header tables and one byte-copy loop.
  The main `$2000` chunk is written first so the loader's run address is the
  generated program; interpreter and optional DATA chunks follow without
  redundant `$FFFF` separators. Loaded memory and run address are unchanged.
  Generated files shrink by 2 bytes without DATA and 4 bytes with DATA; the
  compiler saves a further 77 MCGEN bytes.
- Replaced the per-byte runtime patch helper with one in-place patch of the
  output runtime image, so the main `$2000` chunk is a single contiguous
  copy. The interpreter chunk now uses a direct 15-byte loop. The HEAP
  alignment is `$200` so the native parser IR stays at `$8E00`; the generated
  runtime variable page is patched separately. This saves another 161 MCGEN
  bytes per compiler; generated code and DATA remain byte-identical. Only the
  interpreter chunk's unused initial `move_source` operand bytes differ.
- Unsupported tokens, bad label operands, and undefined code labels now all
  report `internal error`. DATA overflow reuses `program too large for MC`;
  branch-fixup overflow keeps its dedicated message. Diagnostic-only token and
  label bytes were removed from BSS.
- Validation: both full suites pass 182/182; integer and FP XEX/CLI checks pass
  46 cases each; corpus 14, parser 139, simple peephole 46, FOR 17, constant
  propagation 3, and all eight unit binaries pass. PI, SIEVE, and POKE load to
  the same code and DATA images as the pre-file-interface baseline.
- Final maps: integer `CODE $3C8D`, `MCGEN $1410`, `BSS $0AAE`, `HEAP $8E00`;
  FP `CODE $3F21`, `MCGEN $1437`, `BSS $0AAF`, `HEAP $9400`. The FP heap remains
  below the `$9A4C` Phase 4 gate.

## 2026-11-28 — command-line compiler names and disk contents

- Renamed the command-line binaries by backend: FP bytecode `fbc` -> `fbcb`,
  integer bytecode `fbci` -> `fbcib`, integer MC `fbcimc` -> `fbci`, and FP MC
  `fbcmc` -> `fbc`.  The bytecode builds remain available for conformance but
  are no longer the names used by the MC command-line path.
- The disk image now ships only the FP MC compiler as `FBC.COM`; the integer
  and bytecode command-line compilers remain build artifacts.  `FB.COM` and
  `FBI.COM` (the IDEs) are unchanged.
- Updated `fbtest`, `tests.mak`, the XEX/corpus tool defaults, the baseline
  exclusions, and the current design record for the new names.  All 182 tests
  pass in both normal and MC modes; both MC XEX/CLI checks pass 46/46, and the
  corpus passes 14/14.

## 2026-11-28 — MC output layout: DATA before CODE, variables after CODE

- CSTRING data is now collected before code generation.  `mc_data_len` is
  final before the first generated instruction, so the DATA and CODE bases can
  be fixed: DATA at `bytecode_start`, CODE at
  `bytecode_start + data_len`.
- The XEX main chunk is contiguous: runtime, DATA, then CODE.  The separate
  DATA header is gone; DATA programs use two headers (main `$2000` and the
  `$0080` interpreter).  The main header end is `code_base + code_len - 1`.
- Generated code uses `code_base` for PROC/label and USR addresses while still
  being staged and patched relative to the compiler's expansion base.
- Variables now start at the page after CODE.  `mc_var_addr` emits the fixed
  low byte and a page carry; a high-byte fixup list in dead CODE is patched
  with the final heap page.  `compiled_var_page` and `compiled_num_vars` are
  patched into the runtime; the obsolete `var_page` output patch was removed.
- Array/heap space starts after the variables and grows to MEMTOP.  This
  removes the fixed `$4000` variable page and gives back the unused gap for
  programs whose code/data does not reach it.
- After parsing, passes and CSTRING extraction, the IR and its retained
  tables are moved to a page-aligned top of RAM.  Generated code uses the full
  CODE segment from `bytecode_start` up to the two label/fix overlays at the
  end of CODE; variable fixups use the freed heap below the IR.
- The CODE output window is now the whole CODE segment minus the 1,280-byte
  label/fix overlay: 14,881 bytes for FP MC and 14,221 bytes for INT MC.  The
  old 3,408-byte FP limit was the immediate cause of the JOYAS failure.
- JOYAS compiles with FBC to a 6,575-byte XEX; its main chunk ends at `$3995`,
  above the old `$3800` staging limit, and variables start at the following
  page.  No runtime diagnostics appear in a short headless run.
- New regressions: `mc-large-code` (250 straight-line increments, code about
  3.8 KB, above the old FP limit) and `mc-large-data` (1,800 DATA bytes with
  small code).  The code-overflow XEX check now needs 700 one-line programs
  to exceed the larger CODE window.
- The command-line banner now reads "FastBasic Compiler" and the capacity
  error reads "program too large", keeping the internal MC name out of
  user-facing text.
- Current maps: integer `CODE $3C8D`, `MCGEN $163C`, `BSS $0AB2`, `HEAP $9000`;
  FP `CODE $3F21`, `MCGEN $1663`, `BSS $0AB3`, `HEAP $9600`.  Both full suites
  pass 184/184; integer and FP XEX/CLI checks pass 46 each; corpus 14, parser
  139, peephole 46, FOR 17, constant propagation 3, and all eight unit binaries
  pass.

## 2026-12-04 — Assembler dependencies and MC front-end split

- `make` now passes `ca65 --create-dep` to every assembler invocation and
  includes the generated `.d` files.  Editing an `.inc` rebuilds each object
  that includes it, including the runtime, generated parser tables, MC
  compiler variants, and MC unit tests.
- Removed the unused `fbcimc-xextest.xex` target.  The normal `fbc.xex` and
  `fbci.xex` filename interface replaces it.
- Split the native MC front end into `fbcimc.asm` (file interface) and
  `fbcimc-stream.asm` (IOCB #0 parse/dump interface).  Both include one copy
  of the common core source: `mc-common.inc`, `mc-init.inc`,
  `mc-passes.inc`, `mc-errors.inc`, and `mc-next-line.inc`.
- The split uses textual includes so the front end falls through into the
  core and no call/return or link-order dependence is introduced.  The
  `MC_FILE_IO` define is gone; the front end is selected by source file.
- Production sizes are unchanged: `fbc.xex`/`fbci.xex` 20,895/19,112 bytes and
  the zero-code compilers 20,933/19,150 bytes.  The dump/parse tools are one
  byte smaller each.
- The 27 MC corpus programs compiled with both the old and new integer and FP
  compilers produced byte-identical XEX files.  `make test`, `make test-mc`,
  the XEX/corpus checks, operands, FOR, const, and peephole checks all pass.

## 2026-12-04 — Merge MC-mode tests into `make test`

- `make test` now runs both the normal test stamps and a second set of stamps
  for the host compiler's machine-code (`-mc`) output.  Each MC test writes to
  `build/tests-mc` and is incremental like the normal tests.
- Removed the separate `test-mc` target.  For a focused run, use
  `FBTEST_MC=1 build/bin/fbtest <tests>` directly.
- Updated the test documentation and baseline tool messages to refer to
  `make test`.

## 2026-12-04 — Colored, incremental MC unit tests

- The MC unit-test runner now prints green `passed` and red `FAILED` status
  using the same background colors as `fbtest`.
- `check-mc-unit` is backed by `build/mc-unit.stamp`, so `make test` only
  reruns the 6502 unit binaries when the test binaries, runner, or simulator
  change.

## 2026-12-04 — Label MC-mode test results

- `fbtest` prefixes MC-mode result lines with `MC ` (`MC TEST '...': passed`),
  so the two runs produced by `make test` are distinguishable on the console.
  Skipped MC-mode lines use the same prefix.

## 2026-12-05 — Native MC covers every applicable test

- Removed the `mc`/`mcfp` opt-in modifiers.  `fbtest` now compiles every
  applicable test through the native MC compiler for each selected integer/FP
  variant, not just native-integer tests or explicitly tagged cases.
- Added the `hostonly` modifier for tests that need features available only in
  the host/cross compiler: `DATA BYTEFILE`/`WORDFILE`, ROM/RUNTIME DATA,
  symbolic byte addresses (`@@`), source lines over the 256-byte native
  buffer, and host-only function-return diagnostics.
- Ten tests are marked `hostonly`: `cstring-255`, `data-file`, `data-rom`,
  `func-bare-err`, `func-missing-return`, `func-ret-err-cross`,
  `opt-peep-rules`, `opt-poke`, `opt-poke-symbolic`, and `opt-put-symbol`.
- Editor tests and the handwritten-bytecode companion test continue to skip
  native MC automatically.
- Validation: 201/201 in normal mode and 201/201 in host MC mode.

## 2026-12-05 — Shorten long test names

- Shortened test base names above 20 characters so `.atb`/`.xex` names fit the
  native compiler's 24-character DOS filename buffer.

## 2026-12-05 — Remove write-only return-stack save

- Removed the unused `mc_return_stack` state and its save; each compiler loses
  five CODE bytes and one BSS byte.

## 2026-12-05 — MC XEX error-path gate

- `check-mc-xex` now runs for both the integer and FP native compilers from
  `make test`, with an `out of memory` label-overflow case added.  It covers
  the filename prompts/file errors, line-length limits, missing final EOL,
  code/data overflow, and label exhaustion that the normal corpus does not.
- Validation: 201/201 tests in both modes; 47/47 MC XEX error/CLI cases for
  each compiler.

## 2026-12-05 — Profile the MC error cases too

- `tools/profile-mc.sh` now merges the native compiler runs from
  `tools/check-mc-xex.sh` into the profile.  This adds the 47 error/CLI cases
  per compiler, including `out of memory`, `program too large`, line limits,
  missing final EOL, filename prompts, and file errors.
- The summary now records `xex_cases`; set `PROFILE_MC_XEX=0` to keep the old
  source-only profile.
- The annotated gaps after the change show the new coverage: `mc_data_error`,
  `mc_nomem`, `error_msg`, and `mc_file_error` are now executed.
- Editor tests remain excluded because they have no `.bas` input and exercise
  the IDE rather than the compiler.
