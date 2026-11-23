#!/bin/sh
#
# FastBasic - Fast basic interpreter for the Atari 8-bit computers
# Copyright (C) 2017-2026 Daniel Serpell
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 2 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License along
# with this program; if not, write to the Free Software Foundation, Inc.,
# 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.

# mc-report.sh: compare bytecode and MC speed/size on a benchmark set.
#
# Usage:
#   tools/mc-report.sh                 # print a Markdown table
#   tools/mc-report.sh > docs/mc-measurements.md
#
# Run from the repository root after building the compiler and MC libraries.
# The script uses fbtest's FBTEST_CYCLES output and measures the last cross
# XEX run (the integer variant when a test runs both int and fp).

set -eu

RUNTEST=build/bin/fbtest
TMP=${TMPDIR:-/tmp}/fastbasic-mc-report.$$
mkdir -p "$TMP"

# The sample benchmarks have no .chk, so fbtest writes their outputs under
# build/tests[ -mc]; remove those after the report (they are not test-suite
# artifacts).
clean_sample_outputs() {
    for n in sieve pi; do
        for d in build/tests build/tests-mc; do
            rm -f "$d/$n.asm" "$d/$n.atb" "$d/$n.o" "$d/$n.xex" \
                  "$d/$n.rom" "$d/$n.com" "$d/$n.output" "$d/$n.screen" \
                  "$d/.fbtest-manifest-$n"
        done
    done
}

trap 'clean_sample_outputs; rm -rf "$TMP"' EXIT HUP INT TERM

# Benchmark list: "name:source" where source is test or a sample path.
BENCH="sieve:samples/int/sieve.bas
pi:samples/int/pi.bas
ahlbench:samples/fp/ahlbench.bas
mc-loops:testsuite/tests/mc-loops.bas
mc-recursion:testsuite/tests/mc-recursion.bas"

# Samples that only exist under samples/int are picked up below; keep the
# list explicit to make the benchmark set stable.

cycles_for() {
    name=$1
    mode=$2
    outdir=$3
    tag=$4
    if [ "$mode" = mc ]; then
        FBTEST_MC=1 FBTEST_CYCLES=1 "$RUNTEST" "$tag" 2>/dev/null
    else
        FBTEST_CYCLES=1 "$RUNTEST" "$tag" 2>/dev/null
    fi | awk -v p="$outdir/$name.xex" '$1 == "CYCLES" && $2 == p { print $3 }' | tail -1
}

size_of() {
    [ -f "$1" ] && stat -c %s "$1" || echo "-"
}

# Link an object with a map and return the BYTECODE segment size.
code_size() {
    name=$1
    dir=$2
    target=$3
    lib=$4
    obj="$dir/$name.o"
    [ -f "$obj" ] || { echo "-"; return; }
    dirbase=$(printf '%s' "$dir" | tr '/' '_')
    map="$TMP/$name-$dirbase.map"
    xex="$TMP/$name-$dirbase.xex"
    if build/bin/ld65 -C compiler/fastbasic.cfg -m "$map" -o "$xex" "$obj" \
        "build/compiler/$lib" >/dev/null 2>&1; then
        awk '/Segment list:/ { s = 1 }
             s && $1 == "BYTECODE" { print $4; exit }' "$map" |
            sed 's/^0*//; s/^$/0/' |
            while read -r v; do printf '%d\n' "0x$v"; done
    else
        echo "-"
    fi
}

printf '| Program | Cycles (bytecode) | Cycles (MC) | Speedup | Code (bytecode) | Code (MC) | Code ratio | XEX (bytecode) | XEX (MC) | XEX ratio |\n'
printf '|:--------|------------------:|------------:|--------:|----------------:|----------:|-----------:|---------------:|---------:|----------:|\n'

echo "$BENCH" | while IFS=: read -r name src; do
    [ -f "$src" ] || continue
    if [ -f "testsuite/tests/$name.chk" ]; then
        tag="testsuite/tests/$name.chk"
        if grep -q 'TOK_FLOAT\|TOK_FP_' "build/tests/$name.asm" 2>/dev/null; then
            t=fp
        else
            t=int
        fi
        bc=$(cycles_for "$name" bc build/tests "$tag")
        mc=$(cycles_for "$name" mc build/tests-mc "$tag")
        bcs=$(size_of "build/tests/$name.xex")
        mcs=$(size_of "build/tests-mc/$name.xex")
    else
        # Sample: build a temporary .chk next to a copy of the source.
        cp "$src" "$TMP/$name.bas"
        case "$src" in
        samples/fp/*) t="fp" ;;
        *) t="int" ;;
        esac
        cat > "$TMP/$name.chk" <<EOF
Name: benchmark $name
Test: run, $t, cross
Max-cycles: 300000000
Output:
X
EOF
        tag="$TMP/$name.chk"
        bc=$(cycles_for "$name" bc build/tests "$tag")
        mc=$(cycles_for "$name" mc build/tests-mc "$tag")
        bcs=$(size_of "build/tests/$name.xex")
        mcs=$(size_of "build/tests-mc/$name.xex")
    fi
    bcode=$(code_size "$name" build/tests "$t" "fastbasic-$t.lib")
    mcode=$(code_size "$name" build/tests-mc "$t" "fastbasic-mc-$t.lib")
    sp=$(awk -v a="$bc" -v b="$mc" 'BEGIN { if (b) printf "%.2fx", a / b; else printf "-" }')
    sr=$(awk -v a="$bcs" -v b="$mcs" 'BEGIN { if (a) printf "%.2fx", b / a; else printf "-" }')
    cr=$(awk -v a="$bcode" -v b="$mcode" 'BEGIN { if (a) printf "%.2fx", b / a; else printf "-" }')
    printf '| `%s` | %s | %s | %s | %s | %s | %s | %s | %s | %s |\n' \
        "$name" "$bc" "$mc" "$sp" "$bcode" "$mcode" "$cr" "$bcs" "$mcs" "$sr"
done
