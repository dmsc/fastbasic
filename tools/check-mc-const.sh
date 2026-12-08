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
# with this program.  If not, see <http://www.gnu.org/licenses/>.
#

# Compare native and host constant propagation at the MC_CP_MAX_VARS
# boundary (152 slots).

set -eu

FBCIMC_FULL=${FBCIMC_FULL:-build/bin/fbcimc-dumpfull.xex}
ATARISIM=${ATARISIM:-testsuite/mini65/build/atarisim}
FB="build/bin/fastbasic -target-path:compiler -syntax-path=src/syntax -t:atari-int -mc"

if [ ! -f "$FBCIMC_FULL" ]; then
    echo "check-mc-const: $FBCIMC_FULL not found; run make first" >&2
    exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/mc-const.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

checked=0
fail=0

check_vars()
{
    name=$1
    count=$2
    i=0
    : > "$tmp/$name.bas"
    while [ "$i" -lt "$count" ]; do
        printf 'V%s=%s\n' "$i" "$i" >> "$tmp/$name.bas"
        i=$((i + 1))
    done
    printf '? V0\n' >> "$tmp/$name.bas"
    LC_ALL=C awk '{ printf "%s%c", $0, 155 }' "$tmp/$name.bas" > "$tmp/$name.atb"

    if ! FASTBASIC_MC_FULL_FOR=1 FASTBASIC_PEEPHOLE_PHASE3=1 $FB \
            -mc-dump-ir-ops:"$tmp/$name.host" -c -o "$tmp/$name.asm" \
            "$tmp/$name.bas" >/dev/null 2>&1; then
        echo "check-mc-const: $name: host compile failed" >&2
        fail=1
        return
    fi
    atari=$(timeout 30s "$ATARISIM" -b -o noeditor "$FBCIMC_FULL" \
            < "$tmp/$name.atb" 2>/dev/null | tr -d '\233' |
            tr ' ' '\n' | grep -v '^L' | tr '\n' ' ')
    host=$(tr -d '\n' < "$tmp/$name.host")
    checked=$((checked + 1))
    if [ "$atari" != "$host" ]; then
        echo "check-mc-const: $name token stream differs" >&2
        echo "  atari: $atari" >&2
        echo "  host:  $host" >&2
        fail=1
    fi

    if [ "$count" -le 152 ]; then
        if ! grep -q 'T08 T52' "$tmp/$name.host"; then
            echo "check-mc-const: $name: CP did not fold V0" >&2
            fail=1
        fi
    elif ! grep -q 'T06:00 T52' "$tmp/$name.host"; then
        echo "check-mc-const: $name: CP was not skipped" >&2
        fail=1
    fi
}

check_vars cp151 151
check_vars cp152 152
check_vars cp153 153
check_vars cp200 200

# Every eligible read must be rewritten, not only the first one.  The host
# pass folds both reads; catching a native/host token-stream difference here
# also catches a broken rewrite-loop seek.
check_two_reads()
{
    name=cp_two_reads
    printf 'V0=0\nV1=1\n? V0\n? V1\n' > "$tmp/$name.bas"
    LC_ALL=C awk '{ printf "%s%c", $0, 155 }' "$tmp/$name.bas" > "$tmp/$name.atb"

    if ! FASTBASIC_MC_FULL_FOR=1 FASTBASIC_PEEPHOLE_PHASE3=1 $FB \
            -mc-dump-ir-ops:"$tmp/$name.host" -c -o "$tmp/$name.asm" \
            "$tmp/$name.bas" >/dev/null 2>&1; then
        echo "check-mc-const: $name: host compile failed" >&2
        fail=1
        return
    fi
    atari=$(timeout 30s "$ATARISIM" -b -o noeditor "$FBCIMC_FULL" \
            < "$tmp/$name.atb" 2>/dev/null | tr -d '\233' |
            tr ' ' '\n' | grep -v '^L' | tr '\n' ' ')
    host=$(tr -d '\n' < "$tmp/$name.host")
    checked=$((checked + 1))
    if [ "$atari" != "$host" ]; then
        echo "check-mc-const: $name token stream differs" >&2
        echo "  atari: $atari" >&2
        echo "  host:  $host" >&2
        fail=1
    fi
    if ! grep -q 'T08 T52' "$tmp/$name.host" ||
       ! grep -q 'T09 T52' "$tmp/$name.host"; then
        echo "check-mc-const: $name: CP did not fold both reads" >&2
        fail=1
    fi
}

check_two_reads

# A variable that is only read is the initial zero and can be folded.
check_zero_read()
{
    name=cp_zero_read
    printf 'DIM V0\n? V0\n' > "$tmp/$name.bas"
    LC_ALL=C awk '{ printf "%s%c", $0, 155 }' "$tmp/$name.bas" > "$tmp/$name.atb"

    if ! FASTBASIC_MC_FULL_FOR=1 FASTBASIC_PEEPHOLE_PHASE3=1 $FB \
            -mc-dump-ir-ops:"$tmp/$name.host" -c -o "$tmp/$name.asm" \
            "$tmp/$name.bas" >/dev/null 2>&1; then
        echo "check-mc-const: $name: host compile failed" >&2
        fail=1
        return
    fi
    atari=$(timeout 30s "$ATARISIM" -b -o noeditor "$FBCIMC_FULL" \
            < "$tmp/$name.atb" 2>/dev/null | tr -d '\233' |
            tr ' ' '\n' | grep -v '^L' | tr '\n' ' ')
    host=$(tr -d '\n' < "$tmp/$name.host")
    checked=$((checked + 1))
    if [ "$atari" != "$host" ]; then
        echo "check-mc-const: $name token stream differs" >&2
        echo "  atari: $atari" >&2
        echo "  host:  $host" >&2
        fail=1
    fi
    if ! grep -q 'T08 T52' "$tmp/$name.host"; then
        echo "check-mc-const: $name: CP did not fold the read-only variable" >&2
        fail=1
    fi
}

check_zero_read

if [ "$fail" -ne 0 ]; then
    echo "check-mc-const: FAILED ($checked cases)" >&2
    exit 1
fi
echo "check-mc-const: $checked cases match"
