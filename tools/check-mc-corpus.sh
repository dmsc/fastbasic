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

FBCIMC=${FBCIMC:-build/bin/fbcimc-xextest.xex}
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
    if ! timeout 30s "$ATARISIM" -b -o noeditor "$FBCIMC" \
            < "$atb" > "$tmp/$name.xex" 2> "$tmp/$name.gen.err"; then
        echo "check-mc-corpus: $name: compiler failed" >&2
        cat "$tmp/$name.gen.err" >&2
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

if [ "$fail" -ne 0 ]; then
    echo "check-mc-corpus: FAILED ($checked cases)" >&2
    exit 1
fi
echo "check-mc-corpus: $checked programs compile and run"
