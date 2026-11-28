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

# check-baseline.sh: verify that the bytecode build is unchanged.
#
# Usage:
#   tools/check-baseline.sh -c <reference>   create/update the reference
#   tools/check-baseline.sh <reference>      compare against the reference
#
# The reference is a sha256sum file with paths relative to the repository
# root.  Only outputs that must stay byte-identical are included:
#   - build/bin/*.xex, *.com, *.rom (except the Atari MC compilers
#     fbc.xex/fbci.xex and their fbcimc-dump*.xex test binaries)
#   - build/gen/{int,fp}/*.asm
#   - build/tests/*.{xex,com,rom,asm,atb}
#
# fbc.xex and fbci.xex are MC artifacts covered by the MC checks, not bytecode
# output.  Keep the old names excluded for trees built before the rename.
# Archives (*.lib) are deliberately excluded: ar65 stores object file
# modification times in the archive, so they are not reproducible.
#
# Run from the repository root.

set -eu

create=0
if [ "${1:-}" = "-c" ]; then
    create=1
    shift
fi

if [ $# -ne 1 ]; then
    echo "usage: $0 [-c] <reference>" >&2
    exit 2
fi

ref=$1
tmp=$(mktemp "${TMPDIR:-/tmp}/fastbasic-baseline.XXXXXX")
trap 'rm -f "$tmp"' EXIT HUP INT TERM

# Build the stable file list explicitly; do not hash *.lib or listings.
(
    find build/bin -maxdepth 1 -type f \
        \( -name '*.xex' -o -name '*.com' -o -name '*.rom' \) \
        ! -name 'fbc.xex' ! -name 'fbci.xex' \
        ! -name 'fbcimc.xex' ! -name 'fbcmc.xex' \
        ! -name 'fbcimc-dump.xex' ! -name 'fbcimc-dumpfull.xex' \
        ! -name 'fbcimc-xextest.xex' ! -name 'fbcimc-parse.xex' -print
    find build/gen/int build/gen/fp -maxdepth 1 -type f \
        \( -name '*.asm' -o -name '*.inc' \) -print
    find build/tests -maxdepth 1 -type f \
        \( -name '*.xex' -o -name '*.com' -o -name '*.rom' \
           -o -name '*.asm' -o -name '*.atb' \) -print
) | LC_ALL=C sort | while IFS= read -r f; do
    [ -f "$f" ] && sha256sum "$f"
done > "$tmp"

if [ "$create" = 1 ]; then
    cp "$tmp" "$ref"
    echo "Wrote $(wc -l < "$ref") hashes to $ref" >&2
    exit 0
fi

if [ ! -f "$ref" ]; then
    echo "error: reference file '$ref' not found (use -c to create it)" >&2
    exit 2
fi

if cmp -s "$tmp" "$ref"; then
    echo "Baseline: 0 differences ($(wc -l < "$ref") files)"
    exit 0
fi

echo "Baseline differences:"
diff -u "$ref" "$tmp" || true

# Report files present in one list but not the other.
cut -d' ' -f3- "$ref" | LC_ALL=C sort > "$tmp.ref"
cut -d' ' -f3- "$tmp" | LC_ALL=C sort > "$tmp.new"
missing=$(LC_ALL=C comm -23 "$tmp.ref" "$tmp.new" || true)
extra=$(LC_ALL=C comm -13 "$tmp.ref" "$tmp.new" || true)
rm -f "$tmp.ref" "$tmp.new"
if [ -n "$missing" ]; then
    echo "Missing files:" >&2
    printf '%s\n' "$missing" >&2
fi
if [ -n "$extra" ]; then
    echo "New files:" >&2
    printf '%s\n' "$extra" >&2
fi
exit 1
