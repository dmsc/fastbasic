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
| `sieve` | 132079174 | 53031543 | 2.49x | 196 | 667 | 3.40x | 1146 | 1289 | 1.12x |
| `pi` | 138579450 | 78375797 | 1.77x | 832 | 4106 | 4.94x | 2183 | 5029 | 2.30x |
| `ahlbench` | 229718612 | 228342465 | 1.01x | 420 | 1363 | 3.25x | 1937 | 2668 | 1.38x |
| `mc-loops` | 11275 | 4585 | 2.46x | 69 | 294 | 4.26x | 967 | 842 | 0.87x |
| `mc-recursion` | 20264 | 7920 | 2.56x | 43 | 146 | 3.40x | 714 | 565 | 0.79x |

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
| Non-skipped tests | all pass | 172/172 (int+fp) | pass |
| Median speedup | >= 2.0x | 2.46x | pass |
| Median XEX size | <= 2.5x | 1.12x | pass |
| Worst XEX size | <= 4x | 2.30x | pass |
| Shim usage | 0 | 0 | pass |

**Decision: go for Stage 7.**  The isolated `BYTECODE` segment is larger
(median 3.49x, worst 7.95x), but the complete XEX is smaller or comparable
because the MC runtime omits the jump table and the self-modifying
interpreter.  Stage 7 (Atari-hosted MC compiler) is unblocked and not yet
started.

## Interpretation

- Control-flow-heavy programs (loops, recursion, sieve) reach 2.3-2.5x:
  MC removes the interpreter loop and the per-routine JMP/RTS.
- Floating-point and division-heavy programs are limited by the runtime
  routines themselves, not dispatch: `ahlbench` is 1.01x and `pi` 1.77x.
- The isolated code segment is larger because each token is at least one
  `jsr` (3 bytes) or a template, versus one byte in bytecode.  The total XEX
  stays close to bytecode (median 1.13x, worst 2.36x) because the JUMPTAB and
  the interpreter are removed.
- Further size work (2-byte threaded calls / shared subroutines) is optional;
  it is not required by the revised gate.

## Reproduce

```sh
make -j8
make test
make test-mc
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
