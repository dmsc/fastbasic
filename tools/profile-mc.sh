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

# Profile the native FBC compiler while it compiles the test/sample corpus.
#
# Usage: tools/profile-mc.sh [fp|int ...]
#
# Profiles both variants by default.  The merged report is written to
# $OUT/<variant>/merged.txt and annotated into merged-gaps.txt (small gaps)
# and merged-all-gaps.txt.  Every source is compiled with atarisim's
# -P option so execution counts are merged across the whole corpus.  The
# synthetic compiler cases from check-mc-xex are included by default.

set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

OUT=${OUT:-$(mktemp -d "${TMPDIR:-/tmp}/fb-mc-profile.XXXXXX")}
SIM=${ATARISIM:-$ROOT/testsuite/mini65/build/atarisim}
COMPILER_FP=${COMPILER_FP:-build/bin/fbc.xex}
COMPILER_INT=${COMPILER_INT:-build/bin/fbci.xex}
LABELS_FP=${LABELS_FP:-build/bin/fbc.lbl}
LABELS_INT=${LABELS_INT:-build/bin/fbci.lbl}
TIMEOUT=${TIMEOUT:-90}
SOURCE_LIST=${SOURCE_LIST:-}
PYTHON=${PYTHON:-python3}
ANNOTATE=${ANNOTATE:-1}
GAP_MAX=${GAP_MAX:-0x1000}
PROFILE_MC_XEX=${PROFILE_MC_XEX:-1}

if [ $# -gt 0 ]; then
    VARIANTS=$*
else
    VARIANTS="fp int"
fi

for variant in $VARIANTS; do
    case $variant in
    fp | int) ;;
    *)
        echo "profile-mc: unknown variant '$variant' (use fp or int)" >&2
        exit 2
        ;;
    esac
done

for f in "$SIM" "$COMPILER_FP" "$COMPILER_INT" "$LABELS_FP" "$LABELS_INT"; do
    if [ ! -f "$f" ]; then
        echo "profile-mc: missing '$f'" >&2
        echo "profile-mc: run 'make build/bin/fbc.xex build/bin/fbci.xex' first" >&2
        exit 1
    fi
done
if [ ! -x "$SIM" ]; then
    echo "profile-mc: '$SIM' is not executable" >&2
    exit 1
fi
if [ -n "$SOURCE_LIST" ] && [ ! -f "$SOURCE_LIST" ]; then
    echo "profile-mc: source list '$SOURCE_LIST' not found" >&2
    exit 1
fi
if [ "$ANNOTATE" != 0 ] && ! command -v "$PYTHON" >/dev/null 2>&1; then
    echo "profile-mc: '$PYTHON' not found (needed for annotated reports)" >&2
    exit 1
fi

run_sim()
{
    if [ "$TIMEOUT" -gt 0 ] 2>/dev/null && command -v timeout >/dev/null 2>&1; then
        timeout "$TIMEOUT" "$SIM" "$@"
    else
        "$SIM" "$@"
    fi
}

run_variant()
{
    variant=$1
    case $variant in
    fp)
        compiler=$COMPILER_FP
        labels=$LABELS_FP
        ;;
    int)
        compiler=$COMPILER_INT
        labels=$LABELS_INT
        ;;
    esac

    dir=$OUT/$variant
    rm -rf "$dir"
    mkdir -p "$dir/src" "$dir/log"

    if [ -n "$SOURCE_LIST" ]; then
        cp "$SOURCE_LIST" "$dir/sources.txt"
    else
        find samples testsuite/tests -type f -name '*.bas' |
            LC_ALL=C sort > "$dir/sources.txt"
    fi

    total_sources=$(wc -l < "$dir/sources.txt")
    : > "$dir/status.tsv"
    n=0
    total_cycles=0

    while IFS= read -r src; do
        [ -n "$src" ] || continue
        n=$((n + 1))

        case $src in
        /*)
            full=$src
            rel=${src#"$ROOT/"}
            ;;
        *)
            full=$ROOT/$src
            rel=$src
            ;;
        esac

        base=$(printf 'p%04d' "$n")
        LC_ALL=C tr '\n' '\233' < "$full" > "$dir/src/$base.atb"
        rm -f "$dir/src/$base.xex"

        rc=0
        run_sim -d -b -o noeditor -R "$dir/src" \
            -P "$dir/profile.bin" "$compiler" \
            "$base.atb" "$base.xex" < /dev/null \
            > "$dir/log/$base.out" 2> "$dir/log/$base.err" || rc=$?

        if [ -f "$dir/src/$base.xex" ]; then
            made=yes
        else
            made=no
        fi
        cycles=$(sed -n 's/^.*Total cycles: //p' "$dir/log/$base.err" | tail -1)
        cycles=${cycles:-0}
        total_cycles=$((total_cycles + cycles))
        printf '%s\t%s\t%s\t%s\t%s\n' \
            "$n" "$rel" "$rc" "$made" "$cycles" >> "$dir/status.tsv"

        if [ $((n % 25)) -eq 0 ]; then
            printf '%s: %s/%s sources\n' "$variant" "$n" "$total_sources" >&2
        fi
    done < "$dir/sources.txt"

    xex_cases=0
    if [ "$PROFILE_MC_XEX" != 0 ]; then
        if ! PROFILE_FILE="$dir/profile.bin" FBCIMC="$compiler" \
            ATARISIM="$SIM" "$SHELL" "$ROOT/tools/check-mc-xex.sh" \
            > "$dir/log/mc-xex.out" 2> "$dir/log/mc-xex.err"; then
            echo "profile-mc: check-mc-xex failed for $variant" >&2
            cat "$dir/log/mc-xex.err" >&2
            exit 1
        fi
        xex_cases=$(sed -n 's/^check-mc-xex: \([0-9][0-9]*\) programs.*/\1/p' \
            "$dir/log/mc-xex.out" | tail -1)
        xex_cases=${xex_cases:-0}
    fi

    : > "$dir/src/empty.atb"
    run_sim -b -o noeditor -R "$dir/src" -P "$dir/profile.bin" \
        -p "$dir/merged.txt" -l "$labels" \
        "$compiler" empty.atb empty.xex < /dev/null \
        > "$dir/log/empty.out" 2> "$dir/log/empty.err" || true

    if [ "$ANNOTATE" != 0 ]; then
        "$PYTHON" "$ROOT/tools/mc-profile-annotate.py" \
            --max-gap "$GAP_MAX" "$dir/merged.txt" "$dir/merged-gaps.txt"
        "$PYTHON" "$ROOT/tools/mc-profile-annotate.py" \
            --max-gap 0 "$dir/merged.txt" "$dir/merged-all-gaps.txt"
    fi

    printf '%s sources=%s xex_cases=%s total_cycles=%s\n' \
        "$variant" "$n" "$xex_cases" "$total_cycles" > "$dir/summary.txt"
    cat "$dir/summary.txt"
}

echo "profile output: $OUT"
for variant in $VARIANTS; do
    run_variant "$variant"
done
