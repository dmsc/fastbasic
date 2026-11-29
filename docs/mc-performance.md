# MC performance: the Byte Sieve on 6502 machines

Reference: `docs/mc-measurements.md`, `docs/mc-progress.md`.
Benchmark: `samples/int/sieve.bas` (Gilbreath/Byte Sieve, odd-only array,
10 iterations, 1899 primes).

## Effective Atari clock

The 6502 nominal clocks are 1.7897725 MHz (NTSC) and 1.7734475 MHz (PAL), but
memory refresh steals cycles.  With DMA off, the Altirra Hardware Reference
Manual gives the effective rates:

| Mode | Effective cycles/second |
|:--|--:|
| NTSC | 1,648,475 |
| PAL | 1,633,438 |

That is about 92.1% of the nominal clock, i.e. roughly 8.6% more wall time
than a naive cycles / nominal-clock conversion.  For example, the current MC
sieve is 14.1 s at the nominal NTSC clock, but **15.3 s** at the effective
DMA-off rate.  The cycle counts below are CPU cycles and do **not** include
the additional cost of ANTIC DMA when the screen is enabled.

Source: Altirra Hardware Reference Manual,
<https://www.virtualdub.org/downloads/Altirra%20Hardware%20Reference%20Manual.pdf>.

## Current FastBasic numbers

The MC figure is from `tools/mc-report.sh`; bytecode is the same program on
the interpreter.

| Metric | NTSC | PAL |
|:--|--:|--:|
| MC cycles | 25,297,507 | 25,297,507 |
| MC wall time, DMA off | **15.35 s** | **15.49 s** |
| MC per iteration | 1.53 s | 1.55 s |
| Bytecode cycles | 132,079,174 | 132,079,174 |
| Bytecode wall time, DMA off | 80.12 s | 80.86 s |
| Bytecode per iteration | 8.01 s | 8.09 s |
| MC speedup over bytecode | 5.22x | 5.22x |

The current MC output is therefore about **15.3 seconds** for the classic
10-iteration Byte Sieve when the cycle count is converted at the effective
DMA-off rate.  The sample itself does not disable DMA; with the screen
active, real-hardware time will be higher.

## Same-machine Atari comparison

The AtariAge 2020 SIEVE table gives timer ticks for the same benchmark.  The
rows below are normalised to the classic Action! result of 18 s
(`Action! = 1003 ticks` in that table).  The original table also has a faster
746-tick Action! result; the 1003-tick value is used because it matches the
published 18 s figure.

| Implementation | Relative to Action! | Estimated time |
|:--|--:|--:|
| MADS assembly (opt) | 0.44x | ~7.9 s |
| CC65 C (opt) | 0.60x | ~10.8 s |
| Mad Pascal (opt) | 0.64x | ~11.6 s |
| Millfork (opt) | 0.70x | ~12.6 s |
| Mad Pascal (standard) | 0.74x | ~13.3 s |
| Action! | 1.00x | 18.0 s |
| Advan BASIC (opt) | 1.05x | ~18.8 s |
| **FastBasic MC** | **0.85x** | **15.3 s** |
| FastBasic bytecode | 4.45x | 80.1 s |
| FastBasic 4.0 FBI (2020) | 6.29x | ~113 s |
| Turbo-BASIC XL compiled | 16.8x | ~303 s |
| Turbo-BASIC XL interpreted | 45.9x | ~827 s |
| Atari BASIC | 133.6x | ~40 min |

The classic absolute results agree with the table:

- 6502 assembly: **10 s**
- Action!: **12.2 s** with ANTIC off, **17.9 s** with ANTIC on, **18 s**
  in the Hi-Res/Byte result
- **FastBasic MC: 15.3 s** (DMA off)
- Atari BASIC: **38-55 minutes** for 10 passes, depending on the version and
  whether the screen is on

So FastBasic MC is:

- about **15% faster than Action!** and about **23% faster than the optimized
  Advan BASIC compiler**;
- about **1.2-1.4x slower than optimized CC65/Mad Pascal**;
- about **1.5-1.9x slower than MADS/assembly**;
- about **5.2x faster than FastBasic's bytecode mode**;
- about **20x faster than compiled Turbo-BASIC XL**;
- about **54x faster than interpreted Turbo-BASIC XL**;
- roughly **150x faster than Atari BASIC** on the 10-pass benchmark
  (classic 38-55 min versus 15.3 s; the 2020 table's ratio is about 120x).

## Cross-machine 6502 context

Published Byte Sieve times (wall clock on the original machines).  The C64,
Apple II and BBC numbers are different machines/implementations, so they are
context rather than a controlled experiment.

| Machine | Clock | Implementation | Time |
|:--|--:|:--|--:|
| Atari 800 | 1.79 MHz | assembly | 10 s |
| Atari 800 | 1.79 MHz | Action! | 12.2-18 s |
| **Atari 800** | **1.79 MHz** | **FastBasic MC** | **15.3 s** |
| C64 | ~1 MHz | Oscar64 C | 8.7 s |
| C64 | ~1 MHz | VBCC C | 13.5 s |
| C64 | ~1 MHz | LLVM-mos C | 18.8 s |
| C64 | ~1 MHz | cc65 C | 20.5 s |
| C64 | ~1 MHz | SDCC C | 20.8 s |
| C64 | ~1 MHz | Calypsi C | 21.2 s |
| Apple II | 1.023 MHz | assembly | 13.9 s |
| Apple II | 1.023 MHz | Pascal | 160 s |
| Apple II | 1.023 MHz | Applesoft BASIC | 2806 s |
| BBC Micro | 2 MHz | BBC BASIC | ~22-30 s |

Approximate cycle counts, using the effective Atari rate for Atari times and
the nominal clock for the other machines:

| Implementation | Cycles |
|:--|--:|
| Atari assembly | ~16.5 M |
| Atari Action! | ~29.7 M |
| **Atari FastBasic MC** | **25.3 M** |
| Atari CC65 (estimated from the 2020 table) | ~17.8 M |
| C64 Oscar64 | ~8.6 M |
| C64 VBCC | ~13.3 M |
| C64 LLVM-mos | ~18.5 M |
| C64 cc65 | ~20.2 M |
| Apple II assembly | ~14.2 M |
| Apple II Pascal | ~164 M |
| Apple II Applesoft BASIC | ~2.87 B |
| BBC Micro BBC BASIC | ~44-60 M |

The cycle view is the fairer language/compiler comparison: FastBasic MC uses
about **1.4x** the cycles of Atari CC65, **1.5-1.9x** the cycles of the Atari
assembly/MADS results, and about **2.9x** the cycles of Oscar64.  In
wall-clock terms the Atari's 1.79 MHz clock makes FastBasic MC competitive
with a 1 MHz C64 C compiler and standard Apple II assembly, and faster than
BBC BASIC on a 2 MHz BBC Micro.

## Interpretation

FastBasic MC is no longer an interpreter-class performer.  On the same Atari
and the same 10-iteration Byte Sieve it now sits between Action! and optimized
hand-written assembly:

- roughly **15.3 s** with DMA off, versus **18 s** for Action! and **10 s** for
  hand-written 6502 assembly;
- roughly **1.5-2x** the cycles of optimized 6502 C/assembly, which is the
  normal gap between a generated-code BASIC compiler and hand-tuned code;
- far ahead of the classic BASIC interpreters: compiled Turbo-BASIC XL is
  about 20x slower, interpreted Turbo-BASIC XL about 54x slower, and Atari
  BASIC roughly 150-215x slower on the 10-pass benchmark (the 2020 table's
  ~40 min result implies about 150x).

The current MC profile shows why the remaining gap is small and bounded: the
executed cycles are almost entirely user code and runtime; OS/editor overhead
is negligible, and the hot code is the actual array/loop body, not interpreter
dispatch.

## Current MC profile

For profiling the native FBC compiler over the complete test/sample corpus and
finding unexecuted compiler paths, see
[Profiling the native FBC compiler](mc-compiler-profiling.md).

The generated-program profile below is produced with the mini65 profiler:

```sh
atarisim -o cycletime -p sieve.perf build/tests-mc/sieve.xex
atarisim -o cycletime -p pi.perf    build/tests-mc/pi.xex
```

The profiler prints `(no useful work)` for executions where the instruction
changed no register, flag, stack, memory or normal PC-advance state.  This is
a dynamic no-op heuristic: it includes never-taken branches and `CLC` when
carry was already clear, so it overstates removable code.

| Program | Total cycles | No-op cycles | Share | No-op lines |
|:--|--:|--:|--:|--:|
| `sieve` | 25,297,501 | 1,014,403 | 4.01% | 34 |
| `pi` | 69,173,123 | 1,049,284 | 1.52% | 170 |

Almost all of this is in the program/runtime (the OS contributes 132 cycles
in `sieve` and 22,740 in `pi`).

Sieve's largest items:

| Cycles | Address | Instruction | Share | Note |
|--:|:--|:--|--:|:--|
| 337,960 | `$22B0` | `BMI` (never taken) | 1.34% | step-sign test of `VAR_FOR_CMP` |
| 299,980 | `$22F7` | `LDX #$00` | 1.19% | redundant `POKE` zeroing |
| 299,980 | `$2301` | `CLC` | 1.19% | 16-bit loop-update carry setup |
| 37,980 | `$228A` | `CLC` | 0.15% | loop setup |
| 37,980 | `$229F` | `CLC` | 0.15% | loop setup |

The `A(K)=1` store currently emits:

```asm
22F3  LDA #$01
22F5  LDX #$00      ; TOK_1 already set X = 0
22F7  LDX #$00      ; POKE sets X = 0 again
22F9  STA ($B0,X)
```

The second `LDX` is the one clear generated-code redundancy: fusing a constant
value with `POKE` would remove it, saving about 2 cycles and 2 bytes per store
(the full 1.19% item).  The step-sign `BMI` is inherent to a variable step;
hoisting it would require duplicating the loop variants for a ~1.3% gain.  The
`CLC` is statically required before the 16-bit update even though the profiler
observes carry already clear.

Pi's largest items are stores of unchanged array values
(`STA $0480,Y` and `STA $04A8,Y`, 168,865 cycles each) and floating-point
math flag/register operations (`CLC`, `TAX`, `ROL`).  These are data/algorithm
patterns and necessary math sequences, not an obvious code-generation bug.

Overall: the generated code has little dynamic no-op work — about 4% in the
sieve and 1.5% in the pi benchmark, with one actionable `POKE` fusion.

## Caveats

- The cycle counts are CPU cycles.  The wall times use the effective
  DMA-off rates above.  With ANTIC DMA enabled, a real Atari is slower; the
  FastBasic sample does not disable DMA, while the classic Action!/assembly
  measurements often do.
- The AtariAge 2020 rows are timer ticks, not seconds; the times are anchored
  to the classic Action! = 18 s result and are therefore approximate.  The
  table also contains a faster 746-tick Action! result, which would move the
  anchor by roughly 25%.
- The C64/Apple II/BBC rows use different compilers, Sieve implementations
  and clock/refresh conditions.  They are useful as an order-of-magnitude
  cross-machine context, not as a controlled head-to-head.
- The C64 C compiler times are from a ~1 MHz C64 (VICE); the Apple II values
  are from the Byte/Apple Assembly Line results; the BBC value is from a
  forum measurement that may include per-iteration output.
- The original Byte Sieve is odd-only and finds 1899 primes in 10 iterations.
  Results that find 1027/1028 primes use a different sieve variant and are
  not directly comparable.

## Sources

- Gilbreath, "A High-Level Language Benchmark", Byte, September 1981; and
  Gilbreath & Gilbreath, "Eratosthenes Revisited", Byte, January 1983.
- Hi-Res, May/June 1984, "Lights, Camera, ACTION!" (Atari BASIC/Action!/
  assembly times).
- ANALOG Computing, February 1984, Action! review (ANTIC off, 1899 primes).
- AtariAge SIEVE table (2020):
  <https://forums.atariage.com/topic/240919-mad-pascal/page/14/> and
  <https://forums.atariage.com/topic/306936-fastbasic-vs-assembly/>.
- C-Bench-64: <https://thred.github.io/c-bench-64/> and
  <https://github.com/thred/c-bench-64>.
- Apple Assembly Line, September 1985:
  <https://txbobsc.com/aal/1985/aal8509.html>.
- AtariAge, "BYTE sieve, some results" (BBC Master/BBC BASIC):
  <https://forums.atariage.com/topic/332462-byte-sieve-some-results/>.
- Altirra Hardware Reference Manual (effective DMA-off clock):
  <https://www.virtualdub.org/downloads/Altirra%20Hardware%20Reference%20Manual.pdf>.
- FastBasic measurements: `docs/mc-measurements.md`,
  `tools/mc-report.sh`, and the current MC profile.
