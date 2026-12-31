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

# Compare the Atari full-pass IR with the host full-pass IR for the FOR
# subset that the 6502 compiler rewrites.  Programs without PROC/DATA are
# used so the pass order matches.

set -eu

FBCIMC_FULL=${FBCIMC_FULL:-build/bin/fbcimc-dumpfull.xex}
ATARISIM=${ATARISIM:-testsuite/mini65/build/atarisim}
FB="build/bin/fastbasic -target-path:compiler -syntax-path=src/syntax -peephole-path=src/peephole -t:atari-int -mc"

if [ ! -f "$FBCIMC_FULL" ]; then
    echo "check-mc-for: $FBCIMC_FULL not found; run make first" >&2
    exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/mc-for.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

checked=0
fail=0

check_src()
{
    name=$1
    cat > "$tmp/$name.bas"
    LC_ALL=C awk '{ printf "%s%c", $0, 155 }' "$tmp/$name.bas" > "$tmp/$name.atb"
    if ! FASTBASIC_MC_FULL_FOR=1 FASTBASIC_PEEPHOLE_PHASE3=1 $FB \
            -mc-dump-ir-ops:"$tmp/$name.host" -c -o "$tmp/$name.asm" \
            "$tmp/$name.bas" >/dev/null 2>&1; then
        echo "check-mc-for: $name: host compile failed" >&2
        fail=1
        return
    fi
    atari=$(timeout 20s "$ATARISIM" -b -o noeditor "$FBCIMC_FULL" \
            < "$tmp/$name.atb" 2>/dev/null | tr -d '\233' |
            tr ' ' '\n' | grep -v '^L' | tr '\n' ' ')
    host=$(tr -d '\n' < "$tmp/$name.host")
    checked=$((checked + 1))
    if [ "$atari" != "$host" ]; then
        echo "check-mc-for: $name token stream differs" >&2
        echo "  atari: $atari" >&2
        echo "  host:  $host" >&2
        fail=1
    fi
}

check_src pos <<'BAS'
FOR I=1 TO 3
 ? I
NEXT
BAS

check_src neg <<'BAS'
FOR I=3 TO 1 STEP -1
 ? I
NEXT
BAS

check_src zero <<'BAS'
FOR I=0 TO 0
 ? I
NEXT
BAS

check_src norun <<'BAS'
FOR I=1 TO 0
 ? 9
NEXT
BAS

check_src step2 <<'BAS'
FOR I=0 TO 6 STEP 2
 ? I
NEXT
BAS

check_src step256 <<'BAS'
FOR I=0 TO 512 STEP 256
 ? I
NEXT
BAS

check_src step32767 <<'BAS'
FOR I=0 TO 32767 STEP 32767
 ? I
NEXT
BAS

check_src stepneg2 <<'BAS'
FOR I=4 TO 0 STEP -2
 ? I
NEXT
BAS

check_src neginit <<'BAS'
FOR I=-3 TO 3 STEP 3
 ? I
NEXT
BAS

check_src exit <<'BAS'
FOR I=1 TO 10
 IF I=4 THEN EXIT
 ? I
NEXT
BAS

check_src varlimit <<'BAS'
A=4
A=A
FOR I=1 TO A
 ? I
NEXT
BAS

check_src varstep <<'BAS'
S=2
S=S
FOR I=0 TO 6 STEP S
 ? I
NEXT
BAS

check_src varstep_addr <<'BAS'
S=2
S=S
FOR I=0 TO 4 STEP S
 DPOKE &S,1
 ? I
NEXT
BAS

check_src varlimit_addr <<'BAS'
A=3
A=A
FOR I=1 TO A
 DPOKE &A,1
 ? I
NEXT
BAS

check_src nested <<'BAS'
FOR I=1 TO 2
 FOR J=1 TO 3
  ? I,J
 NEXT
NEXT
BAS

check_src nested2 <<'BAS'
S=2
S=S
A=3
A=A
FOR I=1 TO A
 FOR J=0 TO 4 STEP S
  ? I,J
 NEXT
NEXT
BAS

# Corpus case with no PROC/DATA.
cp build/tests/mc-loops.atb "$tmp/corpus.atb"
cp testsuite/tests/mc-loops.bas "$tmp/corpus.bas"
name=corpus
if FASTBASIC_MC_FULL_FOR=1 FASTBASIC_PEEPHOLE_PHASE3=1 $FB \
        -mc-dump-ir-ops:"$tmp/$name.host" -c -o "$tmp/$name.asm" \
        "$tmp/$name.bas" >/dev/null 2>&1; then
    atari=$(timeout 20s "$ATARISIM" -b -o noeditor "$FBCIMC_FULL" \
            < "$tmp/$name.atb" 2>/dev/null | tr -d '\233' |
            tr ' ' '\n' | grep -v '^L' | tr '\n' ' ')
    host=$(tr -d '\n' < "$tmp/$name.host")
    checked=$((checked + 1))
    if [ "$atari" != "$host" ]; then
        echo "check-mc-for: $name token stream differs" >&2
        fail=1
    fi
fi

if [ "$fail" -ne 0 ]; then
    echo "check-mc-for: FAILED ($checked cases)" >&2
    exit 1
fi
echo "check-mc-for: $checked cases match"
