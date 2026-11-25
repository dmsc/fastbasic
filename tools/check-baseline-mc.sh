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

# check-baseline-mc.sh: verify that the MC build output is unchanged.
#
# Usage:
#   tools/check-baseline-mc.sh -c <reference>   create/update the reference
#   tools/check-baseline-mc.sh <reference>      compare against the reference
#
# The reference is a sha256sum file with paths relative to the repository
# root.  Only outputs that must stay byte-identical are included:
#   - build/tests-mc/*.asm
#   - build/tests-mc/*.xex
#
# Object files (*.o) and archives (*.lib) are deliberately excluded: ca65
# object files embed paths/debug metadata and ar65 stores modification times
# in the archive, so they are not reproducible.
#
# Run from the repository root after "make test-mc".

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
tmp=$(mktemp "${TMPDIR:-/tmp}/fastbasic-mc-baseline.XXXXXX")
trap 'rm -f "$tmp"' EXIT HUP INT TERM

if [ ! -d build/tests-mc ]; then
    echo "error: build/tests-mc not found; run 'make test-mc' first" >&2
    exit 2
fi

count=$(find build/tests-mc -maxdepth 1 -type f \
        \( -name '*.asm' -o -name '*.xex' \) -print | wc -l)
if [ "$count" -eq 0 ]; then
    echo "error: no MC test outputs in build/tests-mc; run 'make test-mc' first" >&2
    exit 2
fi

# Build the stable file list explicitly; do not hash *.o, *.lib or *.atb.
find build/tests-mc -maxdepth 1 -type f \
    \( -name '*.asm' -o -name '*.xex' \) -print \
    | LC_ALL=C sort | while IFS= read -r f; do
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
    echo "MC baseline: 0 differences ($(wc -l < "$ref") files)"
    exit 0
fi

echo "MC baseline differences:"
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
