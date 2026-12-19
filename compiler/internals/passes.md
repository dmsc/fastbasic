# MC compiler passes

The machine-code (MC) compilers share one front end, one intermediate
representation, and one set of optimization rules.  There are two back ends:

- the host compiler (`fastbasic`, MC by default), which writes CA65 assembly
  and then uses the normal assembler/linker pipeline; `-bc` selects bytecode;
- the Atari-hosted compiler (`FBC.COM` and `FBCI.COM`), which emits the final
  6502 bytes directly and writes the XEX file.

The IDE (`FB.COM`/`FBI.COM`) remains a bytecode compiler.

## Pipeline

Both back ends use the same stages:

1. **Parse** the source with the generated syntax tables.  The parser writes
   MC tokens and their operands to the IR and ends the stream with `TOK_END`.
2. **Propagate constants** through the MC token stream.
3. **Run the peephole rules**.  The rule set is the same one used to generate
   the native rule tables.
4. **Run the whole-program passes**: SADDR-save removal, FOR loop rewriting,
   and label cleanup.
5. **Extract data** (`DATA` and `CSTRING`) and compute the output layout.
6. **Generate code**.
7. **Link or write the output**: the host path runs CA65/LD65; the native path
   writes the runtime image and generated code directly as XEX chunks.

The host compiler also removes the final argument push of a PROC call when the
callee immediately pops it.  The native compiler keeps the generic sequence.

## Pass order

The host compiler in `src/compiler/peephole.cc` (`do_peephole`) runs:

1. `mc_propagate_constants`
2. `expand-push`
3. `expand-number`
4. repeat until no rule changes anything:
   - `remove_unused_labels`
   - `mc-pre`
   - `label-target`
   - `iochn`
   - `main`
5. `print-char`
6. `shorten-number`
7. `fold-push`
8. `fold-saddr`
9. `remove_saddr_saves`
10. `mc_rewrite_for_loops`
11. `remove_proc_call_args`

Steps 1 to 9 are the `peephole` object plus the constant propagation before
it; steps 10 and 11 are separate whole-program passes.  The `-n` option
implies `-bc`, so none of this runs with the optimizer disabled.

The native compiler in `src/mc-passes.inc` and `src/mc-fbc.asm` runs:

1. `mc_reloc_copy`
2. `mc_convert_labels`
3. `mc_add_local_labels`
4. `mc_sort_label_order`
5. `mc_move_ir_to_top`
6. `mc_extract_data`
7. `mc_patch_data`
8. `mc_move_ir_to_data_end`
9. `mc_const_prop`
10. `mc_peep_run`
11. `mc_remove_saddr_saves`
12. `mc_for_rewrite`
13. `mc_rebuild_refs`
14. `mc_remove_unused_labels`
15. `mc_extract_cstrings`
16. `mc_gen_code` (pass 1)
17. `mc_finish_layout`
18. `mc_gen_code` (pass 2)
19. `mc_write_xex`

The data steps are part of the shared pass pipeline, so the streaming parse
and dump tools run them too.  Steps 9, 11 and 12 are built only when
`MC_RUN_PASSES` is defined; the `fbcimc-dump` tool build leaves them out.
Unlike the host, the native compiler does not remove unused labels
inside the peephole loop: `mc_peep_run` repeats the `mc-pre`, `label-target`,
`iochn` and `main` phases until they stop changing, and unused labels are
removed once, after the FOR rewrite.  DATA is extracted before the FOR
pass because FOR rewrites can move DATA blocks, and because NUM operands still
contain absolute IR addresses at that point.

## Constant propagation

The MC constant-propagation pass replaces plain variable reads with
constants.  It scans the linear prefix before the first control-flow
barrier and keeps one state per variable:

- no write yet;
- read-only, which folds to the initial zero;
- one constant store before the barrier;
- bad, for any other use.

Reads before a write, multiple or non-constant writes, writes after a
barrier, and address/other varn uses make a variable ineligible.  Reads
after the single store remain eligible.  The native compiler keeps the
state, low value and high value tables in the 768-byte `$0400` pass
scratch and supports the full variable map (up to 256 slots).
The host compiler follows the same rules and prints a warning when it
folds a read-only variable.

## IR representation

The IR is a byte stream.  Each item is one of:

- `IR_TOKEN` (`1`): a token byte followed by its operands;
- `IR_LABEL` (`128`): a zero-length label target at the current offset;
- `IR_END` (`0`): end of the stream.

Operand widths come from the table in `src/compiler/mc-tokens.cc`:

| Pattern | Operands |
|:--|:--|
| `b` | one byte |
| `v` | one variable ID |
| `w` | one word |
| `l` | one word label number |
| `f` | six-byte floating-point constant |
| `s` | one length byte followed by that many bytes |
| `vv` | two variable IDs |
| `vl` | variable ID + word |
| `wl` | word + label word |
| `vvvl` | three variable IDs + label word |
| `vvwl` | two variable IDs + word + label word |

`TOK_DATA` is followed by a word length and then opaque bytes.  A length of
`$FFFF` is a code marker and has no payload.  `TOK_CSTRING` is a normal token
with an `s` operand.  The walker advances over data and strings without
interpreting their bytes as tokens.

## Token spaces

- `0..127`: parser tokens, exactly the syntax word-list IDs.  `TOK_END` is 0.
- `128..191`: internal MC tokens.  They are listed in
  `mc_internal_token_names()` and never appear in a `.syn` file.
- `192..255`: peephole matcher, guard, and replacement opcodes.

The host generates `mc-tokens.asm`, `mc-tokens.def`, `mc-tok-class`, and the
layout tables from the target syntax and the operand table.  The native
compiler links the generated tables into `MCTOK` and `MCTPL`.

## Labels, DATA, and variables

The parser records label targets and references as absolute addresses.  Label
conversion turns that list into compact target and reference tables:

- a target slot is `{IR offset low, IR offset high, kind}`;
- a reference slot is `{patch offset low, patch offset high, label number}`;
- kind 0 is a defined target and `$FE` marks an unused target; `mc_rebuild_refs`
  sets bit 7 on referenced targets and `mc_remove_unused_labels` clears it.

Local labels introduced by FOR/IF rewriting are added before the peephole
pass.  The reference table is rebuilt from the IR after peephole, so moving or
dropping a label operand is a normal token rewrite.

Label cleanup does not distinguish code and DATA labels: every unreferenced
label is dropped, matching the host compiler.  DATA addresses are patched
before label cleanup, so the target slot is not needed after that point.

Variables are numbered by the parser.  The address of variable `id` is
`heap_base + 2*id`; no variable type table is needed during code generation.
The native compiler patches the final variable page and variable count into
the runtime before writing the XEX.

DATA and CSTRING blocks are copied out of the IR into the output buffer.  The
DATA relocation list is kept in the low scratch area.  Generated code refers
to DATA with relocated addresses; CSTRINGs use the normal string pointer form.

## Native memory layout

The native compiler uses fixed linker segments and a page-aligned heap:

```text
$2000                 runtime image
MCTPL                 generated templates
MCGEN                 compiler driver and passes
BSS                   compiler state
CODE                  generated-code staging area
HEAP                  IR, tables, and parser heap
```

After parsing, the IR is moved to a page-aligned top of RAM.  The freed area
between `CODE` and the IR becomes the contiguous DATA/CSTRING/code output
buffer.  The label code-offset table uses the two pages immediately below the
IR.  The final variable heap starts on the page after the generated code.

## Conformance

The host and native compilers share the token table, the peephole rules, the
FOR descriptors, and the code-generator definitions.  The conformance tools
compare the resulting token streams and IR:

- `make check-mc-operands`
- `make check-mc-tokens`
- `make check-mc-peep-simple`
- `make check-mc-for`
- `make check-mc-const`
- `make check-mc-xex`
- `make check-mc-corpus`
- `make check-mc-unit`

`make test` runs the normal and MC test suites, the MC unit tests, and the XEX
checks.
