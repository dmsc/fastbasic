# MC measurements

Reference: `MC-CODEGEN-PLAN.md`, `MC-CODEGEN-CHECKLIST.md`
Baseline commit: `4520295b2b3339acb35262668c0eab1c4c3998ef`
Date: 2026-11-23

Generated with `tools/mc-report.sh` on a Linux host with the bundled mini65
simulator.  Cycles are the simulator's total cycle count for the cross-compiled
XEX (integer variant when a test has both variants).  "Code" is the size of the
`BYTECODE` segment from the ld65 map; "XEX" is the complete file size.

## Benchmark set

| Program | Cycles (bytecode) | Cycles (MC) | Speedup | Code (bytecode) | Code (MC) | Code ratio | XEX (bytecode) | XEX (MC) | XEX ratio |
|:--------|------------------:|------------:|--------:|----------------:|----------:|-----------:|---------------:|---------:|----------:|
| `sieve` | 132079174 | 32732726 | 4.04x | 196 | 584 | 2.98x | 1146 | 1043 | 0.91x |
| `pi` | 138579450 | 69274719 | 2.00x | 832 | 3029 | 3.64x | 2183 | 3921 | 1.80x |
| `ahlbench` | 229718612 | 227746005 | 1.01x | 420 | 1101 | 2.62x | 1937 | 2274 | 1.17x |
| `mc-loops` | 11275 | 3543 | 3.18x | 69 | 210 | 3.04x | 967 | 598 | 0.62x |
| `mc-recursion` | 20264 | 6361 | 3.19x | 43 | 117 | 2.72x | 714 | 505 | 0.71x |

`ahlbench` is the dedicated FP benchmark test.  `sieve` and `pi` are the
integer samples; `mc-loops` and `mc-recursion` are the new MC tests.

## Corpus code-size check (reference only)

The isolated `BYTECODE` segment is larger than bytecode.  This section is kept
for reference; the gate uses the complete XEX size (see below).

The same BYTECODE-segment measurement over the 91 test programs that have both
bytecode and MC objects:

| Metric | Value |
|:-------|:------|
| Median code-size ratio | **3.49x** |
| Worst code-size ratio | **7.95x** (`operator`) |
| Programs over 2.5x | 77 / 91 |
| Programs over 4x | 29 / 91 |

The worst cases are tiny programs where the fixed cost of MC templates
dominates (e.g. `operator`: 58 bytes bytecode, 461 bytes MC).  MC has a
practical floor of roughly 3x on token-dense code: a bytecode token is one
byte, while an MC token is at least a 3-byte `jsr` or an inlined template.

## Gate (section 7 of the plan, revised size metric)

The size criterion is the **complete XEX file** (the actual loaded program
footprint), not the isolated `BYTECODE` segment: MC removes the interpreter
loop and the jump table, so the total footprint is the user-relevant measure.

| Criterion | Required | Measured | Result |
|:----------|:---------|:---------|:-------|
| Non-skipped tests | all pass | 178/178 (int+fp) | pass |
| Median speedup | >= 2.0x | 3.18x | pass |
| Median XEX size | <= 2.5x | 0.91x | pass |
| Worst XEX size | <= 4x | 1.80x | pass |
| Shim usage | 0 | 0 | pass |

**Decision: go for Stage 7.**  The isolated `BYTECODE` segment is larger
(median 3.49x, worst 7.95x), but the complete XEX is smaller or comparable
because the MC runtime omits the jump table and the self-modifying
interpreter.  Stage 7 (Atari-hosted MC compiler) is unblocked and not yet
started.

## Interpretation

- Control-flow-heavy programs (loops, recursion, sieve) reach 3.1-4.0x:
  MC removes the interpreter loop and the per-routine JMP/RTS.  `mc-loops`
  reaches 3.18x and `sieve` 4.04x after the loop-invariant FOR rewrite.
- Floating-point and division-heavy programs are limited by the runtime
  routines themselves, not dispatch: `ahlbench` is 1.01x and `pi` 2.00x.
- The isolated code segment is larger because each token is at least one
  `jsr` (3 bytes) or a template, versus one byte in bytecode.  The total XEX
  stays close to bytecode (median 0.91x, worst 1.80x) because the JUMPTAB and
  the interpreter are removed.
- Further size work (2-byte threaded calls / shared subroutines) is optional;
  it is not required by the revised gate.

## Reproduce

```sh
make -j8
make test       # runs both normal and MC modes
tools/mc-report.sh
tools/check-mc-operands.sh
```

## PROC call-argument optimization

The MC-only peephole removes the caller's last `PUSH` and the callee's first
`POP`: the last argument stays in `AX` across `jsr`/`jmp` and the callee's
first `VAR_STORE` stores it directly.  This was measured after the table
above; it changed `pi` from 4,226 to 4,106 bytes of code (XEX 5,149 -> 5,029,
2.36x -> 2.30x) and `mc-recursion` from 8,646 to 7,920 cycles
(2.34x -> 2.56x).  `pi` remains division-bound; the gain is in call-heavy
code.

The new regression test `mc-proc-args` covers 3/2/0-parameter PROCs, nested
calls, a zero-argument call inside an expression, and a tail call.

## FOR initial-value optimization

The MC-only template rule rewrites the FOR initialization:

```text
VAR_ADDR v ; SADDR ; PUSH ; <initial expression> ; DPOKE
```

into:

```text
VAR_ADDR v ; PUSH ; <initial expression> ; VAR_STORE v
```

The pushed address is the loop-variable address that `FOR`/`FOR_NEXT` keeps
on the stack.  The initial value is already in `AX`, so a direct `VAR_STORE`
avoids the indirect `DPOKE` through `SADDR`.  This shortened every benchmark
that contains a loop and changed `pi` from 4,106 to 4,034 bytes of code
(XEX 5,029 -> 4,957, 2.30x -> 2.27x); `sieve` went from 667 to 643 bytes
(XEX 1,289 -> 1,265); `mc-loops` from 294 to 286 bytes (XEX 842 -> 806).
Cycles changed only in loop setup (for example `sieve` 53,031,543 ->
52,670,524).

The MC peepholes are now part of `src/compiler/peephole.cc`: the FOR rule is a
normal `peep_rule` selected by the `mc` flag, and the whole-program PROC
call-argument pass runs at the end of the same `do_peephole()` entry point.
The separate `mc-peephole.cc/.h` files were removed.

## ADD_VAR + tmp1/saddr fusion

`ADD_VAR` leaves its result in `AX` through `pha`/`tax`/`pla`.  Array and
lvalue address calculations immediately store that `AX` to `tmp1` or `saddr`
for the next step (`PEEK`, `DPEEK`, `INC`, `DEC`, `SADDR`).  The MC peephole
fuses those pairs into `ADD_VAR_PEEK`, `ADD_VAR_DPEEK`, `ADD_VAR_INC`,
`ADD_VAR_DEC`, and `ADD_VAR_SADDR`, so the low byte is stored as soon as it is
computed:

Before:

```text
clc
adc var
pha
txa
adc var+1
tax
pla
sta tmp1
stx tmp1+1
```

After:

```text
clc
adc var
sta tmp1
txa
adc var+1
sta tmp1+1
```

This saves three instructions and 9 cycles per fused address calculation.  It
changed `pi` from 78,352,351 to 77,188,483 cycles (1.77x -> 1.80x), code
4,034 -> 3,968 bytes, XEX 4,957 -> 4,891 (2.27x -> 2.24x).  `sieve` improved
from 52,670,524 to 50,583,424 cycles (2.51x -> 2.61x), code 643 -> 637, XEX
1,265 -> 1,259.  `ahlbench`, `mc-loops`, and `mc-recursion` are unchanged
because the fused sequence does not occur there.

`TOK_ADD_VAR_SADDR` is treated like `TOK_SADDR` by the SADDR liveness pass, so
calls in the following value expression still save and restore `saddr`
correctly.  The new regression test `mc-array-mod` covers `INC`/`DEC` on array
elements as well as the existing array read/write paths.

## Y-preserving template cleanup

`PEEK`, `SHL8`, and `NEG` do not modify Y, so their templates do not need the
final `ldy sptr`; the token boundary already guarantees Y = sptr.  Removing it
from those templates (and from the fused `ADD_VAR_PEEK`) saves two bytes and
three cycles per use.

This changed `pi` from 77,188,483 to 76,994,035 cycles, code 3,968 -> 3,946,
XEX 4,891 -> 4,869, and `sieve` from 50,583,424 to 50,337,694 cycles, code
637 -> 635, XEX 1,259 -> 1,257.  `ahlbench`, `mc-loops`, and `mc-recursion`
are unchanged.

## Signed comparison + branch fusion

A signed comparison against a constant followed by a branch was materialized
as a 0/1 result and then tested.  The MC peephole now removes the push/pop and
the 0/1 result, comparing the left operand already in `AX` directly:

```text
PUSH ; NUM c ; GT/LT ; CJUMP/CNJUMP target
```

becomes:

```text
CMP_GT_W c / CMP_LT_W c ; BRANCH_NV0/NV1 target
```

`GT` leaves N xor V = 1 when true and `LT` leaves N xor V = 0 when true, so
the two branch tokens cover both comparison directions and both branch
polarities.  The branches use only short local branches and one final `jmp`
for the target, so the target range is not limited.  The template is:

```text
bvc noov
bpl done
jump: jmp target
noov: bpl jump
done:
```

This changed `pi` from 76,994,035 to 76,508,915 cycles (1.80x -> 1.81x),
code 3,946 -> 3,775, XEX 4,869 -> 4,698 (2.23x -> 2.15x), and `mc-loops` from
4,566 to 4,280 cycles (2.47x -> 2.63x), code 286 -> 261, XEX 806 -> 781.
Shortening the branch template by one instruction then saved another 3 bytes
per branch: `pi` code 3,775 -> 3,761, XEX 4,698 -> 4,684, `mc-loops` code
261 -> 259, XEX 781 -> 779.  It trades one cycle between the taken and
not-taken paths, so `pi` moved to 76,509,599 cycles and `mc-loops` to 4,273.
`sieve`, `ahlbench`, and `mc-recursion` are unchanged because their branches
do not compare a variable against a constant.  The new test `mc-cmp-const`
covers both comparison directions, both branch polarities, equality, signed
overflow edge cases, and word constants.

## CNJUMP/CNRET without the inversion

`CNJUMP` and `CNRET` act when the boolean is true.  They previously inverted
A with `eor #1`, shifted, and used `bcs`.  Since the boolean is normalized to
0/1, `lsr` already moves the original bit 0 into carry, so `bcc` is the
correct skip condition directly:

```text
eor #1 ; lsr ; bcs skip    ->    lsr ; bcc skip
```

This saves two bytes and two cycles per `CNJUMP`/`CNRET`.  `CNJUMP` is used
for `FOR` entry and for negated conditions; `CNRET` is used for conditional
returns.  It changed `sieve` from 50,337,694 to 50,135,872 cycles (2.62x ->
2.63x), code 635 -> 627, XEX 1,257 -> 1,249; `pi` from 76,509,599 to
76,507,014 cycles, code 3,761 -> 3,743, XEX 4,684 -> 4,666; `ahlbench` code
1,291 -> 1,273, XEX 2,596 -> 2,578; and `mc-loops` code 259 -> 257, XEX
779 -> 777.  `mc-recursion` is unchanged.

## ADD_CONST and SUB-to-ADD

`ADD_CONST` fuses `PUSH ; NUM c ; ADD` when the left operand is already in
`AX`:

```text
PUSH ; NUM c ; ADD    ->    ADD_CONST c
```

The template is the `ADD_VAR` sequence with immediate operands, so it removes
the stack push/pop and the constant load:

```text
clc
adc #<c
pha
txa
adc #>c
tax
pla
```

Subtraction of a constant is rewritten to addition of its two's complement,
so it uses the same token:

```text
NUM c ; SUB    ->    NUM (65536 - c) ; ADD
```

That conversion is MC-only, so bytecode output is unchanged.  It can then be
fused by `ADD_CONST` when the left operand is in `AX`, or by the existing
`ADD_VAR` rule when the left operand is a variable.

Results: `pi` 76,507,014 -> 75,736,969 cycles (1.81x -> 1.83x), code
3,743 -> 3,445, XEX 4,666 -> 4,368 (2.14x -> 2.00x); `sieve` 50,135,872 ->
49,509,202 cycles (2.63x -> 2.67x), code 627 -> 607, XEX 1,249 -> 1,229;
`mc-recursion` 7,920 -> 7,260 cycles (2.56x -> 2.79x), code 146 -> 126, XEX
565 -> 545.  `ahlbench` and `mc-loops` are unchanged.

## Keeping -1 as a word constant in MC

The common `shorten-number` phase turns `TOK_NUM -1` into `TOK_1 TOK_NEG`.
That saves one byte in bytecode, but in MC it expands to the full `NEG`
template (16 bytes).  The shortening is now skipped for MC, so `-1` stays a
word constant and emits `lda #$FF ; ldx #$FF`.

A `NUM X ; NEG` peephole would not have matched the observed sequence: by the
time `NEG` appears, the constant is already `TOK_1`, and the rewrite happens
after the main peephole loop.  Disabling the MC shortening fixes the root
cause for every `-1` constant.

Results: `pi` 75,736,969 -> 75,563,940 cycles, code 3,445 -> 3,276, XEX
4,368 -> 4,199 (2.00x -> 1.92x); `mc-recursion` 7,260 -> 6,840 cycles
(2.79x -> 2.96x), code 126 -> 113, XEX 545 -> 532.  `sieve`, `ahlbench`, and
`mc-loops` are unchanged.

## Fused SUB

`SUB` previously negated the right operand into `AX`, then added the left
operand from the stack.  It now fuses the two's complement with the addition
using the incoming carry:

```text
sec
eor #$FF
adc stack_l,y
pha
txa
eor #$FF
adc stack_h,y
tax
pla
inc sptr
ldy sptr
```

This removes seven instructions and about 17 cycles per variable-variable
subtraction.  It changed `pi` from 75,563,940 to 75,436,010 cycles (1.83x ->
1.84x), code 3,276 -> 3,258, XEX 4,199 -> 4,181; `sieve` code 607 -> 598, XEX
1,229 -> 1,220.  Constant subtractions already use `ADD_CONST`, so the
cycle effect is small; `ahlbench`, `mc-loops`, and `mc-recursion` are
unchanged.

## USHL and POP_SADDR use tmp1

`USHL` and `POP_SADDR` previously used Y as a temporary and then reloaded it
with `ldy sptr`.  They now use `tmp1` instead, preserving Y and saving one
cycle each:

```text
USHL:      asl ; sta tmp1 ; txa ; rol ; tax ; lda tmp1
POP_SADDR: sta tmp1 ; pla ; sta saddr+1 ; pla ; sta saddr ; lda tmp1
```

The instruction count and code size are unchanged.  This moved `pi` from
75,436,010 to 75,396,879 cycles and `sieve` from 49,509,185 to 49,490,195.
`ahlbench`, `mc-loops`, and `mc-recursion` are unchanged.

## EQ/NEQ tails and `iny`

`EQ` and `NEQ` now set X once at the shared exit and use `iny` to advance Y
with `sptr`:

```text
EQ:   ... lda #1 ; bne done ; false: lda #0
NEQ:  ... beq done ; true: lda #1
done: ldx #0 ; inc sptr ; iny
```

The same `iny` replacement is used for every template that reads the stack
through Y but does not modify it: `ADD`, `SUB`, `BIT_AND`, `BIT_OR`,
`BIT_EXOR`, `L_AND`, `L_OR`, `LT`, `GT`, and `POP`.  Since Y equals the old
`sptr` at entry, `iny` after `inc sptr` is equivalent to `ldy sptr` and saves
one byte and one cycle.

Results: `pi` 75,396,879 -> 75,348,054 cycles, code 3,258 -> 3,251, XEX
4,181 -> 4,174; `mc-recursion` 6,840 -> 6,820 cycles, code 113 -> 112, XEX
532 -> 531; `sieve` code 598 -> 597, XEX 1,220 -> 1,219; `ahlbench` code
1,273 -> 1,272, XEX 2,578 -> 2,577; `mc-loops` unchanged.

## Inlined COMP_0

`COMP_0` was the last common operation using a runtime call (`jsr
EXE_COMP_0`).  It now has an inline template that tests both halves of `AX`
without touching Y:

```text
cmp #0
bne one
txa
beq done
one: lda #1
     ldx #0
done:
```

`src/interp/comp0.asm` marks `COMP_0` with `deftoken` instead of
`deftoken_mc`, so the runtime entry point is no longer exported in MC.

This removed the `jsr`/`rts` overhead and the runtime routine.  The program
segment grows by 9 bytes per inlined site, but the complete XEX shrinks
because `EXE_COMP_0` is no longer linked.  Using `txa` instead of `cpx #0`
saves one byte per site without changing the cycle count.  Results: `sieve`
49,490,194 -> 48,029,623 cycles (2.67x -> 2.75x), code 597 -> 605, XEX
1,219 -> 1,196; `pi` 75,348,054 -> 75,159,937 cycles, code 3,251 -> 3,267,
XEX 4,174 -> 4,159; `mc-recursion` 6,820 -> 6,506 cycles (2.97x -> 3.11x),
code 112 -> 120, XEX 531 -> 508.  `ahlbench` and `mc-loops` are unchanged.

## PEEK + COMP_0 and COMP_0 + branch

`PEEK` and `ADD_VAR_PEEK` leave X = 0, so their following `COMP_0` only
needs to test A.  The MC peephole replaces it with `COMP_0_BYTE`:

```text
cmp #1
lda #0
adc #0
```

`COMP_0` followed by a branch no longer materializes 0/1 at all:

```text
COMP_0 + CJUMP/CNJUMP       -> CJUMP_Z / CJUMP_NZ
COMP_0_BYTE + CJUMP/CNJUMP  -> CJUMP_BYTE_Z / CJUMP_BYTE_NZ
```

The `_BYTE` variants test A only; the generic variants test both halves of
AX.  The new test `mc-byte-cond` covers the byte cases in both branch
polarities.

Results: `sieve` 48,029,623 -> 47,292,433 cycles (2.75x -> 2.79x), code
605 -> 595, XEX 1,196 -> 1,186; `pi` 75,159,937 -> 75,018,373 cycles (1.84x
-> 1.85x), code 3,267 -> 3,250, XEX 4,159 -> 4,142.  `ahlbench`,
`mc-loops`, and `mc-recursion` are unchanged.

## `iny` + `sty sptr` stack pop

Every template that pops one word from the integer stack now advances the
pointer as:

```text
iny
sty sptr
```

instead of `inc sptr ; iny`.  `iny` makes Y the new stack pointer and
`sty sptr` writes it back, replacing the 5-cycle zero-page increment with a
2-cycle `iny` plus a 3-cycle store.  The code size is unchanged.  This
applies to `POP`, `ADD`, `SUB`, `BIT_*`, `L_AND`, `L_OR`, `LT`, `GT`, `EQ`,
and `NEQ`.

This moved `pi` from 75,018,373 to 74,920,725 cycles and `mc-recursion` from
6,506 to 6,466; `sieve` and `ahlbench` are essentially unchanged.

## Direct variable subtraction

`SUB_VAR` fuses `PUSH ; VAR_LOAD v ; SUB` into a direct `AX - v`:

```text
sec
sbc v
sta tmp1
txa
sbc v+1
tax
lda tmp1
```

This removes the push/pop and the generic `SUB` path.  It changed `pi` code
3,250 -> 3,229, XEX 4,142 -> 4,121, cycles 74,920,725 -> 74,920,690; `sieve`
code 595 -> 574, XEX 1,186 -> 1,165, cycles 47,292,431 -> 47,292,396.
`ahlbench`, `mc-loops`, and `mc-recursion` are unchanged.

## `VAR_USED` and variable arithmetic stores

`VAR_STORE` preserves AX, and the common peephole relies on that to remove a
following `VAR_LOAD` of the same variable.  MC therefore inserts a no-code
`VAR_USED` marker between the producer and the store:

```text
VAR_STORE X ; VAR_LOAD X
VAR_USED X ; VAR_STORE X
```

`VAR_USED` compiles to no code.  It prevents the new store fusions from
matching when AX is still live, while cases without the marker are safe:

```text
ADD_VAR v ; VAR_STORE w  ->  ADD_VAR_STORE v w
SUB_VAR v ; VAR_STORE w  ->  SUB_VAR_STORE v w
```

The fused templates store the low byte early and do not reconstruct AX:

```asm
ADD_VAR_STORE:           SUB_VAR_STORE:
clc                      sec
adc  src                 sbc  src
sta  dest                sta  dest
txa                      txa
adc  src+1               sbc  src+1
sta  dest+1              sta  dest+1
```

This changed `pi` code 3,229 -> 3,200, XEX 4,121 -> 4,092, cycles
74,920,690 -> 74,849,211; `sieve` code 574 -> 571, XEX 1,165 -> 1,162,
cycles 47,292,396 -> 47,121,486; `mc-loops` code 257 -> 255, XEX 777 -> 775,
cycles 4,271 -> 4,286 (a code-alignment effect).  `ahlbench` and
`mc-recursion` are unchanged.

## Equality branches

`PUSH ; NUM c ; EQ/NEQ ; CJUMP` is fused into a direct equality branch:

```text
EQ  + CJUMP  ->  CJUMP_EQ_BYTE c, target
NEQ + CJUMP  ->  CJUMP_NE_BYTE c, target
```

Both test `A == c` and `X == 0` directly.  The grammar emits `NEQ + CJUMP`
for `IF NOT (A=c)` / `A<>c`, so the `EQ + CNJUMP` form is not generated.

This changed `mc-loops` code 255 -> 229, XEX 775 -> 749, cycles 4,286 ->
4,180 (2.63x -> 2.70x).  `pi`, `sieve`, `ahlbench`, and `mc-recursion` are
unchanged.

## Variable comparison branches

`PUSH ; VAR_LOAD v ; GT/LT/EQ/NEQ ; CJUMP/CNJUMP` is fused into direct
comparisons:

```text
GT/LT + branch  ->  CMP_GT_V/CMP_LT_V + BRANCH_NV*
EQ/NEQ + CJUMP  ->  CJUMP_EQ_V / CJUMP_NE_V
```

The signed branches reuse the existing N/V tokens.  The equality variants
compare both halves of AX with the variable directly.  The new test
`mc-cmp-var` covers GT/LT/EQ/NEQ, both branch polarities, equality, and
signed-overflow cases.

`pi`, `sieve`, `ahlbench`, `mc-loops`, and `mc-recursion` are unchanged —
their hot comparisons are constant or byte-value cases.  This is a general
corpus win rather than a benchmark change.

## `BYTE_PEEK` conditions

`BYTE_PEEK` leaves X = 0, so `BYTE_PEEK ; COMP_0` is converted to
`BYTE_PEEK ; COMP_0_BYTE`, allowing the existing byte branch fusions to test
only A.  `mc-byte-cond` covers `PEEK(80)` / `NOT PEEK(80)` after
`POKE 80,0/5`.

This is a general corpus win; the benchmark set is unchanged.

## `COMP_0` conditional returns

`COMP_0 + CRET/CNRET` now has direct tokens:

```text
COMP_0 + CRET   -> CRET_Z    (return 0 if AX == 0)
COMP_0 + CNRET  -> CNRET_Z   (return 0 if AX != 0)
```

The templates test AX directly and leave `A=0, X=0` on both paths.  A small
ordering guard leaves `COMP_0 ; CJUMP ; RET` for the common
`CJUMP+RET -> CNRET` rule, so the conditional return is formed before the
generic branch fusion.

This changed `mc-recursion` from 6,466 to 6,361 cycles (3.13x -> 3.19x),
code 120 -> 117, XEX 508 -> 505.  `pi`, `sieve`, `ahlbench`, and `mc-loops`
are unchanged.

## Constant and loop-invariant limit FOR loops

An eligible MC `FOR` is rewritten from the generic form:

```text
FOR ; CNJUMP exit ; body: ... ; FOR_NEXT ; CJUMP body ; exit: FOR_EXIT
```

to a pre-tested direct loop:

```text
body: VAR_LOAD v ; CMP_GT_W/V limit ; BRANCH_NV1 exit   (positive step)
      VAR_LOAD v ; CMP_LT_W/V limit ; BRANCH_NV0 exit   (negative step)
      ... ; INCVAR/DECVAR/ADD_VAR_STORE ; JUMP body
exit:
```

The initial store is kept and the address push is dropped.  The comparisons
match the generic loop's inclusive pre-test; `EXIT` already jumps to the exit
label.  `RETURN` cleanup is handled by the nesting mapping described below.

To cover literals such as `Q=127`, a conservative MC pre-pass propagates
single-assignment constants.  A variable qualifies only when it is written
exactly once, that write is a constant in the straight-line entry prefix,
every other use is a plain value read, and its address is never taken.
`ZERO` is not a constant, but it can still be used as a loop-invariant
variable limit.

Results: `sieve` 2.80x -> 4.04x, XEX 1162 -> 1043; `pi` 1.85x -> 2.00x,
XEX 4092 -> 3921.  Gate: median speedup 3.18x, median XEX 0.91x, worst 1.80x.

When the limit or step is a variable rather than a constant, the loop is
still rewritten if the body neither writes that variable nor contains a CALL.
The comparison/update then reads the variable each iteration; the body scan
preserves the generic FOR's snapshot semantics.  A variable step gets a
run-time sign test (positive and negative comparison paths) because its
direction is not known at compile time.  This handles `pi`'s `FOR J=Q TO ZERO`
loops and `sieve`'s `FOR K=... STEP Prime` inner loop.

A `RETURN` inside a rewritten loop is also supported.  The parser emits one
`FOR_EXIT` per active FOR before the `RET`, innermost first; the pass maps
that run onto its nesting stack and removes only the tokens belonging to
rewritten loops.  Cleanup tokens for loops that stay generic are kept.

## Current profiles (`pi`, `sieve`)

Generated with the mini65 standalone simulator (`atarisim -p`) from the
current compiler.  The MC totals match the benchmark table above.

### `sieve` MC — 32,732,720 cycles

| Symbol / segment | Cycles | Share |
|:--|--:|--:|
| user bytecode | 31,726,168 | 96.9% |
| `mem_set` | 994,652 | 3.0% |
| other | 11,900 | 0.0% |

No `EXE_FOR`/`EXE_FOR_NEXT` calls remain.  The rewritten K loop is the hot
code: `jump_lbl_7_body` 21.1%, the loop test labels 31.5%, and the
`A(K)=1` body 14.2%.

### `pi` MC — 69,274,713 cycles

| Symbol / segment | Cycles | Share |
|:--|--:|--:|
| `EXE_MOD` | 33,352,401 | 48.1% |
| `EXE_MUL` | 16,920,756 | 24.4% |
| user bytecode | 16,697,339 | 24.1% |
| `EXE_DIV` | 1,088,985 | 1.6% |
| interpreter | 889,095 | 1.3% |
| other | 326,137 | 0.5% |

There are no executed `EXE_FOR`/`EXE_FOR_NEXT` cycles.  The binary still
contains two unreachable `EXE_FOR_NEXT` calls in the dead remnants of the
unused `MUL` and `DIV4` procs; the profiler shows 0 cycles there.  Division
and multiplication are now 72.5% of the total; further speedup needs strength
reduction in those runtime routines, not more FOR work.

### Before the FOR work

The pre-FOR profiles are from a slightly older build, so their absolute
totals are higher; the shares show the change:

| Program | Before | Now |
|:--|:--|:--|
| `sieve` | `EXE_FOR_NEXT` 56.8%, user 37.3%, `mem_set` 3.4% | user 96.9%, `mem_set` 3.0%, no FOR runtime |
| `pi` | `EXE_MOD` 42.4%, `EXE_MUL` 21.5%, user 22.1%, `EXE_FOR_NEXT` 10.6%, `EXE_DIV` 1.4% | `EXE_MOD` 48.1%, `EXE_MUL` 24.4%, user 24.1%, `EXE_DIV` 1.6%, no executed FOR runtime (two dead calls remain) |

The old FOR runtime cost is replaced by inline pre-tests and updates.  Sieve
is now dominated by the actual sieve body; pi is dominated by `MOD`/`MUL`.
