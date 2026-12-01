# Profiling the native FBC compiler

This procedure profiles the **command-line FBC compiler itself** while it
compiles every `samples/**/*.bas` and `testsuite/tests/**/*.bas` source.  It is
useful for finding compiler paths that the current corpus never executes.  It
is different from profiling a generated XEX; for generated-program benchmarks,
see [MC performance](mc-performance.md).

## Build

Build both native compiler variants and their maps/labels:

```sh
make build/bin/fbc.xex build/bin/fbci.xex
```

The FP and INT compilers must be profiled separately because their linked
addresses and layouts differ.

## Run one merged corpus profile

Run this from the repository root.  It writes only below a fresh temporary
directory and prints the selected output path.

```sh
set -eu
ROOT=$PWD
OUT=${OUT:-$(mktemp -d "${TMPDIR:-/tmp}/fb-mc-profile.XXXXXX")}
SIM=$ROOT/testsuite/mini65/build/atarisim
mkdir -p "$OUT"
echo "profile output: $OUT"

run_variant()
{
    variant=$1
    compiler=$2
    labels=$3
    dir=$OUT/$variant
    mkdir -p "$dir/src" "$dir/log"
    find samples testsuite/tests -type f -name '*.bas' |
        LC_ALL=C sort > "$dir/sources.txt"
    : > "$dir/status.tsv"

    n=0
    while IFS= read -r src; do
        n=$((n + 1))
        base=$(printf 'p%04d' "$n")
        LC_ALL=C tr '\n' '\233' < "$ROOT/$src" > "$dir/src/$base.atb"
        rm -f "$dir/src/$base.xex"

        rc=0
        timeout 90s "$SIM" -d -b -o noeditor -R "$dir/src" \
            -P "$dir/profile.bin" "$ROOT/$compiler" \
            "$base.atb" "$base.xex" < /dev/null \
            > "$dir/log/$base.out" 2> "$dir/log/$base.err" || rc=$?
        made=no
        if [ -f "$dir/src/$base.xex" ]; then
            made=yes
        fi
        cycles=$(sed -n 's/^Total cycles: //p' "$dir/log/$base.err" | tail -1)
        printf '%s\t%s\t%s\t%s\t%s\n' \
            "$n" "$src" "$rc" "$made" "${cycles:-0}" >> "$dir/status.tsv"
    done < "$dir/sources.txt"

    : > "$dir/src/empty.atb"
    "$SIM" -b -o noeditor -R "$dir/src" -P "$dir/profile.bin" \
        -p "$dir/merged.txt" -l "$ROOT/$labels" \
        "$ROOT/$compiler" empty.atb empty.xex < /dev/null \
        > "$dir/log/empty.out" 2> "$dir/log/empty.err" || true
    printf '%s sources=%s\n' "$variant" "$n" > "$dir/summary.txt"
}

run_variant fp build/bin/fbc.xex build/bin/fbc.lbl
run_variant int build/bin/fbci.xex build/bin/fbci.lbl
```

`timeout` is GNU coreutils; omit it or use `gtimeout` on systems without it.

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

Important details:

- `tr` converts host LF to Atari EOL (`$9B`) before the compiler reads a file.
- The emulated DOS filesystem truncates long names, so the loop uses short
  `p0001.atb`/`p0001.xex` names and keeps the real source path in `status.tsv`.
- `-P profile.bin` merges execution counts across all compiler runs.
- `-p merged.txt -l labels` emits the symbolic instruction report.
- Compile-error and target-specific sources are intentional.  A nonzero status
  or missing XEX is recorded, not treated as a profiling failure.  Compare
  `status.tsv` between revisions to detect changed compile behavior.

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
