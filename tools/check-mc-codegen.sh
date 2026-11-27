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

# check-mc-codegen.sh: sanity-check the generated MC codegen tables.
#
# Usage: tools/check-mc-codegen.sh <mc-codegen.asm> <mc-codegen.h>

set -eu

if [ $# -ne 2 ]; then
    echo "usage: $0 <mc-codegen.asm> <mc-codegen.h>" >&2
    exit 2
fi

asm=$1
hdr=$2

for f in "$asm" "$hdr"; do
    if [ ! -s "$f" ]; then
        echo "check-mc-codegen: missing or empty '$f'" >&2
        exit 1
    fi
done

grep -q '^mc_tok_tab_l:' "$asm" || {
    echo "check-mc-codegen: no mc_tok_tab_l in $asm" >&2
    exit 1
}
grep -q '^mc_tok_tab_h:' "$asm" || {
    echo "check-mc-codegen: no mc_tok_tab_h in $asm" >&2
    exit 1
}
grep -q '^mc_tpl_empty:' "$asm" || {
    echo "check-mc-codegen: no empty template in $asm" >&2
    exit 1
}
grep -q '^mc_tpl_END:' "$asm" || {
    echo "check-mc-codegen: no END template in $asm" >&2
    exit 1
}
grep -q 'mc_repl_tab_l:' "$asm" || {
    echo "check-mc-codegen: no replacement table in $asm" >&2
    exit 1
}

# Every template must terminate with the end marker.  Count template starts
# and end markers as a coarse check.
templates=$(grep -c '^mc_tpl_[A-Za-z0-9_]*:' "$asm")
ends=$(grep -c '^        \.byte \$80$' "$asm")
if [ "$templates" -ne "$ends" ]; then
    echo "check-mc-codegen: template/end marker count mismatch ($templates/$ends)" >&2
    exit 1
fi

# The two token-table halves must match the generated header count.
token_count=$(sed -n 's/^constexpr int MC_CODEGEN_TOKEN_COUNT = \([0-9]*\);/\1/p' "$hdr")
[ -n "$token_count" ] || {
    echo "check-mc-codegen: token count not found in $hdr" >&2
    exit 1
}
table_count=$(awk '/^mc_tok_tab_l:/{f=1;next}/^\.segment "MCTABH"/{f=0}f' "$asm" |
    sed 's/\.byte//' | tr ',' '\n' | sed '/^[[:space:]]*$/d' | wc -l)
if [ "$table_count" -ne "$token_count" ]; then
    echo "check-mc-codegen: table has $table_count entries, expected $token_count" >&2
    exit 1
fi

kind_count=$(awk '/^mc_tok_kind:/{f=1;next}/^\.segment "MCTPL"/{f=0}f' "$asm" |
    sed 's/\.byte//' | tr ',' '\n' | sed '/^[[:space:]]*$/d' | wc -l)
if [ "$kind_count" -ne "$token_count" ]; then
    echo "check-mc-codegen: kind table has $kind_count entries, expected $token_count" >&2
    exit 1
fi

grep -A1 '^mc_tpl_END:' "$asm" | grep -q '\.byte 3, \$4C' || {
    echo "check-mc-codegen: END template is malformed" >&2
    exit 1
}
grep -A2 '^mc_tpl_NUM:' "$asm" | grep -q '\$85, 1' || {
    echo "check-mc-codegen: NUM template is malformed" >&2
    exit 1
}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/mc-codegen.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

if ! ${CA65:-build/bin/ca65} -t atari -o "$tmp/check.o" "$asm"; then
    echo "check-mc-codegen: generated assembly does not assemble" >&2
    exit 1
fi

cat > "$tmp/check.cc" <<EOF
#include "$hdr"
#include <cstring>
int main()
{
    return MC_CODEGEN_TOKEN_COUNT == 0 ||
           std::strcmp(mc_codegen_tokens[0].name, "END") != 0 ||
           mc_codegen_tokens[0].kind != MC_CG_TEMPLATE ||
           mc_codegen_tokens[MC_CODEGEN_TOKEN_COUNT - 1].id !=
               MC_CODEGEN_TOKEN_COUNT - 1;
}
EOF

if ! ${CXX:-c++} -std=c++14 -I. -o "$tmp/check" "$tmp/check.cc" ||
   ! "$tmp/check"; then
    echo "check-mc-codegen: generated header does not validate" >&2
    exit 1
fi

echo "check-mc-codegen: $templates templates, table and header valid"
