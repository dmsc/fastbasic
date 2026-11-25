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

# check-mc-peephole.sh: verify the Atari MC peephole dump and its validator.
#
# Run from the repository root after building the compiler and the IDE map.

set -eu

TMP=${TMPDIR:-/tmp}/fastbasic-mc-peephole.$$
trap 'rm -f "$TMP"' EXIT HUP INT TERM

if [ ! -f build/bin/fbi.map ]; then
    echo "check-mc-peephole: build/bin/fbi.map not found; run make first" >&2
    exit 2
fi

build/bin/fastbasic -mc-dump-peephole:"$TMP" -mc-token-map:build/bin/fbi.map

grep -q '^# token-layout: pid ir name layout origin$' "$TMP"
grep -q '^# validator-errors: 0$' "$TMP"
grep -q '^.* TOK_INT_STR  parser$' "$TMP"
grep -q '^.* TOK_FOR_VAR v mc$' "$TMP"

rules=$(sed -n 's/^# rules: \([0-9][0-9]*\)$/\1/p' "$TMP")
if [ -z "$rules" ] || [ "$rules" -lt 100 ]; then
    echo "check-mc-peephole: unexpected rule count '$rules'" >&2
    exit 1
fi

echo "MC peephole dump: $rules rules, validator clean"
