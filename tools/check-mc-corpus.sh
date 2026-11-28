#!/bin/sh
#
# FastBasic - Fast basic interpreter for the Atari 8-bit computers
# Copyright (C) 2017-2026 Daniel Serpell
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 2 of the License, or
# (at your option) any later version.

# Compile selected real test programs with the Atari compiler and compare the
# runtime output with the expected hex.  The .atb sources are produced by the
# normal test run.

set -eu

FBCIMC=${FBCIMC:-build/bin/fbcimc.xex}
ATARISIM=${ATARISIM:-testsuite/mini65/build/atarisim}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/mc-corpus.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

checked=0
fail=0

run_case()
{
    name=$1
    expect=$2
    atb=build/tests/$name.atb

    if [ ! -f "$atb" ]; then
        echo "check-mc-corpus: $atb not found" >&2
        fail=1
        return
    fi
    cp "$atb" "$tmp/$name.atb"
    if ! timeout 30s "$ATARISIM" -b -o noeditor -R "$tmp" "$FBCIMC" \
            "$name.atb" "$name.xex" < /dev/null \
            > "$tmp/$name.console" 2> "$tmp/$name.gen.err"; then
        echo "check-mc-corpus: $name: compiler failed" >&2
        cat "$tmp/$name.console" "$tmp/$name.gen.err" >&2
        fail=1
        return
    fi
    if [ -s "$tmp/$name.gen.err" ]; then
        echo "check-mc-corpus: $name: compiler diagnostics" >&2
        cat "$tmp/$name.gen.err" >&2
        fail=1
        return
    fi
    if [ "$(wc -c < "$tmp/$name.xex")" -lt 32 ]; then
        echo "check-mc-corpus: $name: compiler produced no program" >&2
        fail=1
        return
    fi
    if ! timeout 20s "$ATARISIM" -b -o noeditor "$tmp/$name.xex" \
            > "$tmp/$name.out" 2> "$tmp/$name.err"; then
        echo "check-mc-corpus: $name: emitted program failed" >&2
        cat "$tmp/$name.err" >&2
        fail=1
        return
    fi
    if [ -s "$tmp/$name.err" ]; then
        echo "check-mc-corpus: $name: runtime diagnostics" >&2
        cat "$tmp/$name.err" >&2
        fail=1
        return
    fi
    got=$(od -v -An -tx1 "$tmp/$name.out" | tr -d ' \n')
    if [ "$got" != "$expect" ]; then
        echo "check-mc-corpus: $name: output differs" >&2
        echo "  expected: $expect" >&2
        echo "  got:      $got" >&2
        fail=1
        return
    fi
    checked=$((checked + 1))
}

run_case mc-loops '32359b'
run_case mc-cmp-var '319b309b309b319b309b319b319b309b309b319b309b319b309b319b319b309b309b319b'
run_case mc-cmp-const '309b309b319b319b319b309b309b319b309b319b319b309b309b319b319b309b319b309b309b319b319b309b309b319b'
run_case mc-vars200 '3139399b'
run_case mc-recursion '3231309b379b'
run_case mc-proc-args '3435369b369b319b31359b3132339b'
run_case mc-byte-cond '309b319b319b309b309b319b319b309b'
run_case mc-array-mod '339b339b'
run_case mc-strings-data '6162636465669b4122429b48699b'
run_case mc-usr3 '31319b34349b'
run_case mc-arrays '32359b31359b6162636465669b319b329b339b349b'
run_case mc-for-return '6e65737465649b31329b33339b309b6f757465725f666173749b31319b309b309b696e6e65725f666173749b31319b32329b309b61667465725f696e6e65729b329b309b74776f5f72657475726e739b32309b359b'
run_case mc-for-var '706f739b309b319b329b339b349b359b369b6e65679b339b329b319b309b2d319b6e6f72756e9b2d319b73746570329b309b329b349b369b389b657869749b309b319b329b339b726561649b329b329b329b339b73656c669b309b319b766e65679b339b329b319b309b61646473746f72659b309b319b329b339b349b359b369b31379b73756273746f72659b309b319b329b339b349b359b369b359b77726974659b309b319b329b339b349b359b369b309b63616c6c9b309b319b329b339b349b359b369b309b696e639b309b319b329b339b349b359b369b2d319b6e65737465649b309b319b31309b31319b32309b32319b33309b33319b34309b34319b35309b35319b369b329b76737465709b309b329b349b369b389b31309b31329b766e6567737465709b31309b379b349b319b2d329b2d359b766c696d737465709b309b339b369b399b31329b7374657077726974659b309b329b349b369b389b31309b31329b7374657063616c6c9b309b329b349b369b389b31309b31329b7374657073656c669b319b329b339b349b359b369b379b389b399b31309b31319b696e69746164649b339b369b399b31329b696e69747375629b359b379b399b31319b'
run_case mc-for-const '706f739b319b329b339b349b6e65679b339b329b319b309b7a65726f9b309b319b6e6f72756e2b9b319b6e6f72756e2d9b309b73746570329b309b329b349b369b389b737465706d329b369b349b329b309b2d329b6e6567696e69749b2d339b309b339b369b657869749b319b329b339b349b766172696e69749b329b339b349b359b6e65737465649b31319b31329b31339b32319b32329b32339b339b349b6c617267659b3235309b3235319b3235329b3235339b3235349b3235359b3235369b3235379b3235389b3235399b3236309b3236319b777261706e65679b2d33323736309b2d33323735389b2d33323735369b2d33323735349b2d33323735329b2d33323735309b2d33323734389b7265749b339b309b636f6e73747661729b383132389b3132389b636f6e7374657870729b383030319b3132379b636f6e7374737465709b3337389b3132349b636f6e7374737465707661729b33309b31329b6e6f74636f6e73749b32389b389b7265616466697273749b309b34359b31309b74776f73746f7265739b369b349b696e637661729b32319b379b70726f635f726561649b319b379b'

if [ "$fail" -ne 0 ]; then
    echo "check-mc-corpus: FAILED ($checked cases)" >&2
    exit 1
fi
echo "check-mc-corpus: $checked programs compile and run"
