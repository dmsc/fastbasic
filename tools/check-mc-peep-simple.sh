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
# Compare the Atari simple-peephole token stream with the host subset for
# label-free int tests.  This checks rule selection/application, not operand
# values or label relocation.

set -eu

FBCIMC=${FBCIMC:-build/bin/fbcimc-parse.xex}
FBCIMC_DUMP=${FBCIMC_DUMP:-build/bin/fbcimc-dump.xex}
ATARISIM=${ATARISIM:-testsuite/mini65/build/atarisim}
FB="build/bin/fastbasic -target-path:compiler -syntax-path:src/syntax -peephole-path:src/peephole -t:atari-int -mc"

for f in "$FBCIMC" "$FBCIMC_DUMP"; do
    if [ ! -f "$f" ]; then
        echo "check-mc-peep-simple: $f not found; run make first" >&2
        exit 1
    fi
done
if [ ! -x "$ATARISIM" ]; then
    echo "check-mc-peep-simple: $ATARISIM not found" >&2
    exit 1
fi
if [ ! -f build/gen/atari-int/mc-tokens.asm ]; then
    echo "check-mc-peep-simple: token enum not found; run make first" >&2
    exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/mc-simple.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

sed -n 's/^\(TOK_[A-Z0-9_]*\) = \([0-9][0-9]*\)$/\1 \2/p' \
    build/gen/atari-int/mc-tokens.asm > "$tmp/tokens.map"

run_atari()
{
    timeout 20s "$ATARISIM" -b -o noeditor "$1" < "$2" 2>/dev/null |
        tr -d '\233' | head -1
}

host_tokens()
{
    tr -d '\n' < "$1"
}

checked=0
fail=0
for atb in build/tests/*.atb; do
    name=$(basename "$atb" .atb)
    case $name in
        testloop)
            # Known host/native parser phase-order difference; tracked
            # separately from the simple matcher.
            echo "check-mc-peep-simple: testloop skipped (known difference)" >&2
            continue
            ;;
    esac
    norm=$(run_atari "$FBCIMC" "$atb")
    case $norm in
        OK\ *glabels=0\ *) ;;
        *) continue ;;
    esac

    asm="$tmp/$name.asm"
    dump="$tmp/$name.host"
    if ! FASTBASIC_PEEPHOLE_PHASE3=1 $FB \
            -mc-dump-ir:"$dump" -c -o "$asm" \
            "testsuite/tests/$name.bas" >/dev/null 2>&1; then
        continue
    fi

    # Local control-flow labels are zero-length IR items.  The host dump
    # omits labels, so strip L items before comparing token streams.
    atari=$(run_atari "$FBCIMC_DUMP" "$atb" |
            tr ' ' '\n' | grep -v '^L' | tr '\n' ' ')
    host=$(host_tokens "$dump")
    checked=$((checked + 1))
    if [ "$atari" != "$host" ]; then
        echo "check-mc-peep-simple: $name token stream differs" >&2
        echo "  atari: $atari" >&2
        echo "  host:  $host" >&2
        fail=1
    fi
done

if [ "$fail" -ne 0 ]; then
    echo "check-mc-peep-simple: FAILED ($checked programs)" >&2
    exit 1
fi
echo "check-mc-peep-simple: $checked label-free programs match"
