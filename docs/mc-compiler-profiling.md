# Profiling the native FBC compiler

This procedure profiles the **command-line FBC compiler itself** while it
compiles every `samples/**/*.bas` and `testsuite/tests/**/*.bas` source, plus
the synthetic compiler invocations from `tools/check-mc-xex.sh` (error paths,
filename prompts, line limits, and capacity overflows).  It is useful for
finding compiler paths that the current corpus never executes.  It is
different from profiling a generated XEX; for generated-program benchmarks,
see [MC performance](mc-performance.md).

Editor tests have no `.bas` source; they exercise the IDE and are therefore not
compiler inputs.  Everything else that invokes the native compiler is covered.

## Build

Build both native compiler variants and their maps/labels:

```sh
make build/bin/fbc.xex build/bin/fbci.xex
```

The FP and INT compilers must be profiled separately because their linked
addresses and layouts differ.

## Run one merged corpus profile

A reusable script is provided:

```sh
tools/profile-mc.sh              # profile both FP and INT
tools/profile-mc.sh fp           # profile only FP
OUT=/path/to/output tools/profile-mc.sh int
```

It writes, per variant, `merged.txt`, `merged-gaps.txt`,
`merged-all-gaps.txt`, `profile.bin`, `status.tsv`, `summary.txt`, and
per-source logs under `$OUT/<variant>/`.  The annotated files insert gap
markers between executed instructions; `merged-gaps.txt` limits the marked
gaps to `GAP_MAX` bytes, while `merged-all-gaps.txt` marks every gap
including segment boundaries.  `OUT` defaults to a fresh temporary directory
and is printed when the run starts.

Useful environment variables:

- `OUT` - output directory.
- `ATARISIM` - emulator path.
- `COMPILER_FP`, `COMPILER_INT` - compiler executables.
- `LABELS_FP`, `LABELS_INT` - label files for the merged report.
- `TIMEOUT` - per-compile timeout in seconds (default 90; `0` disables).
- `SOURCE_LIST` - file with one source path per line, relative to the repo root
  or absolute; useful for a quick partial profile.
- `PYTHON` - Python interpreter for the gap annotator (default `python3`).
- `ANNOTATE` - set to `0` to skip the annotated reports.
- `GAP_MAX` - maximum gap size marked in `merged-gaps.txt` (default `0x1000`).
- `PROFILE_MC_XEX` - set to `0` to skip the `check-mc-xex` compiler cases
  (default `1`).  The summary records their count as `xex_cases`.

Important details:

- `tr` converts host LF to Atari EOL (`$9B`) before the compiler reads a file.
- The emulated DOS filesystem truncates long names, so the loop uses short
  `p0001.atb`/`p0001.xex` names and keeps the real source path in `status.tsv`.
- `-P profile.bin` merges execution counts across all compiler runs.
- `-p merged.txt -l labels` emits the symbolic instruction report.
- Compile-error and target-specific sources are intentional.  A nonzero status
  or missing XEX is recorded, not treated as a profiling failure.  Compare
  `status.tsv` between revisions to detect changed compile behavior.

## Debug: catch code generation calling into CODE

The native compiler writes generated code over its `CODE` segment. No `CODE`
routine may be called once that staging starts. Two opt-in debug builds poison
the whole `CODE` segment with `BRK` after all analysis and before code
generation:

```sh
make build/bin/fbc-zerocode.xex      # floating point
make build/bin/fbci-zerocode.xex     # integer
```

Run one exactly like the normal compiler. If code generation still calls a
`CODE` routine, the emulator stops with `BRK instruction executed at address
$...`; resolve the address with the generated `.lbl` file. The poison also
clears the label/fix overlays, which `mc_gen_code` reinitializes. These are
diagnostic builds only and are not part of the default target.

## Worked example: DATA backpatch

A merged report can expose a redundant reload directly.  In
`mc_backpatch_data`, the profiler marked `LDA tmp1` as having no useful work:
`A` still contains the saved low byte after `STA tmp1`, and `STX` does not
change it.  The high byte can likewise come from `TXA` instead of reloading
`tmp1+1`:

```asm
; Before
sta     tmp1
stx     tmp1+1
clc
lda     tmp1
adc     #3
sta     tmp2
lda     tmp1+1
adc     #0
sta     tmp2+1

; After
sta     tmp1
stx     tmp1+1
clc
adc     #3
sta     tmp2
txa
adc     #0
sta     tmp2+1
```

The final `ADC #0` was also marked as having no useful work, but it is required
when `ADC #3` carries into the next page.  `testsuite/tests/data-backpatch-carry.bas`
adds padding so the real compiler reaches this routine with a saved operand
address ending in `$FD`.  Removing the high-byte `ADC #0` makes that test fail
with an internal compiler error, while the correct code compiles and runs in
the native INT/FP MC and cross-compiler modes.

This is the intended use of the profile: annotations identify candidate hot
spots, and targeted tests distinguish real redundancy from conditions the
current corpus simply never reaches.

## Find code the corpus did not execute

`merged.txt` lists executed instruction addresses and cycle counts.  Compiler
code absent from that report is a candidate for an unexercised path, not proof
that it is dead.

For an exhaustive address comparison:

1. Read the linked segment starts from the `Segment list` in
   `build/bin/fbc.map` or `build/bin/fbci.map`.
2. Read each object's segment offset and size from the map's `Modules list`.
3. Read instruction-start rows from the ca65 listings under
   `build/obj/mc-comp/` and `build/obj/mc-comp-fp/`.
4. Convert each listing address to its linked address:

   ```text
   linked = segment_run_start + module_segment_offset + listing_address
   ```

5. Restrict the comparison to compiler-owned segments: `INTERP`, `RUNTIME`,
   `CODE`, and `MCGEN`.  OS/DOS ROM activity is not compiler coverage.
6. Subtract the executed addresses from `merged.txt`.  The remaining instruction
   starts are the unexecuted candidates.  Use the listing source text and the
   `.lbl` symbols to map them back to routines.

Raw addresses move whenever the compiler size changes.  Compare source-mapped
instructions between revisions rather than comparing address columns directly,
and regenerate the map, labels, and listings for every build.

## Treat layout-driven profile changes as noise

A smaller instruction sequence can still make the profile slower purely because
the linked code moved and a hot branch now crosses a page.  It can also become
faster for the same reason.  These changes are not stable: the next size
reduction moves the code again.

Therefore:

- accept a correct size optimization even when the immediate profile regresses
  slightly;
- do not add padding or NOPs just to restore the previous profile;
- use the profile to find large, repeatable hot spots and unexecuted paths, not
  to rank small code-size changes;
- re-measure after several related optimizations, rather than after every
  layout shift.

The FOR failure-branch inversion is an example.  It appeared to regress in one
layout and improved both FP and INT profiles after later cleanups.  Optimizing
for the earlier layout would have discarded bytes for a temporary effect.

A zero-count path should be removed only after control-flow proof or a targeted
test.  Error handling, unsupported syntax, rare runtime targets, and capacity
limits are often absent from an otherwise broad corpus.
