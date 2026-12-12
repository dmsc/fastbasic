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
# Check the peephole rule analysis report for both compiler variants.
#
set -eu

cd "$(dirname "$0")/.."

compiler=build/bin/fastbasic
[ -x "$compiler" ] || {
    echo "peephole-report: build/bin/fastbasic not found; run make first" >&2
    exit 2
}

out=build/peephole-report
rm -rf "$out"
mkdir -p "$out"

for target in atari-int atari-fp; do
    for mode in bc mc; do
        report=$out/$target.$mode.txt
        "$compiler" -target-path:compiler -syntax-path:src/syntax \
            -peephole-path:src/peephole -t:"$target" -"$mode" \
            -peephole-report:"$report" -c -o "$out/$target.$mode.asm" \
            testsuite/tests/opt-peep-rules.bas >/dev/null 2>&1 || {
            echo "peephole-report: $target -$mode failed" >&2
            exit 1
        }
        grep -q '^Peephole rule analysis (' "$report" || {
            echo "peephole-report: missing report header in $report" >&2
            exit 1
        }
        for section in 'Exact duplicate rules:' 'Shadowed rules:' \
            'Target-only rules' 'Native-unsupported rules without native no:'
        do
            grep -q "^$section" "$report" || {
                echo "peephole-report: missing section '$section' in $report" >&2
                exit 1
            }
        done
        for count in 'exact duplicate rules' 'shadowed rules' \
            'native-unsupported rules without native no'
        do
            grep -q "^  $count: 0$" "$report" || {
                echo "peephole-report: unexpected $count in $report" >&2
                cat "$report" >&2
                exit 1
            }
        done
    done
done

rules=$(sed -n 's/^  rules: //p' "$out/atari-int.mc.txt")
printf 'Peephole report: OK (%s MC rules)\n' "$rules"
