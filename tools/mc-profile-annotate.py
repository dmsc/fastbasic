#!/usr/bin/env python3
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

"""Insert unexecuted-gap markers into a mini65 merged profile.

The output is a copy of merged.txt with a marker between consecutive
instruction rows when their addresses are not contiguous.  Instruction rows
and the final summary lines are preserved unchanged.

Used by tools/profile-mc.sh, but also runnable directly:

    python3 tools/mc-profile-annotate.py merged.txt merged-gaps.txt
    python3 tools/mc-profile-annotate.py --max-gap 0 merged.txt all-gaps.txt
"""

import argparse
import re
import sys

ROW = re.compile(r"^\s*(\d+)\s+([0-9A-Fa-f]+)\s+(.*)$")
BYTE = re.compile(r"\[([0-9A-Fa-f]{2})\]")


def main():
    ap = argparse.ArgumentParser(
        description="Annotate a mini65 merged profile with address gaps"
    )
    ap.add_argument("input", help="merged.txt input")
    ap.add_argument("output", help="annotated output file")
    ap.add_argument(
        "--max-gap",
        type=lambda s: int(s, 0),
        default=0x1000,
        help="only mark gaps up to this many bytes; 0 marks all (default 0x1000)",
    )
    args = ap.parse_args()

    prev = None
    marked = 0
    with open(args.input, "r", errors="replace") as src, open(
        args.output, "w"
    ) as dst:
        for line in src:
            m = ROW.match(line)
            if not m:
                dst.write(line)
                continue

            addr = int(m.group(2), 16)
            rest = m.group(3)
            comment = rest.rsplit(";", 1)[1] if ";" in rest else ""
            nbytes = len(BYTE.findall(comment))
            if not nbytes:
                dst.write(line)
                continue

            if prev is not None:
                expected = prev[0] + prev[1]
                if addr > expected:
                    size = addr - expected
                    if args.max_gap == 0 or size <= args.max_gap:
                        dst.write(
                            f"; ~~~~~~~~ GAP 0x{expected:04X}-0x{addr - 1:04X} "
                            f"({size} bytes) ~~~~~~~~\n"
                        )
                        marked += 1

            dst.write(line)
            prev = (addr, nbytes)

    print(f"{args.output}: {marked} gaps marked", file=sys.stderr)


if __name__ == "__main__":
    main()
