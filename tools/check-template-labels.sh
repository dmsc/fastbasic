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

# check-template-labels.sh: fixed MC fragments must not use a local JMP.
#
# Local template labels (@mc_*) are assembled to relative branches.  A local
# JMP would force the template generator to keep an absolute local label.
# Branches to parser labels (%1/%2) and the USR trampoline labels are allowed.
#
# Run from the repository root after "make test".

set -eu

status=0

scan() {
    if grep -nE 'jmp(\\t|[[:space:]])+@mc_' "$@" | grep -v '@mc_usr_'; then
        echo "error: local JMP in a fixed MC fragment" >&2
        status=1
    fi
}

scan src/compiler/mcode.cc

if [ -d build/tests-mc ]; then
    scan build/tests-mc/*.asm
fi

if [ "$status" -ne 0 ]; then
    exit 1
fi
echo "MC template labels: no local JMP in fixed fragments"
