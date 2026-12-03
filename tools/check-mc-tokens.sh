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

# check-mc-tokens.sh: verify the MC token marking.
#
# Tokens handled by an inline template (or a special emitter case) must use
# "deftoken" — they are deliberately not exported as EXE_* in MC mode.  Tokens
# without a template are emitted as "jsr EXE_*" and must use "deftoken_mc".
#
# Run from the repository root.

set -eu

TMP=${TMPDIR:-/tmp}/fastbasic-mc-tokens.$$
trap 'rm -f "$TMP".*' EXIT HUP INT TERM

# Template table from mcode.cc plus the special emitter cases.  The generated
# codegen header knows the exact kind of every MC token, including templates
# that do not appear in mcode.cc.
{
    sed -n 's/^ *{"\([A-Z0-9_]*\)".*/\1/p' src/compiler/mcode.cc
    printf '%s\n' CSTRING USR_ADDR USR_CALL FLOAT EQ_BYTE
    if [ -f build/gen/atari-int/mc-codegen.h ]; then
        sed -n 's/.*"\([A-Z0-9_]*\)", MC_CG_\(TEMPLATE\|ACTION\|EMPTY\),.*/\1/p' \
            build/gen/atari-int/mc-codegen.h
    fi
} | sort -u > "$TMP.templated"

fail=0
for f in $(grep -rl 'deftoken' src --include=*.asm | LC_ALL=C sort); do
    grep -oE 'deftoken(_mc)? *"[A-Z0-9_]+"' "$f" |
        sed 's/"//g' |
        while read -r macro tok; do
            if grep -qx "$tok" "$TMP.templated"; then
                want=deftoken
            else
                want=deftoken_mc
            fi
            if [ "$macro" != "$want" ]; then
                echo "$f: token $tok uses $macro, expected $want" >&2
                exit 1
            fi
        done || fail=1
done

if [ "$fail" -ne 0 ]; then
    echo "MC token marking check failed" >&2
    exit 1
fi
echo "MC token marking check: $(wc -l < "$TMP.templated") templated tokens, all markings consistent"
