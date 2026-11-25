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
sieve is 18.3 s at the nominal NTSC clock, but **19.9 s** at the effective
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
| **FastBasic MC** | **1.10x** | **19.9 s** |
| FastBasic bytecode | 4.45x | 80.1 s |
| FastBasic 4.0 FBI (2020) | 6.29x | ~113 s |
| Turbo-BASIC XL compiled | 16.8x | ~303 s |
| Turbo-BASIC XL interpreted | 45.9x | ~827 s |
| Atari BASIC | 133.6x | ~40 min |

The classic absolute results agree with the table:

- 6502 assembly: **10 s**
- Action!: **12.2 s** with ANTIC off, **17.9 s** with ANTIC on, **18 s**
  in the Hi-Res/Byte result
- **FastBasic MC: 19.9 s** (DMA off)
- Atari BASIC: **38-55 minutes** for 10 passes, depending on the version and
  whether the screen is on

So FastBasic MC is:

- about **10% slower than Action!** and about 6% slower than the optimized
  Advan BASIC compiler;
- about **1.7-1.8x slower than optimized CC65/Mad Pascal**;
- about **2-2.5x slower than MADS/assembly**;
- about **4x faster than FastBasic's bytecode mode**;
- about **15x faster than compiled Turbo-BASIC XL**;
- about **42x faster than interpreted Turbo-BASIC XL**;
- roughly **115-165x faster than Atari BASIC** on the 10-pass benchmark
  (classic 38-55 min versus 19.9 s; the 2020 table's ratio is about 120x).

## Cross-machine 6502 context

Published Byte Sieve times (wall clock on the original machines).  The C64,
Apple II and BBC numbers are different machines/implementations, so they are
context rather than a controlled experiment.

| Machine | Clock | Implementation | Time |
|:--|--:|:--|--:|
| Atari 800 | 1.79 MHz | assembly | 10 s |
| Atari 800 | 1.79 MHz | Action! | 12.2-18 s |
| **Atari 800** | **1.79 MHz** | **FastBasic MC** | **19.9 s** |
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
| **Atari FastBasic MC** | **32.7 M** |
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
about **1.8x** the cycles of Atari CC65, **2-2.5x** the cycles of the Atari
assembly/MADS results, and about **3.8x** the cycles of Oscar64.  In
wall-clock terms the Atari's 1.79 MHz clock makes FastBasic MC competitive
with a 1 MHz C64 C compiler and standard Apple II assembly, and faster than
BBC BASIC on a 2 MHz BBC Micro.

## Interpretation

FastBasic MC is no longer an interpreter-class performer.  On the same Atari
and the same 10-iteration Byte Sieve it sits at Action!/optimized-Advan BASIC
level:

- roughly **20 s** with DMA off, versus **18 s** for Action! and **10 s** for
  hand-written 6502 assembly;
- roughly **2x** the cycles of optimized 6502 C/assembly (1.8-2.5x), which is
  the normal gap between a generated-code BASIC compiler and hand-tuned code;
- far ahead of the classic BASIC interpreters: compiled Turbo-BASIC XL is
  about 15x slower, interpreted Turbo-BASIC XL about 42x slower, and Atari
  BASIC about 115-165x slower on the 10-pass benchmark (the 2020 table's
  ~40 min result implies about 120x).

The current MC profile shows why the remaining gap is small and bounded:
sieve is 96.9% user bytecode and has no executed `EXE_FOR_NEXT`; the hot code
is the actual array/loop body, not interpreter dispatch.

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
