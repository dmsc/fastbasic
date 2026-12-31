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

# check-mc-operands.sh: compile the test/sample corpus in check-only mode and
# verify that every token is followed by the operands declared in
# src/compiler/mc-tokens.cc.
#
# Run from the repository root after building the host compiler.

set -eu

FB=${FB:-build/bin/fastbasic}
FLAGS="-target-path:compiler -syntax-path:src/syntax -peephole-path:src/peephole"
TMP=${TMPDIR:-/tmp}/fastbasic-mc-check.$$
trap 'rm -f "$TMP"' EXIT HUP INT TERM

ok=0
failed=0
failed_list=""

is_expected_error() {
    chk=${1%.bas}.chk
    [ -f "$chk" ] || return 1
    grep -qiE '^Test:.*error|^Error:' "$chk"
}

check_file() {
    f=$1
    t=$2
    if "$FB" $FLAGS -t:"$t" -mc -mc-check "$f" >"$TMP" 2>&1; then
        ok=$((ok + 1))
    elif is_expected_error "$f"; then
        ok=$((ok + 1))
    else
        failed=$((failed + 1))
        failed_list="$failed_list
$f ($t)"
        echo "FAIL: $f ($t)"
        cat "$TMP"
    fi
}

# Pick the targets that a test is expected to parse with.  A .chk header with
# "fp" and no "int" is FP-only; otherwise both targets are checked.
targets_for() {
    chk=${1%.bas}.chk
    if [ -f "$chk" ]; then
        hdr=$(grep -iE '^Test:' "$chk" | head -1 || true)
        case "$hdr" in
        *[Ff][Pp]*)
            case "$hdr" in
            *[Ii][Nn][Tt]*) echo "atari-fp atari-int" ;;
            *) echo "atari-fp" ;;
            esac
            ;;
        *) echo "atari-fp atari-int" ;;
        esac
    else
        echo "atari-fp"
    fi
}

for f in testsuite/tests/*.bas; do
    for t in $(targets_for "$f"); do
        check_file "$f" "$t"
    done
done
for f in samples/fp/*.bas; do
    check_file "$f" atari-fp
done
for f in samples/int/*.bas; do
    check_file "$f" atari-int
done
for f in src/editor.bas build/gen/cmdline-vers.bas; do
    [ -f "$f" ] && check_file "$f" atari-fp
done

if [ "$failed" -ne 0 ]; then
    echo "MC operand check: $ok passed, $failed failed:$failed_list" >&2
    exit 1
fi
echo "MC operand check: $ok programs passed"
