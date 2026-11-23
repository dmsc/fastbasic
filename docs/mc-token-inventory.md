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
are skipped.  At the time of writing: 128 programs pass.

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
| COMP_0 | src/interp/comp0.asm |  | no | no |  | jsr EXE_x (Stage 3); inline (Stage 5) |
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
