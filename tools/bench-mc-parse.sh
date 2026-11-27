#!/bin/sh
#
# FastBasic - Fast basic interpreter for the Atari 8-bit computers
# Copyright (C) 2017-2026 Daniel Serpell
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 2 of the License, or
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
# Measure fbcimc-parse.xex parser/peephole cycles on simple programs.
#
# Usage: tools/bench-mc-parse.sh [line-count ...]
# Default counts: 0 1 10 100 500 1000 2000.
# Uses the mini65 simulator debug output for "Total cycles".

set -eu

FBCIMC=${FBCIMC:-build/bin/fbcimc-parse.xex}
ATARISIM=${ATARISIM:-testsuite/mini65/build/atarisim}
TIMEOUT=${TIMEOUT:-120}

if [ ! -f "$FBCIMC" ]; then
    echo "bench-mc-parse: $FBCIMC not found; run make first" >&2
    exit 1
fi
if [ ! -x "$ATARISIM" ]; then
    echo "bench-mc-parse: $ATARISIM not found; build the mini65 submodule" >&2
    exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/mc-bench.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

run_one()
{
    name=$1
    input=$2
    timeout "$TIMEOUT" "$ATARISIM" -d -b -o noeditor "$FBCIMC" \
        < "$input" > "$tmp/out" 2> "$tmp/err"
    cycles=$(sed -n 's/.*Total cycles: //p' "$tmp/err" | tail -1)
    line=$(head -1 "$tmp/out" | tr -d '\233')
    printf '%-14s %12s  %s\n' "$name" "$cycles" "$line"
}

printf '%-14s %12s  %s\n' "program" "cycles" "result"
printf '%-14s %12s  %s\n' "-------" "------" "------"

if [ "$#" -eq 0 ]; then
    set -- 0 1 10 100 500 1000 2000
fi
for n in "$@"; do
    awk -v n="$n" 'BEGIN { for (i = 0; i < n; i++) printf "? 1\233" }' \
        > "$tmp/simple.atb"
    run_one "$n lines" "$tmp/simple.atb"
done

if [ -f samples/int/pi.bas ]; then
    tr '\n' '\233' < samples/int/pi.bas > "$tmp/pi.atb"
    run_one "pi.bas" "$tmp/pi.atb"
fi
