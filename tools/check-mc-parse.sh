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
#
# Phase 1 MC parser-front-end check.
#
# Runs fbcimc-parse.xex on the .atb source files produced by "make test" and
# checks native error text plus a few reader edge cases.  This is a smoke
# test for the streaming reader/parser state, not the full MC compiler.

set -eu

FBCIMC=${FBCIMC:-build/bin/fbcimc-parse.xex}
ATARISIM=${ATARISIM:-testsuite/mini65/build/atarisim}
TIMEOUT=${TIMEOUT:-5}

if [ ! -f "$FBCIMC" ]; then
    echo "check-mc-parse: $FBCIMC not found; run make first" >&2
    exit 1
fi
if [ ! -x "$ATARISIM" ]; then
    echo "check-mc-parse: $ATARISIM not found; build the mini65 submodule" >&2
    exit 1
fi
if [ ! -d build/tests ]; then
    echo "check-mc-parse: build/tests not found; run make test first" >&2
    exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/mc-parse.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

fail=0
checks=0

run_atb()
{
    timeout "$TIMEOUT" "$ATARISIM" -b -o noeditor "$FBCIMC" < "$1" 2>/dev/null |
        head -1 | tr -d '\233'
}

expect_ok()
{
    name=$1
    out=$2
    checks=$((checks + 1))
    case $out in
        OK\ *) ;;
        *)
            echo "check-mc-parse: $name: expected OK, got '$out'" >&2
            fail=1
            ;;
    esac
}

expect_error()
{
    name=$1
    out=$2
    want=$3
    checks=$((checks + 1))
    if [ "$out" != "$want" ]; then
        echo "check-mc-parse: $name: expected '$want', got '$out'" >&2
        fail=1
    fi
}

# Reader edge cases.
: > "$tmp/empty.atb"
expect_ok empty "$(run_atb "$tmp/empty.atb")"

printf '? 1\233? 2' > "$tmp/noeol.atb"
expect_ok noeol "$(run_atb "$tmp/noeol.atb")"

printf 'EXEC F\233PROC F\233 ? 1\233ENDPROC\233' > "$tmp/forward.atb"
expect_ok forward "$(run_atb "$tmp/forward.atb")"

printf 'DATA A() BYTE = 1,2,3\233? A(0)\233' > "$tmp/data.atb"
expect_ok data "$(run_atb "$tmp/data.atb")"

printf '? (\233' > "$tmp/syntax.atb"
expect_error syntax "$(run_atb "$tmp/syntax.atb")" \
    "parse error at line 1 column 3"

# A line longer than the native 255-byte input limit.
awk 'BEGIN { printf "? "; for (i = 0; i < 300; i++) printf "A"; printf "\233" }' \
    > "$tmp/long.atb"
expect_error long "$(run_atb "$tmp/long.atb")" \
    "too long at line 1 column 0"

# Native compile-error tests must produce exactly the same line/column text.
for chk in testsuite/tests/*.chk; do
    case $chk in
        *err-parse-overflow.chk)
            # This native-only test depends on the host compiler's CPU-stack
            # depth; the MC front end has more headroom and parses it.
            continue
            ;;
    esac
    grep -q '^Test:.*compile-error-native' "$chk" || continue
    want=$(sed -n 's/^Error: //p' "$chk" | head -1)
    [ -n "$want" ] || continue
    name=$(basename "$chk" .chk)
    atb=build/tests/$name.atb
    [ -f "$atb" ] || continue
    expect_error "$name" "$(run_atb "$atb")" "$want"
done

# Every corpus source must finish without a timeout and produce a report line.
for atb in build/tests/*.atb; do
    name=$(basename "$atb" .atb)
    out=$(run_atb "$atb")
    checks=$((checks + 1))
    if [ -z "$out" ]; then
        echo "check-mc-parse: $name: no output (timeout or crash)" >&2
        fail=1
    fi
done

if [ "$fail" -ne 0 ]; then
    echo "check-mc-parse: FAILED" >&2
    exit 1
fi
echo "check-mc-parse: $checks checks passed"
