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
| `sieve` | 132079174 | 53038749 | 2.49x | 196 | 667 | 3.40x | 1146 | 1293 | 1.13x |
| `pi` | 138579450 | 78393311 | 1.77x | 832 | 4226 | 5.08x | 2183 | 5153 | 2.36x |
| `ahlbench` | 229718612 | 228343587 | 1.01x | 420 | 1363 | 3.25x | 1937 | 2674 | 1.38x |
| `mc-loops` | 11275 | 4585 | 2.46x | 69 | 294 | 4.26x | 967 | 844 | 0.87x |
| `mc-recursion` | 20264 | 8646 | 2.34x | 43 | 196 | 4.56x | 714 | 615 | 0.86x |

`ahlbench` is the dedicated FP benchmark test.  `sieve` and `pi` are the
integer samples; `mc-loops` and `mc-recursion` are the new MC tests.

## Corpus code-size check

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

## Gate (section 7 of the plan)

| Criterion | Required | Measured | Result |
|:----------|:---------|:---------|:-------|
| Non-skipped tests | all pass | 171/171 (int+fp) | pass |
| Median speedup | >= 2.0x | 2.34x | pass |
| Median code size (BYTECODE segment) | <= 2.5x | 3.49x | **fail** |
| Worst code size (BYTECODE segment) | <= 4x | 7.95x | **fail** |
| Shim usage | 0 | 0 | pass |
| Total XEX size (alternative metric) | - | median 1.13x, worst 2.36x | would pass |

**Decision: no-go for Stage 7 under the written size gate.**  Stages 1-6 are
complete and useful; Stage 7 (Atari-hosted MC compiler) is not started.

## Interpretation

- Control-flow-heavy programs (loops, recursion, sieve) reach 2.3-2.5x:
  MC removes the interpreter loop and the per-routine JMP/RTS.
- Floating-point and division-heavy programs are limited by the runtime
  routines themselves, not dispatch: `ahlbench` is 1.01x and `pi` 1.77x.
- The MC code is larger because each token is at least one `jsr` (3 bytes) or
  a template, versus one byte in bytecode.  Total XEX size is close to
  bytecode (median 1.13x, worst 2.36x) because the JUMPTAB and the
  self-modifying interpreter are removed.
- The 2.5x median BYTECODE-segment gate would require a different encoding
  (for example a 2-byte threaded-code call or shared subroutines), not just
  template tuning.

## Reproduce

```sh
make -j8
make test
make test-mc
tools/mc-report.sh
tools/check-mc-operands.sh
```
