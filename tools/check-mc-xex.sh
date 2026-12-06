#!/bin/sh
#
# FastBasic - Fast basic interpreter for the Atari 8-bit computers
# Copyright (C) 2017-2026 Daniel Serpell
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 2 of the License, or
# (at your option) any later version.

# Compile small supported programs to XEX files and run them in atarisim.
# The cases exercise the native MC compiler's code generation, error paths,
# and file handling.

set -eu

FBCIMC=${FBCIMC:-build/bin/fbci.xex}
ATARISIM=${ATARISIM:-testsuite/mini65/build/atarisim}
PROFILE_FILE=${PROFILE_FILE:-}
TIMEOUT=${TIMEOUT:-20}

run_timeout()
{
    if command -v timeout >/dev/null 2>&1; then
        timeout "${TIMEOUT}s" "$@"
    elif command -v gtimeout >/dev/null 2>&1; then
        gtimeout "${TIMEOUT}s" "$@"
    elif command -v perl >/dev/null 2>&1; then
        perl -e '$SIG{ALRM} = sub { exit 124 }; alarm shift; exec @ARGV' \
            "$TIMEOUT" "$@"
    else
        "$@"
    fi
}

if [ ! -f "$FBCIMC" ]; then
    echo "check-mc-xex: $FBCIMC not found; run make first" >&2
    exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/mc-xex.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

# Compiler invocations can optionally merge into an atarisim profile.  Do not
# profile the generated programs: only the compiler is under test here.
run_compiler()
{
    if [ -n "$PROFILE_FILE" ]; then
        run_timeout "$ATARISIM" -P "$PROFILE_FILE" "$@"
    else
        run_timeout "$ATARISIM" "$@"
    fi
}

checked=0
fail=0

run_case()
{
    name=$1
    source=$2
    expect=$3

    printf '%s\n' "$source" | LC_ALL=C awk '{ printf "%s%c", $0, 155 }' > "$tmp/$name.atb"
    case ${4:-command} in
        command)
            set -- "$name.atb" "$name.xex"
            input=/dev/null
            ;;
        console)
            set --
            printf '%s\233%s\233' "$name.atb" "$name.xex" > "$tmp/$name.input"
            input="$tmp/$name.input"
            ;;
        console-device)
            set --
            printf 'D1:%s\233D1:%s\233' "$name.atb" "$name.xex" > "$tmp/$name.input"
            input="$tmp/$name.input"
            ;;
        output)
            set -- "$name.atb"
            printf '%s\233' "$name.xex" > "$tmp/$name.input"
            input="$tmp/$name.input"
            ;;
        *)
            echo "check-mc-xex: $name: unknown filename mode '$4'" >&2
            fail=1
            return
            ;;
    esac
    if ! run_compiler -b -o noeditor -R "$tmp" "$FBCIMC" \
            "$@" < "$input" > "$tmp/$name.console" 2> "$tmp/$name.gen.err"; then
        echo "check-mc-xex: $name: compiler failed" >&2
        cat "$tmp/$name.console" "$tmp/$name.gen.err" >&2
        fail=1
        return
    fi
    if [ -s "$tmp/$name.gen.err" ]; then
        echo "check-mc-xex: $name: compiler diagnostics" >&2
        cat "$tmp/$name.gen.err" >&2
        fail=1
        return
    fi
    if [ ! -f "$tmp/$name.xex" ]; then
        echo "check-mc-xex: $name: compiler created no output file" >&2
        cat "$tmp/$name.console" >&2
        fail=1
        return
    fi
    size=$(wc -c < "$tmp/$name.xex")
    if [ "$size" -lt 32 ]; then
        echo "check-mc-xex: $name: output too short ($size bytes)" >&2
        fail=1
        return
    fi
    header=$(od -An -tx1 -N6 "$tmp/$name.xex" | tr -d ' \n')
    case $header in
        ffff0020*) ;;
        *)
            echo "check-mc-xex: $name: unexpected XEX header '$header'" >&2
            fail=1
            return
            ;;
    esac

    if ! run_timeout "$ATARISIM" -b -o noeditor "$tmp/$name.xex" \
            > "$tmp/$name.out" 2> "$tmp/$name.err"; then
        echo "check-mc-xex: $name: emitted program failed to run" >&2
        cat "$tmp/$name.err" >&2
        fail=1
        return
    fi
    if [ -s "$tmp/$name.err" ]; then
        echo "check-mc-xex: $name: runtime diagnostics" >&2
        cat "$tmp/$name.err" >&2
        fail=1
        return
    fi
    got=$(od -v -An -tx1 "$tmp/$name.out" | tr -d ' \n')
    if [ "$got" != "$expect" ]; then
        echo "check-mc-xex: $name: expected output '$expect', got '$got'" >&2
        fail=1
        return
    fi
    checked=$((checked + 1))
}

run_error_case()
{
    name=$1
    source=$2
    expect=$3

    printf '%s\n' "$source" | LC_ALL=C awk '{ printf "%s%c", $0, 155 }' > "$tmp/$name.atb"
    status=0
    run_compiler -b -o noeditor -R "$tmp" "$FBCIMC" \
            "$name.atb" "$name.xex" < /dev/null \
            > "$tmp/$name.out" 2> "$tmp/$name.err" || status=$?
    cat "$tmp/$name.out" "$tmp/$name.err" > "$tmp/$name.diag"
    if [ "$status" -eq 124 ] || ! LC_ALL=C grep -aFq "$expect" "$tmp/$name.diag"; then
        echo "check-mc-xex: $name: expected error '$expect' (status $status)" >&2
        cat "$tmp/$name.diag" >&2
        fail=1
        return
    fi
    checked=$((checked + 1))
}

run_file_error_case()
{
    name=$1
    source=$2
    expect=$3
    output=${4:-$name.xex}

    if [ "$source" != "-" ]; then
        printf '%s\n' "$source" | LC_ALL=C awk '{ printf "%s%c", $0, 155 }' > "$tmp/$name.atb"
    fi
    rm -f "$tmp/$output"
    status=0
    run_compiler -b -o noeditor -R "$tmp" "$FBCIMC" \
            "$name.atb" "$output" < /dev/null \
            > "$tmp/$name.out" 2> "$tmp/$name.err" || status=$?
    cat "$tmp/$name.out" "$tmp/$name.err" > "$tmp/$name.diag"
    if [ "$status" -eq 124 ] || ! LC_ALL=C grep -aFq "$expect" "$tmp/$name.diag"; then
        echo "check-mc-xex: $name: expected file error '$expect' (status $status)" >&2
        cat "$tmp/$name.diag" >&2
        fail=1
        return
    fi
    if [ -e "$tmp/$output" ]; then
        echo "check-mc-xex: $name: failed open created an output file" >&2
        fail=1
        return
    fi
    checked=$((checked + 1))
}

run_eof_case()
{
    name=$1
    source=$2
    expect=$3

    printf '%s' "$source" > "$tmp/$name.atb"
    if ! run_compiler -b -o noeditor -R "$tmp" "$FBCIMC" \
            "$name.atb" "$name.xex" < /dev/null \
            > "$tmp/$name.console" 2> "$tmp/$name.gen.err"; then
        echo "check-mc-xex: $name: compiler failed" >&2
        cat "$tmp/$name.console" "$tmp/$name.gen.err" >&2
        fail=1
        return
    fi
    if [ -s "$tmp/$name.gen.err" ]; then
        echo "check-mc-xex: $name: compiler diagnostics" >&2
        cat "$tmp/$name.gen.err" >&2
        fail=1
        return
    fi
    if ! run_timeout "$ATARISIM" -b -o noeditor "$tmp/$name.xex" \
            > "$tmp/$name.out" 2> "$tmp/$name.err"; then
        echo "check-mc-xex: $name: emitted program failed to run" >&2
        cat "$tmp/$name.err" >&2
        fail=1
        return
    fi
    if [ -s "$tmp/$name.err" ]; then
        echo "check-mc-xex: $name: runtime diagnostics" >&2
        cat "$tmp/$name.err" >&2
        fail=1
        return
    fi
    got=$(od -v -An -tx1 "$tmp/$name.out" | tr -d ' \n')
    if [ "$got" != "$expect" ]; then
        echo "check-mc-xex: $name: expected output '$expect', got '$got'" >&2
        fail=1
        return
    fi
    checked=$((checked + 1))
}

run_case one '? 1' '319b'
run_case zero '? 0' '309b'
run_case add '? 2+3' '359b'
run_case word '? 300' '3330309b'
run_case shortstr '? "Hi"' '48699b'
run_case string '? "Hey"' '4865799b'
run_case longstr '? "Hello"' '48656c6c6f9b'
run_case vars 'A=1
A=2
? A' '329b'
run_case var300 'A=300
? A' '3330309b'
run_case negloop 'FOR I=3 TO 1 STEP -1
? I
NEXT' '339b329b319b'
run_case nested 'FOR I=1 TO 2
 FOR J=1 TO 2
  ? I,J
 NEXT
NEXT' '3120202020202020319b3120202020202020329b3220202020202020319b3220202020202020329b'
run_case iftrue 'A=2
IF A=2 THEN ? 7
? 8' '379b389b'
run_case iffalse 'A=2
IF A=1 THEN ? 7
? 8' '389b'
run_case ifvar 'A=0
IF A THEN ? 1
? 2' '329b'
run_case arith 'A=1
A=A+1
? A' '329b'
run_case expr 'A=2
B=4
A=A
B=B
? (A+3)*(B-1)' '31359b'
run_case divide 'A=8
B=2
? A/B' '349b'
run_case const-arith '? -7*-3
? -7/3
? 7/-3
? -7 MOD 3
? 7 MOD -3
? -7/0
? 7/0
? -7 MOD 0
? 7 MOD 0
? 32767*2
? -32768/-1
? -32768 MOD -1' '32319b2d329b2d329b2d319b319b319b2d319b2d379b379b2d329b2d33323736389b309b'
run_case varlimit 'A=4
A=A
FOR I=1 TO A
 ? I
NEXT' '319b329b339b349b'
run_case varstep 'S=2
S=S
FOR I=0 TO 6 STEP S
 ? I
NEXT' '309b329b349b369b'
run_case varstepneg 'S=-2
S=S
FOR I=6 TO 0 STEP S
 ? I
NEXT' '369b349b329b309b'
run_case poke 'POKE 80,5
? PEEK(80)
IF PEEK(80) THEN ? 1
IF NOT PEEK(80) THEN ? 2
POKE 80,0
IF PEEK(80) THEN ? 3
IF NOT PEEK(80) THEN ? 4' '359b319b349b'
run_case pokevar 'A=80
POKE A,5
? PEEK(A)
B=PEEK(A)+1
? B' '359b369b'
run_case compare 'POKE 80,3
POKE 81,1
A=PEEK(80)
B=PEEK(81)
? A>B
? A<B
? A=B
? A<>B
IF A+0>B THEN ? 2' '319b309b309b319b329b'
run_case array 'DIM A(4)
FOR I=0 TO 4
 A(I)=I
NEXT
? A(0)
? A(4)' '309b349b'
run_case str 'T$="abc"
? T$' '6162639b'
run_case strcat 'T$="abc"
T$=+"def"
? T$' '6162636465669b'
run_case strarr 'DIM S$(2)
S$(1)="hi"
? S$(1)' '68699b'
run_case chr '? CHR$(72);CHR$(105)' '48699b'
run_case data 'DATA D() BYTE = 65,66,67
? CHR$(D(0));CHR$(D(1));CHR$(D(2))' '4142439b'
run_case varlimstep 'A=5
S=1
A=A
S=S
FOR I=0 TO A STEP S
 ? I
NEXT' '309b319b329b339b349b359b'
run_case subarray 'DIM P(4),T(3) BYTE
P(0)=85:P(1)=48
T(0)=65:T(1)=12
S=P(0)-T(0)
? S
S=P(1)-T(1)
? S' '32309b33369b'
run_case corpus 'A=0
FOR I=1 TO 5
  IF I=3
    A=A+10
  ELSE
    A=A+I
  ENDIF
NEXT I
WHILE A<30
  A=A+1
WEND
REPEAT
  A=A-1
UNTIL A=25
? A' '32359b'

many_src=
many_expect=
i=0
while [ $i -lt 40 ]; do
    many_src="${many_src}? 1
"
    many_expect="${many_expect}319b"
    i=$((i + 1))
done
run_case many "$many_src" "$many_expect"

fixup_src="POKE 80,1
"
fixup_expect=
i=0
while [ "$i" -lt 100 ]; do
    fixup_src="${fixup_src}IF PEEK(80) THEN ? 1
"
    fixup_expect="${fixup_expect}319b"
    i=$((i + 1))
done
run_case fixups100 "$fixup_src" "$fixup_expect"

highlabel_src="POKE 80,1
"
highlabel_expect=
i=0
while [ "$i" -lt 70 ]; do
    highlabel_src="${highlabel_src}IF PEEK(80) THEN ? 1
"
    highlabel_expect="${highlabel_expect}319b"
    i=$((i + 1))
done
run_case highlabels70 "$highlabel_src" "$highlabel_expect"

label_overflow_src=
i=0
while [ "$i" -lt 300 ]; do
    label_overflow_src="${label_overflow_src}IF PEEK(80) THEN ? 1
"
    i=$((i + 1))
done
run_error_case labels-overflow "$label_overflow_src" "out of memory"

code_overflow_src=
i=0
while [ "$i" -lt 2000 ]; do
    code_overflow_src="${code_overflow_src}? 1
"
    i=$((i + 1))
done
run_error_case code-overflow "$code_overflow_src" "program too large"

line255="'"
i=0
while [ "$i" -lt 254 ]; do
    line255="${line255}x"
    i=$((i + 1))
done
run_case line255 "${line255}
? 1" '319b'

line256="'"
i=0
while [ "$i" -lt 255 ]; do
    line256="${line256}x"
    i=$((i + 1))
done
run_error_case line256 "${line256}
? 1" "too long"
run_eof_case eof-no-eol '? 1' '319b'

data_overflow_src=
i=0
while [ "$i" -lt 65 ]; do
    data_overflow_src="${data_overflow_src}DATA D${i}() BYTE = 1
"
    i=$((i + 1))
done
run_error_case data-map-overflow "$data_overflow_src" "program too large"

# Filename interface: command line, console fallback for one or both names,
# implicit D:, and clean file-error exits.
run_case cli-console '? 42' '34329b' console
run_case cli-console-device '? 44' '34349b' console-device
run_case cli-output-prompt '? 43' '34339b' output
run_file_error_case cli-missing-input - "FILE ERROR"
run_file_error_case cli-output-error '? 1' "FILE ERROR" missing-dir/result.xex

if [ "$fail" -ne 0 ]; then
    echo "check-mc-xex: FAILED ($checked cases)" >&2
    exit 1
fi
echo "check-mc-xex: $checked programs compile and run"
