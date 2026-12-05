#!/bin/sh
# Run 6502 MC unit-test XEX files and check their P/F status protocol.

set -eu

ATARISIM=${ATARISIM:-testsuite/mini65/build/atarisim}
if [ "$#" -eq 0 ]; then
    set -- build/bin/mc-unit-*.xex
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp/opencode}/mc-unit.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

status=0
for xex in "$@"; do
    name=$(basename "$xex" .xex)
    if ! timeout 20s "$ATARISIM" -o noeditor "$xex" >"$tmp/$name.out" 2>"$tmp/$name.err"; then
        printf 'mc-unit: %s: \033[41m simulator failed \033[0m\n' "$name" >&2
        cat "$tmp/$name.err" >&2
        status=1
        continue
    fi
    result=$(cat "$tmp/$name.out")
    case "$result" in
        P)
            printf 'mc-unit: %s: \033[42m passed \033[0m\n' "$name"
            ;;
        F*)
            printf 'mc-unit: %s: \033[41m FAILED \033[0m (%s)\n' "$name" "$result" >&2
            status=1
            ;;
        *)
            printf 'mc-unit: %s: \033[41m bad status \033[0m (%s)\n' "$name" "$result" >&2
            cat "$tmp/$name.err" >&2
            status=1
            ;;
    esac
done
exit "$status"
