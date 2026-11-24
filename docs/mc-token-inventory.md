# MC token and runtime inventory

Reference: `MC-CODEGEN-PLAN.md`, `MC-CODEGEN-CHECKLIST.md`
Generated from commit `4520295b2b3339acb35262668c0eab1c4c3998ef`.

This document is the Stage 0 inventory for machine-code output.  The operand
column is the single source of truth used by `-mc-check`; the table itself
lives in `src/compiler/mc-tokens.cc`.

## Verification

`make check-mc-operands` compiles the test and sample corpus in check-only
mode (`fastbasic -mc-check`) and verifies that every token in the IR is
followed by exactly the operands listed below.  Expected compile-error tests
are skipped.  At the time of writing: 254 programs pass.

## Operand kinds

| Kind | Meaning |
|:-----|:--------|
| `w` | 16-bit value or word symbol/label (cross compiler) |
| `b` | 8-bit value or byte symbol (cross compiler) |
| `v` | variable number (`varn`) |
| `s` | constant string (length byte + data) |
| `f` | floating-point constant, 6 bytes |
| `l` | control-flow label (word symbol) |
| (empty) | no operands |

Notes:

- Symbol operands (`&SYMBOL`, `@@SYMBOL`, `ADR()` labels) only occur in the
  cross compiler.  The native compiler resolves constants itself and only
  emits numbers.
- `TOK_NUM` may be followed by a word symbol (`ADR(x)`); `TOK_BYTE` may be
  followed by a zero-page symbol (`IOERROR`).
- `TOKEN_IMMEDIATES` are not operands of the preceding token: e.g. the byte
  after `TOK_BYTE` is its operand, while `TOKEN_CLOSE` in
  `{ TOK_BYTE, 6, TOK_CLOSE }` is a separate token.
- Data blocks are entered by a non-PROC label; bytes in those blocks are data,
  not operands.  The verifier and the MC emitter both track this.

## Token table

| Token | Routine | Operands | Reads cptr | HW stack | Special | Plan |
|:------|:--------|:---------|:-----------|:---------|:--------|:-----|
| 0 | src/interp/comp0.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| 1 | src/interp/comp0.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| ABS | src/interp/absneg.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| ADD | src/interp/addsub.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| ADD_VAR | src/interp/varadd.asm | v | yes | no |  | inline template (Stage 4.1) |
| BGET | src/interp/a800/bgetput.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| BIT_AND | src/interp/bitand.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| BIT_EXOR | src/interp/bitexor.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| BIT_OR | src/interp/bitor.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| BPUT | src/interp/a800/bgetput.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| BYTE | src/interp/const.asm | b | yes | no |  | inline template (Stage 3) |
| BYTE_PEEK | src/interp/peekb.asm | b | yes | no |  | inline template (Stage 4.2) |
| BYTE_POKE | src/interp/const_poke.asm | b | yes | no |  | inline template (Stage 4.2) |
| BYTE_PUT | src/interp/putbyte.asm | b | yes | no |  | inline template (Stage 4.2) |
| CALL | src/interp/jump.asm | l | yes | yes | control flow | inline template (Stage 3) |
| CAT_STR | src/interp/copystr.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| CHR | src/interp/chr.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| CJUMP | src/interp/jump.asm | l | yes | no |  | inline template (Stage 3) |
| CLOSE | src/interp/a800/graphics.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| CMP_STR | src/interp/cmpstr.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| CNJUMP | src/interp/jump.asm | l | yes | no |  | inline template (Stage 3) |
| CNRET | src/interp/return.asm |  | pop | yes | control flow | jsr EXE_x (Stage 3); inline (Stage 5) |
| COMP_0 | src/interp/comp0.asm |  | no | no |  | inline template (MC) |
| COPY_STR | src/interp/copystr.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| CRET | src/interp/return.asm |  | pop | yes | control flow | jsr EXE_x (Stage 3); inline (Stage 5) |
| CSTRING | src/interp/const.asm | s | yes | no |  | inline template (Stage 3) |
| DEC | src/interp/dec.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| DECVAR | src/interp/dec.asm | v | yes | no |  | inline template (Stage 4.1) |
| DIM | src/interp/varstore.asm | v | yes | no |  | inline template (Stage 4.1) |
| DIV | src/interp/div.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| DPEEK | src/interp/dpeek.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| DPOKE | src/interp/dpoke.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| DRAWTO | src/interp/a5200/drawto.asm,src/interp/a800/graphics.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| END | src/interpreter.asm |  | no | yes | restores SP, exits | jmp EXE_END (Stage 3) |
| EQ | src/interp/for.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| EQ_BYTE | src/interp/for.asm | b | yes | no |  | inline template (Stage 4.2) |
| FLOAT | src/interp/atarifp/fp_const.asm | f | yes | no |  | inline template (Stage 4.5) |
| FOR | src/interp/for.asm |  | no | no | FOR stack state | inline template (Stage 4.3) |
| FOR_EXIT | src/interp/for_exit.asm |  | no | no | FOR stack state | inline template (Stage 4.3) |
| FOR_NEXT | src/interp/for.asm |  | no | no | FOR stack state | inline template (Stage 4.3) |
| FP_ABS | src/interp/atarifp/fp_abs.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_ADD | src/interp/atarifp/fp_const.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_ATN | src/interp/atarifp/fp_atn.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_CMP | src/interp/atarifp/fp_cmp.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_COS | src/interp/atarifp/fp_sincos.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_DIV | src/interp/atarifp/fp_div.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_EXP | src/interp/atarifp/fp_exp.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_EXP10 | src/interp/atarifp/fp_exp10.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_INT | src/interp/atarifp/fp_int.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_IPOW | src/interp/atarifp/fp_ipow.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_LOAD | src/interp/atarifp/fp_load.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_LOG | src/interp/atarifp/fp_log.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_LOG10 | src/interp/atarifp/fp_log10.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_MUL | src/interp/atarifp/fp_mul.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_NEG | src/interp/atarifp/fp_abs.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_RND | src/interp/atarifp/fp_rnd.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_SGN | src/interp/atarifp/fp_sgn.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_SIN | src/interp/atarifp/fp_sincos.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_SQRT | src/interp/atarifp/fp_sqrt.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_STORE | src/interp/atarifp/fp_store.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_STR | src/interp/atarifp/fp_str.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_SUB | src/interp/atarifp/fp_sub.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_TIME | src/interp/atarifp/fp_time.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| FP_VAL | src/interp/atarifp/fp_val.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| GET | src/interp/a800/graphics.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| GETKEY | src/interp/a5200/getkey.asm,src/interp/a800/getkey.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| GRAPHICS | src/interp/a5200/graphics.asm,src/interp/a800/graphics.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| GT | src/interp/for.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| INC | src/interp/inc.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| INCVAR | src/interp/inc.asm | v | yes | no |  | inline template (Stage 4.1) |
| INPUT_STR | src/interp/a5200/input.asm,src/interp/a800/input.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| INT_FP | src/interp/atarifp/fp_intfp.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| INT_STR | src/interp/a5200/str.asm,src/interp/a800/str.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| IOCHN | src/interp/a800/iochn.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| JUMP | src/interp/jump.asm | l | yes | no |  | inline template (Stage 3) |
| L_AND | src/interp/land.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| L_NOT | src/interp/lnot.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| LOCATE | src/interp/a5200/locate.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| L_OR | src/interp/lor.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| LT | src/interp/for.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| MOD | src/interp/div.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| MOVE | src/interp/move.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| MSET | src/interp/mset.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| MUL | src/interp/mul.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| MUL6 | src/interp/atarifp/mul6.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| NEG | src/interp/absneg.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| NEQ | src/interp/for.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| NMOVE | src/interp/nmove.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| NUM | src/interp/const.asm | w | yes | no |  | inline template (Stage 3) |
| NUM_POKE | src/interp/const_poke.asm | w | yes | no |  | inline template (Stage 4.2) |
| PAUSE | src/interp/atari/pause.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| PEEK | src/interp/peek.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| PLOT | src/interp/a5200/drawto.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| PMGRAPHICS | src/interp/atari/pmgraphics.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| POKE | src/interp/poke.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| POP | src/interp/pop.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| POP_SADDR | src/interp/saddr.asm |  | no | yes | unbalanced pair | inline template (Stage 3, shim forbidden) |
| POSITION | src/interp/atari/position.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| PRINT_RTAB | src/interp/atari/print_tab.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| PRINT_STR | src/interp/print_str.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| PRINT_TAB | src/interp/atari/print_tab.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| PUSH | src/interp/push.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| PUSH_0 | src/interp/comp0.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| PUSH_1 | src/interp/comp0.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| PUSH_BYTE | src/interp/const.asm | b | yes | no |  | inline template (Stage 3) |
| PUSH_NUM | src/interp/const.asm | w | yes | no |  | inline template (Stage 3) |
| PUSH_SADDR | src/interp/saddr.asm |  | no | yes | unbalanced pair | inline template (Stage 3, shim forbidden) |
| PUSH_VAR_LOAD | src/interp/dpeek.asm | v | yes | no |  | inline template (Stage 4.1) |
| PUT | src/interp/put.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| RAND | src/interp/atari/rand.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| RET | src/interp/return.asm |  | pop | yes | control flow | jsr EXE_x (Stage 3); inline (Stage 5) |
| SADDR | src/interp/saddr.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| SGN | src/interp/sgn.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| SHL8 | src/interp/shl8.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| STR_IDX | src/interp/strindex.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| SUB | src/interp/addsub.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| TIME | src/interp/atari/time.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| USHL | src/interp/ushl.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| USR_ADDR | src/interp/usr.asm |  | jsr next | yes | USR continuation/params | template (Stage 3, shim forbidden) |
| USR_CALL | src/interp/usr.asm |  | no | yes | USR continuation/params | template (Stage 3, shim forbidden) |
| USR_PARAM | src/interp/usr.asm |  | no | yes | USR continuation/params | template (Stage 3, shim forbidden) |
| VAL | src/interp/a5200/val.asm,src/interp/a800/val.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
| VAR_ADDR | src/interp/varaddr.asm | v | yes | no |  | inline template (Stage 4.1) |
| VAR_LOAD | src/interp/dpeek.asm | v | yes | no |  | inline template (Stage 4.1) |
| VAR_SADDR | src/interp/saddr.asm | v | yes | no |  | inline template (Stage 4.1) |
| VAR_STORE | src/interp/varstore.asm | v | yes | no |  | inline template (Stage 4.1) |
| VAR_STORE_0 | src/interp/varstore.asm | v | yes | no |  | inline template (Stage 4.1) |
| XIO | src/interp/a800/xio.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |

## Runtime exit-style inventory

Every runtime routine ends through one of these paths:

| Path | Meaning in MC | Files (count) |
|:-----|:--------------|:--------------|
| `jmp next_instruction` | `ldy sptr; rts` (interim) or `NEXT` macro (final) | most runtime files |
| `jmp next_ins_incsp` | `inc sptr; ldy sptr; rts` / `NEXT_INCSP` | addsub, bitand, bitexor, bitor, div (2), for (2), for_exit, land, lor, mul, pop, position |
| `jmp next_ins_incsp_2` | two pops | move, mset, nmove, strindex (defined in for_exit.asm) |
| `jsr next_instruction` | **not compatible with the trampoline**; needs a template | `usr.asm` only (`EXE_USR_ADDR`) |
| fall-through | follows the next routine's exit | `interpreter.asm` start/`interpreter_run`, plus internal fall-throughs such as `EXE_PUSH_NUM` -> `EXE_NUM` |
| other | exits the program or returns through a non-dispatch path | `EXE_END` (`txs; rts`), `EXE_RET`/`CRET`/`CNRET` (`rts` in MC templates) |

### Special cases

- `usr.asm`: `EXE_USR_ADDR` uses `jsr next_instruction` to push a return
  address before the arguments.  MC uses dedicated `USR_ADDR`/`USR_PARAM`/
  `USR_CALL` templates and a ZP `usr_vec`; the shim is forbidden for all
  three.
- `for.asm`: `FOR`/`FOR_NEXT` keep the step, limit and variable address on
  the integer stack and use `next_ins_incsp`; the MC implementations must
  preserve the same stack layout.
- `comp0.asm`, `for.asm`, `jump.asm`, `return.asm`: mid-routine `jmp
  next_instruction`/`next_ins_incsp` are normal and work with both the interim
  trampoline and the final macro.
- `clearmem.asm`: `err_nomem` is a bytecode-only path (`interpreter_jump_ax`
  and a `TOK_*` snippet).  MC replaces it with a native print string.
- `interpreter.asm`: the ZP interpreter loop, `sptr` self-modification and the
  manual `TOK_END`/`JUMPTAB` entry are not present in the MC build.
- `jump.asm`: `interpreter_jump_fixup` is only patched by the IDE BREAK
  handler; standalone MC programs do not use it.

## Current MC state (post-gate cleanup)

### MC-reachable token routines

Only tokens **without** an inline template are emitted as `jsr EXE_x` (or the
shim, disabled).  Across the generated MC corpus the reachable set is:

`ABS, BGET, BPUT, CAT_STR, CHR, CLOSE, CMP_STR, COMP_0, COPY_STR, DIV,
DRAWTO, FOR, FOR_NEXT, FP_ABS, FP_ADD, FP_ATN, FP_CMP, FP_COS, FP_DIV,
FP_EXP, FP_EXP10, FP_INT, FP_IPOW, FP_LOAD, FP_LOG, FP_LOG10, FP_MUL, FP_NEG,
FP_RND, FP_SGN, FP_SIN, FP_SQRT, FP_STORE, FP_STR, FP_SUB, FP_TIME, FP_VAL,
GET, GETKEY, GRAPHICS, INPUT_STR, INT_FP, INT_STR, IOCHN, MOD, MOVE, MSET,
MUL, MUL6, NMOVE, PAUSE, PMGRAPHICS, POSITION, PRINT_RTAB, PRINT_STR,
PRINT_TAB, PUT, RAND, SGN, STR_IDX, TIME, VAL, XIO`, plus `END` (manual
`EXE_END`).

Internal token labels that are reachable only through other routines:
`EXE_0`/`EXE_1` (from `EXE_COMP_0`), `EXE_LT`/`EXE_GT` (from
`EXE_FOR_NEXT`), and `EXE_PUSH_*`/`EXE_NUM`/`EXE_BYTE` fall-throughs (not
linked in MC because `const.asm` is excluded).

### Invalid token entry points

`deftoken` under `FB_MC` does **not** export `EXE_<name>`: the token is
handled by an inline template or a special emitter case, and an accidental
`jsr EXE_<name>` must fail at link time.  `deftoken_mc` is the variant that
exports the entry point for tokens without a template.  In the bytecode build
both macros expand to the original definition (byte-identical output).

`tools/check-mc-tokens.sh` (also `make check-mc-tokens`) compares the
`deftoken`/`deftoken_mc` marking against the template table and special
cases in `src/compiler/mcode.cc`.  Current result: 92 templated tokens, all
markings consistent.

Twenty-eight of those templates are emitter-only fused or marker tokens
created by the MC peephole: `FOR_VAR`, `ADD_CONST`, `ADD_VAR_PEEK`,
`ADD_VAR_DPEEK`, `ADD_VAR_INC`, `ADD_VAR_DEC`, `ADD_VAR_SADDR`,
`ADD_VAR_STORE`, `SUB_VAR`, `SUB_VAR_STORE`, `COMP_0_BYTE`, `CMP_GT_W`,
`CMP_LT_W`, `CMP_GT_V`, `CMP_LT_V`, `BRANCH_NV0`, `BRANCH_NV1`, `CJUMP_Z`,
`CJUMP_NZ`, `CJUMP_BYTE_Z`, `CJUMP_BYTE_NZ`, `CJUMP_EQ_BYTE`,
`CJUMP_NE_BYTE`, `CJUMP_EQ_V`, `CJUMP_NE_V`, `CRET_Z`, `CNRET_Z`, and
`VAR_USED`.  They have no runtime routine and no `deftoken` line; the
peephole only creates them for `-mc` output.  `VAR_USED` is a no-code
liveness marker and `FOR_VAR` marks a FOR loop over a direct variable.

Files whose tokens are all MC-invalid and which export no other needed
symbol are removed from the MC source lists (`MC_EXCLUDE_AS_SRC`):
`addsub, bitand, bitexor, bitor, const, const_poke, dec, dpeek, dpoke, inc,
land, lnot, lor, peek, peekb, poke, pop, push, putbyte, return, shl8, ushl,
varadd, varstore`.  `for_exit` (exports `next_ins_incsp_2`), `jump`
(`EXE_END`), `saddr` (`saddr`), `usr` (`usr_vec`) and `varaddr`
(`var_page`/`get_op_var`) stay.

Effect on the MC archives: `fastbasic-mc-int.lib` 491,478 -> 473,433 bytes;
`fastbasic-mc-fp.lib` 1,161,587 -> 1,144,384 bytes.  The linked programs were
already excluding most of these objects; the archive is now smaller too.

### Y-register handling

The MC macros are:

```asm
NEXT          rts                          ; Y is already sptr
NEXT_LDY      ldy sptr / rts               ; routine clobbered Y
NEXT_INCSP    inc sptr / ldy sptr / rts    ; always reloads
```

`NEXT` is used only where **every** entry path leaves `Y == sptr`.  Converted
routines (no Y writes, or calls that preserve Y):

| File | Routine(s) | Why |
|:-----|:-----------|:----|
| `interp/absneg.asm` | `EXE_ABS`/`EXE_NEG` | `neg_AX` preserves Y |
| `interp/chr.asm` | `EXE_CHR` | no Y use |
| `interp/sgn.asm` | `EXE_SGN` | no Y use |
| `interp/put.asm` | `EXE_PUT` | `putc` preserves Y |
| `interp/peek.asm` | `EXE_PEEK` | no Y use (template; excluded) |
| `interp/shl8.asm` | `EXE_SHL8` | no Y use (template; excluded) |
| `interp/lnot.asm` | `EXE_L_NOT` | no Y use (template; excluded) |
| `interp/atari/time.asm` | `EXE_TIME` | no Y use |
| `interp/a800/iochn.asm` | `EXE_IOCHN` | `IOCHN_16` does not use Y |
| `interp/atarifp/fp_abs.asm` | `EXE_FP_ABS`/`EXE_FP_NEG` | no Y use |
| `interp/saddr.asm` | `EXE_PUSH_SADDR` | no Y use (template) |

Routines that must reload include all `NEXT_INCSP` users, `EXE_0`/`EXE_1`
(shared with `COMP_0`/`PUSH_*`), `EXE_LT`/`EXE_GT` (used by `FOR_NEXT`),
`EXE_CMP_STR` (jumps to `pushXX_set0`), `EXE_SADDR` (fall-through from
`EXE_VAR_SADDR`), and routines using Y as an index/loop counter or calling
I/O/FP helpers.  The bytecode build is unchanged: both macros expand to
`jmp next_instruction`.

### PROC call arguments

The MC whole-program pass in `src/compiler/peephole.cc` removes the caller's
last argument `PUSH` and the callee's first `POP` for PROCs with parameters.
The last argument stays in `AX` across `jsr`/`jmp`; the callee's first
`VAR_STORE` stores it directly.
The first `POP` after a PROC label is always the last parameter (the prologue
is emitted in reverse), and `TOK_POP` is emitted only by the PROC parameter
rule.  Zero-parameter PROCs are skipped; `TOK_JUMP` tail calls are included.
