#!/bin/sh
#
# FastBasic - Fast basic interpreter for the Atari 8-bit computers
# Copyright (C) 2017-2026 Daniel Serpell
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 2 of the License, or
# (at your option) any later version.

# Run the native MC test sources through the Atari compiler and compare the
# resulting XEX output with the expected output in the .chk file.

set -eu

FBCIMC=${FBCIMC:-build/bin/fbcimc.xex}
ATARISIM=${ATARISIM:-testsuite/mini65/build/atarisim}

if [ ! -f "$FBCIMC" ]; then
    echo "check-mc-native: $FBCIMC not found; run make first" >&2
    exit 1
fi
if [ ! -x "$ATARISIM" ]; then
    echo "check-mc-native: $ATARISIM not found" >&2
    exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/mc-native.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

checked=0
skipped=0
fail=0

for chk in testsuite/tests/*.chk; do
    name=${chk##*/}
    name=${name%.chk}

    grep -q '^Test:.*run-cross' "$chk" || continue
    grep -q '^Test:.*fp' "$chk" && continue

    case $name in
        data-file|data-rom|opt-poke|opt-poke-symbolic|opt-put-symbol)
            echo "check-mc-native: $name: skipped (host-only DATA/symbol syntax)"
            skipped=$((skipped + 1))
            continue
            ;;
    esac

    atb=build/tests/$name.atb

    if [ ! -f "$atb" ]; then
        echo "check-mc-native: $atb not found" >&2
        fail=1
        continue
    fi
    if grep -q '^Input:' "$chk"; then
        echo "check-mc-native: $name: skipped (Input section)"
        skipped=$((skipped + 1))
        continue
    fi

    awk '/^Output:/{ f = 1; next }
         f && /^\.$/{ exit }
         f { print }' "$chk" | tr '\n' '\233' > "$tmp/$name.expected"

    if ! timeout 180s "$ATARISIM" -b -o noeditor "$FBCIMC" \
            < "$atb" > "$tmp/$name.xex" 2> "$tmp/$name.gen.err"; then
        echo "check-mc-native: $name: compiler failed" >&2
        cat "$tmp/$name.gen.err" >&2
        fail=1
        continue
    fi
    header=$(od -v -An -tx1 -N2 "$tmp/$name.xex" | tr -d ' \n')
    if [ "$header" != "ffff" ]; then
        echo "check-mc-native: $name: compiler did not produce an XEX" >&2
        head -c 120 "$tmp/$name.xex" | tr '\233' '\n' >&2
        echo >&2
        fail=1
        continue
    fi

    if ! timeout 60s "$ATARISIM" -b -o noeditor "$tmp/$name.xex" \
            > "$tmp/$name.out" 2> "$tmp/$name.err"; then
        echo "check-mc-native: $name: emitted program failed" >&2
        cat "$tmp/$name.err" >&2
        fail=1
        continue
    fi
    if ! cmp -s "$tmp/$name.out" "$tmp/$name.expected"; then
        echo "check-mc-native: $name: output differs" >&2
        echo "  expected: $(od -v -An -tx1 "$tmp/$name.expected" | tr -d ' \n')" >&2
        echo "  got:      $(od -v -An -tx1 "$tmp/$name.out" | tr -d ' \n')" >&2
        fail=1
        continue
    fi
    checked=$((checked + 1))
done

if [ "$fail" -ne 0 ]; then
    echo "check-mc-native: FAILED ($checked passed, $skipped skipped)" >&2
    exit 1
fi
echo "check-mc-native: $checked programs compile and run ($skipped skipped)"
