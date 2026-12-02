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

# check-mc-peephole.sh: verify the target-aware Atari MC peephole dump,
# the generated token enum, and the enum/basic.inc link test.
#
# Run from the repository root after building the compiler and the int
# syntax tables.

set -eu

TMP=${TMPDIR:-/tmp}/fastbasic-mc-peephole.$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM

if [ ! -f build/gen/int/basic.inc ]; then
    echo "check-mc-peephole: build/gen/int/basic.inc not found; run make first" >&2
    exit 2
fi

FB="build/bin/fastbasic -target-path:compiler -syntax-path:src/syntax"
$FB -t:atari-int -mc-dump-peephole:"$TMP/dump"
$FB -t:atari-int -mc-dump-tokens:"$TMP/tokens.asm"
$FB -t:atari-int -mc-dump-rules:"$TMP/rules.asm"

grep -q '^# token-layout: id name layout origin$' "$TMP/dump"
grep -q '^# validator-errors: 0$' "$TMP/dump"
grep -q '^0 TOK_END - parser$' "$TMP/dump"
grep -q '^[0-9][0-9]* TOK_INT_STR - parser$' "$TMP/dump"
grep -q '^[0-9][0-9]* TOK_FOR_VAR v internal$' "$TMP/dump"
grep -q '^[0-9][0-9]* TOK_DATA w internal$' "$TMP/dump"

rules=$(sed -n 's/^# rules: \([0-9][0-9]*\)$/\1/p' "$TMP/dump")
if [ -z "$rules" ] || [ "$rules" -lt 100 ]; then
    echo "check-mc-peephole: unexpected rule count '$rules'" >&2
    exit 1
fi
asm_rules=$(sed -n 's/^mc_rule_count = \([0-9][0-9]*\)$/\1/p' "$TMP/rules.asm")
if [ "$asm_rules" != "$rules" ]; then
    echo "check-mc-peephole: asm rule count '$asm_rules' != dump '$rules'" >&2
    exit 1
fi
grep -q '^mc_phase_count = 10$' "$TMP/rules.asm"
grep -q '^mc_first_limit = ' "$TMP/rules.asm"
grep -q '^mc_rules_by_tok_lo:$' "$TMP/rules.asm"
grep -q '^mc_rules_by_tok_hi:$' "$TMP/rules.asm"
parser_count=$(sed -n 's/^# target tokens: parser \([0-9][0-9]*\), internal \([0-9][0-9]*\)$/\1/p' "$TMP/dump")
internal_count=$(sed -n 's/^# target tokens: parser \([0-9][0-9]*\), internal \([0-9][0-9]*\)$/\2/p' "$TMP/dump")
if [ -z "$parser_count" ] || [ -z "$internal_count" ] || [ "$internal_count" -eq 0 ]; then
    echo "check-mc-peephole: invalid target token counts" >&2
    exit 1
fi

grep -q '^TOK_END = 0$' "$TMP/tokens.asm"
mc_base=$(sed -n 's/^TOK_MC_BASE = \([0-9][0-9]*\)$/\1/p' "$TMP/tokens.asm")
mc_end=$(sed -n 's/^TOK_MC_END = \([0-9][0-9]*\)$/\1/p' "$TMP/tokens.asm")
for_var=$(sed -n 's/^TOK_FOR_VAR = \([0-9][0-9]*\)$/\1/p' "$TMP/tokens.asm")
int_str=$(sed -n 's/^TOK_INT_STR = \([0-9][0-9]*\)$/\1/p' "$TMP/tokens.asm")
if [ "$mc_base" != 128 ]; then
    echo "check-mc-peephole: TOK_MC_BASE is '$mc_base', expected 128" >&2
    exit 1
fi
if [ -z "$mc_end" ] || [ "$mc_end" -le 128 ] || [ "$mc_end" -ge 192 ]; then
    echo "check-mc-peephole: TOK_MC_END is '$mc_end', expected 129..191" >&2
    exit 1
fi
if [ "$mc_end" -ne $((128 + internal_count)) ]; then
    echo "check-mc-peephole: TOK_MC_END does not match the internal count" >&2
    exit 1
fi
if [ -z "$for_var" ] || [ "$for_var" -lt 128 ] || [ "$for_var" -ge 192 ]; then
    echo "check-mc-peephole: TOK_FOR_VAR is '$for_var', expected 128..191" >&2
    exit 1
fi
if [ -z "$int_str" ] || [ "$int_str" -ge 128 ]; then
    echo "check-mc-peephole: TOK_INT_STR is '$int_str', expected a parser ID" >&2
    exit 1
fi

# The generated enum must assemble and resolve basic.inc's imports.
build/bin/ca65 -t atari -o "$TMP/tokens.o" "$TMP/tokens.asm"
cat > "$TMP/test.asm" <<'EOF'
.include "basic.inc"
.importzp TOK_FOR_VAR, TOK_DATA
.segment "CODE"
.byte TOK_END, TOK_FOR_VAR, TOK_DATA
EOF
cat > "$TMP/test.cfg" <<'EOF'
MEMORY {
    ZP: start = $80, size = $80, type = rw, define = yes;
    MAIN: start = $2000, size = $4000, file = %O, type = rw;
    TOKENS: start = $3000, size = $1000, file = %O, type = ro;
}
SEGMENTS {
    CODE: load = MAIN, type = ro;
    MCGEN: load = MAIN, type = ro;
    MCTOK: load = TOKENS, type = ro;
}
EOF
# The native rule object imports the action/guard handler labels from
# mc-peep.asm.  This standalone structural check supplies dummy absolute
# definitions for those imports.
for sym in $(sed -n 's/^\.import //p' "$TMP/rules.asm"); do
    echo ".export $sym"
    echo "$sym = \$1000"
done >> "$TMP/test.asm"

build/bin/ca65 -t atari -I build/gen/int -o "$TMP/test.o" "$TMP/test.asm"
build/bin/ca65 -t atari -o "$TMP/rules.o" "$TMP/rules.asm"
build/bin/ld65 -C "$TMP/test.cfg" -o "$TMP/test.bin" "$TMP/tokens.o" "$TMP/rules.o" "$TMP/test.o"

echo "MC peephole dump: $rules rules, parser $parser_count, internal $internal_count, validator clean"
