# Atari-hosted MC compiler: design and implementation

Status: current design record.  Supersedes the earlier `pid`/translation and
line-buffer design.  Implementation tracking: `MC-ATARI-PLAN.md`.

Goal: the Atari-hosted command-line compilers (`fbc.xex`, `fbci.xex`) compile
BASIC to native 6502 code and write standalone MC XEX files using the same IR,
peephole rules and MC templates as the cross compiler.  The IDE
(`fb.xex`/`fbi.xex`) remains bytecode permanently.  At the end of the project
the command-line compilers are MC-only; bytecode compilation remains available
from the IDE.

Non-goals for the first version:

- MC in the IDE;
- ROM/cartridge/5200 output;
- an assembler or linker on the Atari;
- a typed IR;
- selective runtime linking in the native compiler.

---------------------------------------------------------------------------

## 1. Verified constraints

### 1.1 Token values and `FB_MC`

- `src/deftok.inc`: under `FB_MC`, `deftoken` emits nothing; `deftoken_mc`
  exports only `EXE_*`.
- `src/interpreter.asm`: under `FB_MC`, it does not define `TOK_END` and does
  not import `__JUMPTAB_RUN__`.
- `src/parse.asm` includes `basic.inc`, which does `.importzp TOK_*` for every
  syntax token and asserts `TOK_END = 0`.

Therefore an MC compiler link has no `TOK_*` definitions unless we supply them.
The MC compiler supplies its own token enum.  There is no translation table
from runtime token values.

### 1.2 The parser and the IR

- The parser emits a raw byte stream into `prog_ptr`; token bytes and operand
  bytes are indistinguishable without the token-layout table.
- `parser_alloc_init(AY)` sets the IR base (`prog_ptr`) and the side tables
  (`var_buf`, `label_buf`, `laddr_buf`, `mem_end`) from `AY`, adding one page
  for the initial IR area.
- `alloc_prog` / `alloc_area_8` move the side tables up as the IR grows.
- `laddr_buf` entries are 4 bytes:
  `{label number, type, address high, address low}`;
  type 0 = unresolved reference, 1 = resolved reference, 128 = definition.
  A reference entry stores the address of the operand to patch; a definition
  entry stores the target address in the byte stream.
- `var_count` is the heap size in 2-byte units.  Every word/string/array
  variable is 2 bytes; an FP variable is 6 bytes.  A variable's `ID` is its
  word offset from the heap base, so `address = heap_base + 2*ID` for all
  variable types.

### 1.3 Streaming input

The mini65 CIO implementation was checked:

- `GETCHR` (7) with a buffer and 16-bit length fills up to the requested
  length and does not stop at EOL.  `ICBLL/H` is updated to the number of bytes
  read.
- `GETREC` (5) stops at EOL; it is not suitable for a block reader.
- EOF returns status 136 with a partial byte count.
- IOCB #0 is the E: device and is already open.  `start` closes IOCBs 7..1 and
  sets `IOCHN = 0`, so reading and `putc` use the same channel.

### 1.4 `valid_span`

Experiment: removing the `c.linenum() != line` check from the host
`valid_span()` and running the full suite:

```text
make test      179/179
make test-mc   179/179
baseline       0 differences (568 files)
```

The temporary host change was reverted; the implementation now folds these
checks directly into `%e` matching (the separate `valid_span` helper is
removed).  The line check is not needed for the current rule set.  The `%e`
matcher keeps only:
- non-empty span;
- no label target inside the span;
- no `TOK_POKE`, `TOK_DPOKE`, `TOK_BYTE_POKE`, `TOK_NUM_POKE`, `TOK_PUT` or
  `TOK_END` inside the span.

### 1.5 MC rules that fire in MC mode

A scan of the int tests and samples with `-mc` found these `%L`, `%a` and `%e`
rules firing:

```text
main #26/27/28   POKE constant-address %e rules
main #54/55/57/58 CJUMP/CNJUMP + RET + label target
main #87         JUMP to the immediately following label
main #88/89/90   dead item after JUMP/RET/END (%a)
main #93         CSTRING + PRINT_STR + BYTE_PUT (%a)
main #95         FOR initialisation %e rule
```

Therefore the Atari walker must expose label targets as items, and `%e` must
work.  Neither requires a marker byte in the bytecode.

---------------------------------------------------------------------------

## 2. Architecture

```text
Cross compiler (reference):
  BASIC -> parser -> IR -> peephole/whole-program -> MC templates
        -> ca65/ld65 with fastbasic-mc-*.lib -> XEX
        (selective runtime: only referenced modules)

Atari MC compiler (fbci/fbc; bytecode compilers are fbcib/fbcb):
  IOCB#0 -> streaming reader -> parser (MC token enum) -> IR
        -> peephole/whole-program (in place)
        -> in-place IR-to-MC template expansion (gap buffer)
        -> label/variable/startup fixups
        -> XEX writer with the fixed full runtime
        (no assembler, no linker, no interpreter)
```

The cross compiler is the reference for behaviour and optimization.  The Atari
compiler reuses the parser, the rule definitions (generated), and the runtime
sources.

---------------------------------------------------------------------------

## 3. Token model

### 3.1 Token spaces

```text
0..N-1      parser tokens, exactly the syntax wordlist IDs
128..191    internal MC tokens (stable across int/FP)
192..255    matcher/action/replacement opcodes
```

- Parser token IDs come from the syntax `TOKENS` blocks; `TOK_END = 0`.
  int: 0..98 (99 tokens); FP: 0..125 (126 tokens).
- Internal tokens are the names returned by `mc_internal_token_names()` in
  `mc-tokens.cc`; they appear in no `.syn` file.  The list is stable and
  currently has 31 entries (IDs 128..158), including `FOR_VAR`, `CMP_GT_W`,
  `CMP_LT_V`, `CJUMP_Z`, `CJUMP_EQ_BYTE`, `ADD_VAR_STORE`, `SUB_VAR`,
  `VAR_USED`, `VAR_FOR_CMP_V`, `VAR_FOR_CMP_W` and `TOK_DATA`.
  ID = `TOK_MC_BASE` (128) + index.
- Assertions: syntax count < 128, internal end < 192, no internal name in the
  target syntax, and a layout for every token.
- The parser emits MC token values directly; actions, the matcher, templates
  and relocation all use the same numbering.

### 3.2 Generated enum

`build/gen/<target>/mc-tokens.asm` is generated by the host compiler with
`-mc-dump-tokens:<file>`:

```asm
.enum
    TOK_END = 0
    TOK_ABS = 1
    ...
    TOK_MC_BASE = 128
    TOK_ADD_CONST = 128
    ...
    TOK_DATA = 158
    TOK_MC_END = 159
.endenum

.exportzp TOK_END
.exportzp TOK_ABS
...
```

It is linked only into the MC compiler.  It is not linked into the bytecode
compiler or the output runtime.  The host generator reads the target's parsed
`sm_list::tok` and `mc_internal_token_names()`; no `fbi.map` is used.  The
same token table drives `-mc-dump-peephole` (pattern bytes, `first-id` and the
validator), and `tools/check-mc-peephole.sh` assembles the enum and links it
with `basic.inc` to verify the `.importzp` symbols.

### 3.3 Token layout table

A 256-byte table indexed by MC token ID encodes the operand width:

```text
0  no operands
1  b      1 byte
2  v      1 byte (variable ID)
3  w      2 bytes
4  l      2 bytes (label operand)
5  f      6 bytes (FP constant)
6  s      1 length byte + data
7  vv     2 bytes
8  vl     3 bytes
9  wl     4 bytes
```

`TOK_DATA` is handled specially: it is followed by a 2-byte data length and
then that many opaque bytes.  The walker uses the length, not the layout
table, to skip it.

### 3.4 Internal data token

`TOK_DATA` is emitted by `E_LABEL_DEF` for every label, immediately after the
jump operand and before the label target:

```text
TOK_JUMP, <end address>, TOK_DATA, <length>, <target body>
```

- both PROC and DATA/DLI labels start with the marker.  `$FFFF` means the
  target is code (PROC); the body follows the marker unchanged;
- `E_LABEL_SET_TYPE` (DATA/DLI only) rewinds the just-emitted type byte and
  changes the marker length to zero.  The current codep is the data start, so
  the length address is `codep-2`; no extra parser state is needed;
- at `E_POP_PROC_DATA`, `length = current_codep - (jump_operand+5)` is
  backpatched for a non-`$FFFF` marker.  The jump operand is then patched to
  the end as before.

This keeps the DATA context out of `E_LABEL_DEF` entirely: a reserved code
marker is harmless and costs three IR bytes per PROC, while the DATA length is
known only at the end of the block.  Phantom labels left by failed syntax
rules have no target entry and are marked `$FE` in the converted table.

The token and its length are part of the IR.  No side range table is needed.
The matcher treats `TOK_DATA` as opaque and never interprets the data bytes as
tokens.  The expander copies the data bytes to the output and applies label
fixups inside them.

Alternative for later: move DATA out of the program flow at
`E_POP_PROC_DATA` (like the cross compiler's segment handling).  The marker
then becomes a reference to the side data.  The first version keeps DATA in
the IR with the marker/length.

---------------------------------------------------------------------------

## 4. Source input

### 4.1 Streaming reader

The MC compiler never holds the full source.  It uses a 512-byte buffer and
reads from IOCB #0 in 256-byte blocks.

State:

```text
mc_buf[512]
mc_len         0..511
mc_have_line   set after a line is handed to the parser
mc_eof         set after a zero read or status 136
```

`mc_next_line` algorithm:

1. If a previous line was returned, compact:
   - `consumed = buf_ptr - mc_buf`;
   - `remaining = mc_len - consumed`;
   - `move_dwn(mc_buf + consumed -> mc_buf, remaining)`;
   - `mc_len = remaining`; clear `mc_have_line`.
2. Scan `mc_buf[0..mc_len)` for `$9B`.
3. Found at `k`: set `buf_ptr = mc_buf`, `end_ptr = mc_buf + k + 1`,
   set `mc_have_line`, return carry clear.
4. Not found and `mc_len >= 256`: hand the first 256 bytes to the parser;
   `ucase_line` reports the normal “line too long” error.
5. Not found and `mc_eof`: if `mc_len == 0`, return carry set; otherwise append
   `$9B` at `mc_buf[mc_len]`, increment `mc_len`, return the final line.
6. Otherwise read up to 256 bytes at `mc_buf + mc_len`, add the count, set
   `mc_eof` on a zero count or status 136, and repeat from step 2.

Because reads only happen when `mc_len < 256`, `mc_len + 256 <= 511`; the
512-byte buffer cannot overflow.

CIO read:

```asm
        ldx #0
        lda #GETCHR        ; 7
        sta ICCOM,x
        lda #<addr
        sta ICBAL,x
        lda #>addr
        sta ICBAH,x
        lda #0
        sta ICBLL,x
        lda #1
        sta ICBLH,x        ; 256 bytes
        jsr CIOV
        sty IOERROR
        lda ICBLL,x
        ldx ICBLH,x        ; bytes read
```

### 4.2 Parser hook

Only the MC build changes the parser loop:

```asm
; src/parse.asm
.ifdef FB_MC
        .import mc_next_line
.endif
...
parse_line:
        ldx #0
        stx bpos
        stx bmax
.ifdef FB_MC
        jsr mc_next_line
        bcs parse_eof
.else
        ... existing buf_ptr/end_ptr check ...
.endif
        inc linenum
        ...
```

The parser still uppercases/copies the line to `LBUFF` with `ucase_line`.  The
next `mc_next_line` call compacts the source buffer after the line is copied.

### 4.3 Compiler memory layout

```text
$2000 + compiler code/rodata
         (including the output runtime image, see §8)
         BSS: 512-byte input buffer + reader state
__HEAP_RUN__ (page aligned): parser IR and side tables
MEMTOP ($2E5)
```

The parser is initialised with `parser_alloc_init(__HEAP_RUN__)`, not with the
end of a full source buffer.  The old `MemStart..MemEnd` source region does not
exist in the MC compiler.

### 4.4 Reusing parsing state

When `parser_start` returns:

- the IR is at `prog_ptr .. prog_ptr+opos`;
- `laddr_buf` contains resolved references and definitions;
- `var_buf` contains variable names/types; `var_count` is the heap size in
  2-byte units;
- `label_buf` contains label names/types; no longer needed for code generation.

The MC compiler keeps `reloc_addr = 0`, so every stored address is in the
`__HEAP_RUN__` address space.  The IR starts at `__HEAP_RUN__`; `prog_ptr`
advances to the current end, so the base for conversion is `__HEAP_RUN__`,
not `prog_ptr`.

Conversion (`mc_convert_labels`):

1. Count the 4-byte label-address entries and the actual type-128 targets.
   `R = entries - targets`; failed syntax rules may leave extra label names
   with no target, so `target_count` can be smaller than `label_count`.
2. Allocate target slots for every label number (`3*label_count` bytes) and
   `3*R` reference bytes after `mem_end`.  A target slot is
   `{offset lo, offset hi, kind}`, where kind is 0=code, 1=data and `$FE`
   means a phantom label with no target.
3. Fill targets from type-128 entries using `offset = address - __HEAP_RUN__`.
   Fill references from type-0/1 entries in encounter order (monotonic patch
   offsets): `{patch lo, patch hi, label number}`.  The label number is also
   the target slot index.
4. Fill target kinds by walking the label name table in label-number order:
   type 0 is PROC/code, anything else is DATA/DLI.
5. Copy the temporary tables down to `prog_ptr+opos` (the true IR end),
   overwriting the now-unused variable/label name and old laddr tables.  Set
   `mc_target_base`, `mc_ref_base`, `mc_ref_count`, `mc_ir_end` and
   `mc_tables_end`; the parser's area pointers now start at `mc_tables_end`.

References need no sorting because forward references are appended in output
order.  Targets remain indexed by label number; a later pass may sort an
index list by IR offset for the walker.

`address = heap_base + 2*ID` for every variable, so no variable type table is
needed for code generation.

---------------------------------------------------------------------------

## 5. IR representation and the walker

### 5.1 Item stream

The walker presents the raw IR as a stream of items:

```text
IR_TOKEN       a token byte + its layout-defined operands
IR_LABEL       a label target at the current IR offset (zero IR bytes)
IR_END         end of the IR
```

`TOK_DATA` is an `IR_TOKEN` whose length includes the opaque data; the walker
advances over it without exposing the data bytes.  The reserved code marker
(`length == $FFFF`) advances over only the three marker bytes, and
`TOK_CSTRING` advances over `2 + length` bytes.  DATA labels point inside an
opaque block, so they are not returned as `IR_LABEL` items; the label-ref
table still patches references to their data address.

### 5.2 `bytecode_next`

The walker is a single routine used by the peephole, the whole-program passes
and the expander.  It keeps the current item pointers, the sorted label-target
list and the next-label index.  The exact state is shown in the protocol
below.

Protocol:

```text
state:
    ir_ptr          current token offset
    next_label      index of the next label target
    have_token      set after returning an IR_TOKEN; cleared when advanced
    cur_token       the token returned by the last IR_TOKEN item

bytecode_first:
    ir_ptr = 0
    next_label = 0
    have_token = 0
    return next_item()

next_item:
    // Advance past the token returned by the previous call, if any.
    if have_token:
        have_token = 0
        if cur_token == TOK_DATA:
            length = read_word(ir + ir_ptr + 1)
            ir_ptr += 3 + (length == $FFFF ? 0 : length)
        else if cur_token == TOK_CSTRING:
            ir_ptr += 2 + ir[ir_ptr + 1]
        else:
            ir_ptr += 1 + operand_size(layout_table[cur_token])

    // Return every label target at the current offset before the token.
    if next_label < label_target_count and
       label_targets[next_label].ir_offset == ir_ptr:
        slot = next_label
        next_label += 1
        return IR_LABEL with target slot

    if ir_ptr >= ir_end:
        return IR_END

    cur_token = ir[ir_ptr]
    have_token = 1
    return IR_TOKEN with token/operand pointers

bytecode_next:
    return next_item()
```

The items at an offset with labels are: `IR_LABEL` (one per label),
then `IR_TOKEN` for the token at that offset.  A caller that processes the
current item and then calls `bytecode_next` sees exactly this sequence.

The loop used by clients:

```asm
        jsr     bytecode_first
loop:
        ; process the current item
        ...
        jsr     bytecode_next
        bne     loop            ; Z=0 while not IR_END
```

The `next_label` index avoids searching the whole target table on every
invocation.  The label-target list is sorted, and the walker advances the
index monotonically.

The walker must be copyable: the matcher and passes can save/restore the
walker state for lookahead.  `src/mc-walker.asm` keeps the offset, pointer,
current token, `have_token`, next-label index and item result in BSS.

`build/gen/atari-*/mc-tokens.asm` also emits `mc_tok_size`, a byte table
indexed by MC token ID.  Normal tokens store their operand byte count;
`TOK_CSTRING` uses `$FF` (length byte + data) and `TOK_DATA` uses `$FE`
(handled by the walker).  Label targets are ordered by `mc_sort_label_order`
at the end of conversion; `mc_w_label` carries the parser label number.

### 5.3 Label target items

A label target is not a byte in the IR.  It is a zero-length item synthesized
from the sorted target list.  This is not a “virtual marker” in the bytecode:
the IR stays unchanged; only the walker exposes the side-table entry.

Why it is required:

- `%L` rules 54/55/57/58 and 87 need to match a label target after a token.
- `%a:dead` rules 88/89/90 must see that the next item is a label target so
  the guard can refuse to drop it.

No marker byte is added to the IR.  The target list is built from the parser's
type-128 entries.

### 5.4 DATA items

`TOK_DATA` is a normal token item with a 2-byte length.  The walker skips the
data bytes in one step.  A label target at the DATA start is still returned
before the `TOK_DATA` token, because the DATA label is a valid target for
`ADR()`/`DATA` references.

---------------------------------------------------------------------------

## 6. Peephole optimizer

### 6.1 Rule data

Generated from the cross-compiler sources:

- token enum, layout table, internal tokens;
- per phase/rule: phase range, rule ID, first token, pattern bytes,
  replacement bytes or action ID, capture slot count, guard/action flags;
- `build/gen/atari-int/mc-rules.asm` contains `mc_phase_bounds`,
  `mc_rule_count`, `mc_rule_flags`, byte pointer arrays `mc_rule_pat_lo/hi`,
  `mc_first_start/rules`, and the payload bytes;
- `mc_rule_flags`: bit 0 = action, bit 1 = guard, bit 2 = capture kind not
  yet supported by the Phase 2 matcher (label/string/span); bits 3-6 hold the
  replacement length;
- the first pattern literal is not stored: `mc_first_start/rules` selects the
  rule from the current token, and matching resumes at the second pattern
  byte.
- `mc_rule_guard_id`/`mc_rule_action_id` contain the global rule number + 1
  for rules with a guard/action.  The matcher skips actions and unsupported
  captures; guard rules dispatch through `mc_guard_rules` to the ported
  handler or fail.

The host checks that every nonzero guard/action ID has an implementation.
`FASTBASIC_PEEPHOLE_PHASE2=1` filters the host to the same subset for
conformance experiments.

### 6.2 Pattern bytecode

```text
0..191      literal token ID
192         MATCH_END
193         MATCH_W       + slot
194         MATCH_W_ANY   + slot
195         MATCH_C       + slot
196         MATCH_B       + slot
197         MATCH_B_ANY   + slot
198         MATCH_V       + slot
199         MATCH_L       + slot
200         MATCH_L_MARK  + slot
201         MATCH_S       + slot
202         MATCH_ANY     + slot
203         MATCH_SPAN    + terminator token + slot
204         GUARD         + guard id
205         ACTION        + action id
```

The matcher walks items with the callable walker.  A token-only pattern
leaves the final token's operands outside the match; the rewrite primitive
must not erase them.  If a token's operands are captured, the replacement
range ends after the token and its operands.  The Phase 2 engine implements
literals, `MATCH_W/W_ANY/B/B_ANY/V/L`, `MATCH_END`, and 8 capture slots
holding kind plus a 16-bit value.  `%W` is `%w` and `%B` is `%b` on the
Atari: all symbols are resolved numbers.  `MATCH_L_MARK/S/ANY/SPAN` remain
for Phase 3.

### 6.3 Replacement encoding

```text
0..191      literal token ID
206         REPL_W    + slot     emit 16-bit word value
207         REPL_B    + slot     emit 8-bit byte value
208         REPL_RAW  + slot     emit the captured item/bytes
```

Simple replacements contain tokens and captures only; there are no literal
operand values in the current rule set.  The Phase 2 engine implements
`REPL_W`, `REPL_B` and `REPL_RAW` for word/byte/variable captures.  Rules
with label/string/span captures are skipped until the Phase 3 relocation
work, so `REPL_RAW` label fixups are not yet reachable.

When a rewrite changes the IR length, the tail and tables move by the signed
delta, then target/reference offsets at or after the old range end are
adjusted.  Table base pointers and `mc_ir_end`/`mc_tables_end` move with the
tail.  Token-only patterns leave the final token's operands outside the
range, so their patch offsets shift only if they follow the replaced bytes.

`mc_action_build` handles the ported action subset by building bytes into
`mc_new_ir`: `expand-number`/`shorten-number`, constant arithmetic and bitwise
folds, `NUM+SUB` negation to `ADD`, constant-address POKE variants, the FOR
initial-store rewrite, IOCHN/PRINT_COLOR state tracking, and label-target
retargeting.  Label operands are stored as label numbers.  Global parser
labels use their original numbers; parser-patched FOR/IF absolute targets are
converted to local labels by `mc_add_local_labels`, which reserves up to 128
extra target/reference slots temporarily.  The reference table is rebuilt
from the IR after peephole; moving a label operand therefore does not need a
separate patch-offset adjustment.  Multiply/divide/modulus folds call the same
`EXE_MUL`, `EXE_DIV`, and `EXE_MOD` runtime handlers used by compiled
programs instead of duplicating those algorithms in the compiler; the action
saves and restores `sptr` around the call.  Side-effect-only actions copy the
matched range unchanged.  Each phase initializes the `iochn`/print-color
tracking state; labels are statement boundaries, so supported syntax has
already emitted its statement-local resets before any label and no separate
label reset is needed.  The tracking assumes these runtime shadows change only
through compiler-generated `COLOR()`/`PRINT #` tokens.  Direct `POKE`s to the
internal print-color or channel variables are outside the supported model; use
the language statements so the statement-local reset is emitted.  The current
byte-wise tail move
makes many small length changes quadratic, so actions are temporarily limited
to initial IRs below 2048 bytes (`mc_actions_ok`); larger programs use the
simpler guard/rule subset.  The Phase 5 gap buffer/batched rewrite must
replace this threshold.

### 6.4 `%e` span checks

The `%e` matcher scans until the terminator token and performs the checks
inline while scanning; there is no separate `valid_span` helper.  It omits the
source-line check (verified in §1.4) and rejects:

- an empty span;
- any label target inside the span;
- any `TOK_POKE`, `TOK_DPOKE`, `TOK_BYTE_POKE`, `TOK_NUM_POKE`, `TOK_PUT` or
  `TOK_END` inside the span.

No line-start metadata is needed.  A failed `%e` check is a normal match
failure, so the rule does not apply and the engine can try later rules.

### 6.5 Rewriting the IR

The optimizer works in place.  A shared primitive:

```text
ir_replace(begin, end, new_bytes)
    delta = new_len - (end - begin)
    if delta > 0: ensure space by moving [end, mem_end) up by delta
    copy new_bytes
    if delta < 0: move [end, mem_end) down by -delta
    mem_end += delta
    update every label target offset >= end by delta
    update every label reference patch_offset >= end by delta
    update walker cursors and cached pointers
```

Rules that capture and re-emit label operands update the label reference table:

- dropped label operand: remove its reference entry;
- duplicated label operand: add another reference;
- retargeted label operand: change the reference's `target_index`;
- moved label target: shift its `target_offset` and all references' indices are
  stable.

The target list is sorted; insert/remove entries as needed (labels are few).

### 6.6 Whole-program passes

Port in order:

1. `remove_unused_labels` (using the target/ref tables);
2. constant propagation;
3. FOR rewrite: constant limit, variable limit, variable step, RETURN
   cleanup;
4. `remove_proc_call_args`;
5. `remove_saddr_saves`.

The passes use the same walker and label/variable tables.  They do not use a
separate IR representation.

### 6.7 Variable-step FOR test: `VAR_FOR_CMP`

The variable-step FOR test used to be emitted as `VAR_LOAD step`,
`CMP_LT_W 0`, `BRANCH_NV1`, then two copies of `VAR_LOAD var` + `CMP_*` +
`BRANCH_NV*`.  This is on the hot path of `sieve`.

Two internal tokens replace it:

```text
VAR_FOR_CMP_V   layout vvvl   step-var, loop-var, limit-var, exit
VAR_FOR_CMP_W   layout vvwl   step-var, loop-var, limit-word, exit
```

The body is implicit at the end of the token fragment.  Generated code:

```asm
        lda     step+1
        bmi     @neg

        ; Positive step: exit when var > limit.
        lda     limit / #<limit
        ldx     limit+1 / #>limit
        cmp     var
        txa
        sbc     var+1
        bvc     @pos_noov
        bmi     @pos_body
@pos_jump:
        jmp     exit
@pos_noov:
        bmi     @pos_jump
@pos_body:
        jmp     @body

@neg:
        ; Negative step: exit when var < limit.
        lda     limit / #<limit
        ldx     limit+1 / #>limit
        clc
        sbc     var
        txa
        sbc     var+1
        bvc     @neg_noov
        bpl     @body
@neg_jump:
        jmp     exit
@neg_noov:
        bpl     @neg_jump
@body:
```

- `lda step+1; bmi` matches the old `CMP_LT_W 0` + `BRANCH_NV1` step test:
  step >= 0 takes the positive path (including zero).
- `cmp`/`sbc` computes `limit - var`; the `NV1` branch exits when `var > limit`.
- `clc`/`sbc` computes `limit - var - 1`; the `NV0` branch exits when
  `var < limit`.
- No `tmp1` is needed: the limit is loaded directly and compared against the
  variable's memory operands.
- The positive path jumps over the negative path to `@body`.

The token is emitted by `mc-for.cc` after the loop body; the exit label is the
loop exit.  The Atari template generator must include this special case (it is
not a simple text template).

This change took `sieve` from 32,732,720 cycles (4.04x) to 25,297,507 cycles
(5.22x) with XEX 1,043 -> 1,001.

---------------------------------------------------------------------------

## 7. Labels and variables

### 7.1 Label table

Phase 1 conversion produces two compact tables directly after the IR:

```text
targets[3*label_count]  { ir_offset lo, ir_offset hi, kind }
refs[3*ref_count]       { patch_ir lo, patch_ir hi, label_number }
```

- offsets are relative to `__HEAP_RUN__` (`reloc_addr = 0`);
- a target slot is indexed by the parser's label number; kind 0=code,
  1=data, `$FE`=phantom label with no definition;
- references are in increasing patch-offset order, so a monotonic pointer can
  walk both the IR and the reference table;
- `mc_ir_end`, `mc_target_base`, `mc_ref_base`, `mc_ref_count`, and
  `mc_tables_end` describe the retained state.

A later pass may build a target-index list sorted by IR offset for the walker.
`mc_offset`/`patch_mc` are added during expansion:
final address `code_base + mc_offset`, final patch at `code_base + patch_mc`.

Target slots stay stable during expansion.  If a pass removes a target, it must
remove or retarget its references; `remove_unused_labels` is the pass that
guarantees this.  Do not compact slots while expansion is running.

When a target is removed by the peephole, its references must be removed or
retargeted by the pass.  Simply dropping the target entry leaves dangling
references; `remove_unused_labels` is the pass that guarantees this.

### 7.2 Variables

Variable IDs are word offsets from the heap base.  The expander emits a
placeholder for each variable operand and records:

```text
var_refs[] { patch_mc, var_id }
```

At finalization:

```text
heap_base = code_base + align_up(code_len, 256)
address   = heap_base + 2*var_id
```

`compiled_num_vars` is the parser's final `var_count`.  `compiled_var_page` is
`heap_base >> 8`.

### 7.3 DATA

`TOK_DATA` + length is copied by the expander.  Label references inside the
data have patch offsets in the same label-ref table; the expander records
their `patch_mc` while copying and patches them at the end.  The data length
is in IR bytes and is copied unchanged.

---------------------------------------------------------------------------

## 8. IR-to-MC expansion

### 8.1 Principle

Expansion is in place: the MC code replaces the IR from the front while the
remaining IR and side tables move upward.  A small staging buffer smooths the
variable-size fragments.

Memory during expansion:

```text
prog_start
  [MC output prefix][gap][remaining IR][label tables][free]
   ^mc_ptr                ^ir_ptr
```

- `mc_ptr` = end of flushed MC output (relative to `prog_start`).
- `ir_ptr` = next IR item to expand.
- `gap = ir_ptr - mc_ptr`.
- `mem_end` = end of the label tables.

The initial gap is created by expanding once by 256 bytes.

### 8.2 Staging buffer and flush

Use a 256-byte `mc_stage` buffer.  Flush it when it reaches a low-water
threshold (about 192 bytes) so there is always room for the next small
fragment.

```text
const STAGE_SIZE = 256
const STAGE_FLUSH = 192

emit_byte(b):
    if stage_len >= STAGE_FLUSH: flush_stage()
    stage[stage_len++] = b

flush_stage():
    if stage_len > gap:
        extra = round_up(stage_len - gap + 64, 256)
        expand_gap(extra)
    copy stage[0..stage_len) to mc_ptr
    mc_ptr += stage_len
    gap -= stage_len
    stage_len = 0
```

`mc_address()` is `mc_ptr + stage_len`: the address a byte will have once the
stage is flushed.  This lets label targets and patches be recorded before the
flush.

### 8.3 Expanding the gap

```text
expand_gap(extra):
    old_ir_ptr = ir_ptr
    if mem_end + extra > MEMTOP: error "program too large for MC"
    move_dwn(source = ir_ptr, dest = ir_ptr + extra,
             length = mem_end - ir_ptr)
    ir_ptr += extra
    ir_end += extra
    mem_end += extra
    label_table_base += extra
    gap += extra
    for each unprocessed label target with ir_offset >= old_ir_ptr:
        ir_offset += extra
    for each unprocessed label ref with patch_ir >= old_ir_ptr:
        patch_ir += extra
    update walker cursors (or use indices so no pointer adjustment is needed)
```

The target list and the reference list remain sorted.  Entries already
processed are behind `ir_ptr` and keep their MC offsets; they are not shifted.

`move_dwn` is the existing runtime routine: it copies downward from the end,
which is safe for an overlapping move to a higher address.

### 8.4 Expanding one token

For an `IR_TOKEN`:

1. Look up the template/fragment for the token and its operands.
2. Emit the fragment bytes into the staging buffer.
3. For each operand:
   - constant: emit the value;
   - runtime symbol: emit the fixed output-runtime address;
   - label: emit a 2-byte placeholder; record
     `label_refs[next].patch_mc = mc_address()`; mark processed;
   - variable: emit a 2-byte placeholder and record
     `var_refs[] = {mc_address(), var_id}`.
4. Advance the walker.

For an `IR_LABEL`:

```text
label_targets[next].mc_offset = mc_address()
label_targets[next].resolved = 1
advance next
```

If several targets have the same IR offset, assign the same MC address to all.

### 8.5 Templates and fixups

Templates are pre-assembled fragments with fixup descriptors:

```text
fragment:
  code bytes
  fixups:
    kind: constant / word / byte / variable / label / runtime-symbol /
          local-label / data
    code offset
    operand index or symbol ID
```

Local template labels/branches are resolved inside the fragment before it is
emitted.  Runtime symbols are constants from the output runtime symbol table.

Generator options:

1. generate a temporary ca65 assembly file per template, assemble it, and
   parse the listing/object to extract bytes and fixups (recommended first);
2. a small host assembler for the template subset.

Either way, the generator is a host build tool; the Atari compiler consumes
only the generated binary tables.

The template generator must ensure that the compiler's own linker cannot
relocate an embedded flat blob: runtime bytes intended for the output are
stored as data, not as live code in the compiler image (§9).

### 8.6 Finalization

After the walker returns `IR_END` and the stage is flushed:

```text
code_len  = mc_ptr - prog_start
code_base = fixed output code address
heap_base = code_base + align_up(code_len, 256)
```

Patch:

- every label reference:
  `write16(code_base + patch_mc, code_base + label_targets[target].mc_offset)`;
- every variable reference:
  `write16(code_base + patch_mc, heap_base + 2*var_id)`;
- the runtime startup:
  - `compiled_num_vars = var_count`;
  - `compiled_var_page = heap_base >> 8`;
  - the `bytecode_start` jump target = `code_base`.

The `code_base` is an output load address, not the compiler's `prog_start`.
The IR offsets and MC offsets are relative to the compiler's IR base; the
final values use `code_base`.

Then write the XEX (§9).

### 8.7 Why this fits the memory budget

- The IR, label tables and MC output share one region; the gap contains only
  the not-yet-consumed IR plus slack.
- The 256-byte staging buffer is in BSS, not in the heap.
- The compiler does not need a second full copy of the IR or of the output.
- The label tables are small and move with the IR.
- The source is only the fixed 512-byte streaming buffer.
- In the native compiler, code generation reuses the CODE segment as its
  output buffer.  Helpers still needed while walking the IR, such as
  `mc_label_target_ptr`, live in MCGEN so generated bytes cannot overwrite
  them; otherwise a large labeled program can execute its own output.  An
  opt-in `MC_DEBUG_ZERO_CODE` build fills the staging area with `BRK` before
  code generation so any remaining call into `CODE` stops immediately.

---------------------------------------------------------------------------

## 9. Runtime and XEX output

### 9.1 Runtime image

The native output always includes the full MC runtime.  The cross output uses
the linker's selective runtime.  Two implementation options:

**A. Reuse the compiler's full runtime image (recommended if layout allows).**
Link the MC compiler with the complete MC runtime object list at the same
fixed base used by output programs (`$2000`).  The compiler's `RUNTIME`,
`DATA` and `INTERP` segments are then exactly the output runtime image at the
output addresses.  The compiler emits a patched copy of those segments:
patch `compiled_num_vars`, `compiled_var_page` and `bytecode_start` in the
copy; leave the compiler's own image untouched.

**B. Separate flat runtime blob.**
Link a dedicated runtime image at the fixed output base, extract the bytes and
symbol map, and embed the bytes in the compiler as a `.byte` data blob.  The
compiler linker must not relocate the blob's absolute operands.  This costs a
second runtime copy in the compiler image; measure it before choosing.

In both cases the output image includes:

- `RUNTIME` code and `DATA`;
- the `INTERP` zero-page chunk (`$0080..$009B`), written as a separate XEX
  chunk with its load address;
- the runtime symbol table (`EXE_*`, `stack_l`, `sptr`, etc.).

The runtime blob must contain every `EXE_*` symbol referenced by any MC
template.  Generate a link check for that.

### 9.2 Output memory map

```text
runtime_base  = fixed, normally $2000
runtime image = RUNTIME + DATA (and INTERP in ZP)
code_base     = runtime_base + runtime_image_size, fixed/aligned
heap_base     = code_base + align_up(code_len, 256)
MEMTOP        = top of usable RAM
```

`code_base` must be fixed before expansion; the generated code uses it for
label targets and the runtime uses it for `bytecode_start`.

### 9.3 Startup fixups

In the emitted runtime copy:

```text
compiled_num_vars  = var_count
compiled_var_page  = heap_base >> 8
bytecode_start     = code_base
```

The first two are patched immediates in `clearmem.asm`; the last is the
absolute jump in `interpreter_run` (`jmp bytecode_start`).  They are not
ordinary `EXE_*` symbols.

### 9.4 XEX writer

Write:

1. the runtime chunks at `runtime_base`;
2. the `INTERP` chunk at `$0080`;
3. the MC code chunk at `code_base`;
4. the run address (`start`).

Handle IOCB #1 open/write/close and file errors.  The final CLI reads the
output filename from the DOS command line or prompts for it.

### 9.5 Program-too-large error

The expander checks `mem_end + extra <= MEMTOP` and the final heap check
`heap_base + 2*var_count <= MEMTOP`.  Report a clear error and exit through
the normal error path.

---------------------------------------------------------------------------

## 10. Validation and gates

### 10.1 Host and Atari conformance

- Token enum/dump: stable output, validator clean, `TOK_END = 0`, total
  tokens < 192.
- Walker: token/label/data item streams match between synthetic IR and the
  host IR dump.
- Peephole: host and Atari produce the same matches/rewrites for the MC
  corpus, modulo label/address values.  `make check-mc-peep-simple` compares
  label-free post-peephole token streams using `-mc-dump-ir` and
  `fbcimc-dump.xex`; 44 programs currently match, with `testloop` tracked as
  a known host/native parser phase-order difference.
- Whole-program passes: IR conformance for FOR/constant/label tests.
- Templates: generated fragments match the reference assembly; runtime
  symbol map is complete.
- End-to-end: compile on Atari, run under mini65, compare output and cycles
  with the cross MC build.

### 10.2 Native vs cross gate

For every program in the MC corpus:

- **cross**: host `fastbasic -mc` + ca65/ld65 with `fastbasic-mc-*.lib`
  (selective runtime);
- **native**: Atari MC compiler with the full runtime image.

Required:

1. Both run and produce identical program output.
2. `size(native.xex) >= size(cross.xex)` for every program.  Record the
   native/cross ratio and the median.  Any inversion is investigated: the
   native compiler carries the full runtime, so it must not be smaller.
3. Speed is almost identical.  Measure `sim65_get_cycles()` for the same
   input.  Proposed acceptance:
   - per program `native_cycles / cross_cycles <= 1.02`;
   - median `<= 1.01`;
   - worst `<= 1.05`;
   - no systematic regression.
   The thresholds are provisional; confirm after the first measurement.  If a
   program is outside the tolerance, compare the executed path and the
   runtime/address layout.
4. The native MC speedup over bytecode still meets the existing gate
   (median >= 2.0x).
5. The native XEX fits in RAM; a clean “program too large” error otherwise.

Rationale: unused runtime modules are never executed; carrying them only
increases the XEX size, not the cycle count.

### 10.3 Standard gates

- `make test`: 179/179; bytecode baseline 0 differences.
- `make test-mc`: 179/179.
- `make check-mc-tokens`, `make check-mc-operands`, `make peephole-coverage`.
- `tools/check-mc-peephole.sh`.
- IDE `fbi.xex` size unchanged until the final switch.

---------------------------------------------------------------------------

## 11. Phases

### Phase 0: token enum and generated data

- internal token list and `mc_internal_token_names()`;
- target-aware dump; remove `pid` and `fbi.map`;
- `-mc-dump-tokens` and generated `mc-tokens.asm`;
- pattern/replacement/guard/action formats;
- validator and stable-output test;
- measure runtime/template/rule sizes.

Acceptance: dump stable; validator clean; normal tests/baseline unchanged;
enum links into a test MC compiler object.

### Phase 1: streaming parser front end

- `FB_MC` parser hook;
- `fbcimc.asm` reader, state, 512-byte buffer;
- `GETCHR` on IOCB #0;
- `parser_alloc_init(__HEAP_RUN__)`;
- build target and stdin-based tests;
- label-table conversion after parsing;
- edge cases: empty, no final EOL, 256/512-byte boundaries, long lines,
  syntax errors, EOF with partial line.

Acceptance: corpus parses from stdin with the same errors/line numbers;
no full-source buffer; bytecode builds unchanged.

### Phase 2: walker and simple rules

- `bytecode_next` item protocol, label targets, DATA skip;
- layout table, capture slots, by-first index;
- simple replacement builder and label/var table updates;
- host/Atari conformance on synthetic IR and the simple-rule subset.

### Phase 3: full rules, guards, actions

- generated rule table with stable guard/action IDs;
- data-only rules, simple guards, actions needed by the MC corpus;
- `%e`/`valid_span` without line checks;
- relocation-aware replacement for labels, variables, spans, DATA;
- phase ordering and fixed-point iteration;
- coverage-driven porting.

### Phase 4: whole-program passes

- `remove_unused_labels`;
- constant propagation;
- FOR constant/variable limit/step/RETURN;
- proc-argument and SADDR passes;
- IR conformance.

### Phase 5: templates, runtime, in-place expansion, XEX

- template generator and fixup descriptors;
- runtime image/symbol map and startup patches;
- gap-buffer expansion;
- label/variable/data relocation;
- XEX writer;
- minimal program, `mc-loops`, `sieve`, `pi`.

### Phase 6: int end-to-end and native/cross gate

- integrate the optimizer/expander/writer in the MC compiler
  (`src/fbcimc.asm`);
- run the int corpus on Atari;
- measure native/cross size and cycles;
- finalize memory/compile-time numbers.

### Phase 7: floating point

- FP enum/internal tokens, FP templates/runtime, FP corpus, FP gate.

### Phase 8: replace the command-line compilers

- switch the command-line compilers to MC (`fbci`/`fbc`, with the bytecode
  builds retained as `fbcib`/`fbcb`);
- final CLI `fbc.xex [output.xex]`, source stdin, output prompt;
- retire `cmdline.bas`, `cmdmenu.asm`, `CMD_*` bytecode rules;
- keep `editor.bas`, `compile.asm`, `comp_header.asm`, the IDE and the
  bytecode runtime;
- update the test matrix, docs, ATR and release notes.

### Phase 9: cleanup and optional work

- remove dead bytecode command-line code;
- optional rules and runtime-size work;
- ROM/cart/5200.

---------------------------------------------------------------------------

## 12. Risks and open items

| Risk | Mitigation |
|:--|:--|
| 90+ actions / 48 guards | port only rules that fire in MC mode; manifest; conformance |
| `mc-for.cc` size | staged port; IR conformance |
| label table moves/retargets | target index + patch/def tables; explicit move/drop/duplicate/retarget |
| gap-buffer expansion bugs | small state machine; boundary tests; compare with a simple two-buffer reference |
| template generator complexity | pre-assemble with ca65; fixup descriptors; verify bytes |
| runtime image layout | choose reuse vs flat blob early; measure two-copy cost |
| native/cross divergence | size/speed gate; disassembly on regressions |
| compiler memory | 512-byte source buffer; shared IR/MC region; gap buffer; “too large” error |
| compile time | measure cycles; by-first index; next-label pointer; stage flush threshold tuning |
| loss of bytecode CLI tests | keep IDE bytecode tests; add IDE compile-error tests |
| `%e` without line checks | verified on current corpus; re-run when rules change |

Open decisions:

- runtime image reuse (A) vs flat blob (B);
- exact stage/flush threshold and gap growth policy;
- move DATA out of the program flow in a later version;
- final compiler binary names and CLI details.

---------------------------------------------------------------------------

## 13. Appendix: quick reference

Token spaces:

```text
0..N-1    parser tokens (TOK_END = 0)
128..191  internal MC tokens
192..255  matcher/action/replacement opcodes
```

Label table:

```text
label_targets[] { ir_offset, mc_offset, resolved }
label_refs[]    { patch_ir, target_index, patch_mc, processed }
```

Expansion state:

```text
prog_start, mc_ptr, ir_ptr, gap, mem_end
mc_stage[256], stage_len
next_label, next_ref
```

Finalization:

```text
code_base = fixed output code address
heap_base = code_base + align_up(mc_ptr - prog_start, 256)
label value = code_base + label_targets[i].mc_offset
variable value = heap_base + 2*var_id
```

Runtime patches:

```text
compiled_num_vars = var_count
compiled_var_page = heap_base >> 8
bytecode_start    = code_base
```

Test commands:

```sh
make -j8 test
make test-mc
tools/check-baseline.sh /tmp/opencode/mc-baseline.sha256
make check-mc-tokens
make check-mc-operands
make peephole-coverage
tools/check-mc-peephole.sh
```
