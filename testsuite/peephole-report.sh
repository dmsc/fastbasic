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
            'native-unsupported rules without native no' \
            'exact duplicates removed' 'host/native duplicates merged' \
            'host/native duplicates left in place' 'shadowed rules removed' \
            'shadowed rules left in place' 'native no inferred'
        do
            grep -q "^  $count: 0$" "$report" || {
                echo "peephole-report: unexpected $count in $report" >&2
                cat "$report" >&2
                exit 1
            }
        done
    done
done

# Exercise the transforms with a synthetic rule file that contains an exact
# duplicate, a host/native duplicate, a shadowed rule and an unsupported rule.
synth=$out/synthetic
mkdir -p "$synth"
cat > "$synth/synthetic.def" <<'EOF'
phase main
rule TOK_NUM %w:dup TOK_ADD
  => TOK_NUM $dup
rule TOK_NUM %w:dup TOK_ADD
  => TOK_NUM $dup
rule TOK_NUM %w:m TOK_SUB
  => TOK_NUM $m
  native no
rule TOK_NUM %w:m TOK_SUB
  => TOK_NUM $m
rule TOK_NUM %w:s TOK_DIV
  => TOK_NUM $s
rule TOK_NUM %w:s TOK_DIV
  => TOK_NUM $s
  when s == 0
rule TOK_BYTE %a:x TOK_PEEK
  => TOK_BYTE_PEEK $x
EOF
cat > "$synth/report-test.tgt" <<'EOF'
include a800
peephole synthetic.def
peephole-mc synthetic.def
EOF

report=$synth/report.txt
"$compiler" -target-path:"$synth":compiler -syntax-path:src/syntax \
    -peephole-path:"$synth":src/peephole -t:report-test -mc \
    -mc-dump-rules:"$synth/mc-rules.asm" -peephole-report:"$report" \
    >/dev/null 2>&1 || {
    echo "peephole-report: synthetic target failed" >&2
    exit 1
}
for count in 'exact duplicate rules: 2' 'shadowed rules: 1' \
    'native-unsupported rules without native no: 1' \
    'exact duplicates removed: 1' 'host/native duplicates merged: 1' \
    'shadowed rules removed: 0' 'shadowed rules left in place: 1' \
    'native no inferred: 1'
do
    grep -q "^  $count$" "$report" || {
        echo "peephole-report: expected '$count' in $report" >&2
        cat "$report" >&2
        exit 1
    }
done
grep -q '^mc_rule_count = ' "$synth/mc-rules.asm" || {
    echo "peephole-report: synthetic native rules were not generated" >&2
    exit 1
}
if grep -q 'TOK_BYTE %a:x TOK_PEEK' "$synth/mc-rules.asm"; then
    echo "peephole-report: inferred host-only rule was emitted natively" >&2
    exit 1
fi
[ "$(grep -c 'TOK_NUM %w:dup TOK_ADD' "$synth/mc-rules.asm")" = 1 ] || {
    echo "peephole-report: duplicate rule was not removed" >&2
    exit 1
}
[ "$(grep -c 'TOK_NUM %w:m TOK_SUB' "$synth/mc-rules.asm")" = 1 ] || {
    echo "peephole-report: host/native duplicate was not merged" >&2
    exit 1
}

rules=$(sed -n 's/^  rules: //p' "$out/atari-int.mc.txt")
printf 'Peephole report: OK (%s MC rules)\n' "$rules"
