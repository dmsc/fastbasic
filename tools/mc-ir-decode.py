#!/usr/bin/env python3
#
# FastBasic - Fast basic interpreter for the Atari 8-bit computers
# Copyright (C) 2017-2026 Daniel Serpell
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 2 of the License, or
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

"""Decode a dumped Atari memory image as a FastBasic MC IR stream.

The native MC compiler keeps the IR in RAM.  A simulator can dump RAM at a
chosen PC (for example, at the start of mc_peep_run or after a peephole
phase).  This tool finds the IR from the compiler's link symbols and decodes
it using the target's canonical MC token table.

Examples:

    tools/mc-ir-decode.py dump.bin --lbl build/bin/fbc.lbl
    tools/mc-ir-decode.py dump.bin --lbl build/bin/fbci.lbl --target int
    tools/mc-ir-decode.py dump.bin --lbl build/bin/fbc.lbl --format compact
    tools/mc-ir-decode.py dump.hex --format text --lbl build/bin/fbc.lbl

Supported dump formats:

    raw     64 KiB image at $0000-$FFFF, or a smaller image with --base.
    xex     Atari XEX chunks, loaded at their declared addresses.
    text    Lines such as "B800: 09 52 3C ..." or "B800 09 52 3C ...".
    auto    Detect the above (default).

The IR is located with mc_ir_page/mc_ir_end (or __HEAP_RUN__ before the IR
move).  Labels are reconstructed from mc_label_order_base/count and
mc_target_base when present; use --no-labels to disable them.

"""

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

RAM_SIZE = 0x10000


class DecodeError(Exception):
    pass


def parse_addr(value):
    """Parse 0x1234, $1234, 1234h or a decimal address."""
    if isinstance(value, int):
        return value
    text = value.strip()
    if text.startswith("$"):
        return int(text[1:], 16)
    if text.lower().startswith("0x"):
        return int(text, 16)
    if text.lower().endswith("h"):
        return int(text[:-1], 16)
    return int(text, 0)


def _parse_named_addr(value, symbols, what):
    if value is None:
        return None
    name = value.lstrip(".-")
    if name in symbols:
        return symbols[name]
    try:
        return parse_addr(value)
    except ValueError:
        raise DecodeError(f"unknown {what} address or symbol: {value!r}")


class Memory:
    def __init__(self):
        self.data = bytearray(RAM_SIZE)
        self.covered = bytearray(RAM_SIZE)
        self.warnings = []

    def write(self, addr, data):
        if addr < 0 or addr + len(data) > RAM_SIZE:
            raise DecodeError(
                f"dump range ${addr:04X}-${addr + len(data) - 1:04X} "
                "does not fit in 64 KiB"
            )
        self.data[addr:addr + len(data)] = data
        self.covered[addr:addr + len(data)] = b"\x01" * len(data)

    def read(self, addr, size=1):
        if addr < 0 or size < 0 or addr + size > RAM_SIZE:
            raise DecodeError(f"address ${addr:04X} outside 64 KiB")
        if not all(self.covered[addr:addr + size]):
            raise DecodeError(f"address ${addr:04X} is not present in the dump")
        return bytes(self.data[addr:addr + size])

    def read8(self, addr):
        return self.read(addr, 1)[0]

    def read16(self, addr):
        return int.from_bytes(self.read(addr, 2), "little")


def load_raw(path, base=0):
    raw = Path(path).read_bytes()
    mem = Memory()
    mem.write(base, raw)
    return mem


def looks_like_xex(raw):
    if len(raw) < 6:
        return False
    if raw[:2] == b"\xff\xff":
        return True
    start = int.from_bytes(raw[0:2], "little")
    end = int.from_bytes(raw[2:4], "little")
    return start <= end < RAM_SIZE and 4 + (end - start + 1) <= len(raw)


def load_xex(path):
    raw = Path(path).read_bytes()
    mem = Memory()
    pos = 0
    chunks = 0
    while pos < len(raw):
        if pos + 2 <= len(raw) and raw[pos:pos + 2] == b"\xff\xff":
            pos += 2
            continue
        if pos + 4 > len(raw):
            raise DecodeError(f"truncated XEX chunk header at file offset {pos}")
        start = int.from_bytes(raw[pos:pos + 2], "little")
        end = int.from_bytes(raw[pos + 2:pos + 4], "little")
        if end < start:
            raise DecodeError(f"invalid XEX chunk ${start:04X}-${end:04X}")
        size = end - start + 1
        pos += 4
        if pos + size > len(raw):
            raise DecodeError(f"truncated XEX chunk at file offset {pos}")
        mem.write(start, raw[pos:pos + size])
        pos += size
        chunks += 1
    if not chunks:
        raise DecodeError("no XEX chunks found")
    return mem


_ADDR_LINE = re.compile(
    r"^\s*\$?([0-9A-Fa-f]{4,6})\s*:?\s+(.*)$"
)


def looks_like_text(raw):
    try:
        text = raw.decode("latin1")
    except Exception:
        return False
    for line in text.splitlines():
        if _ADDR_LINE.match(line):
            return True
    return False


def load_text(path):
    text = Path(path).read_text(encoding="latin1")
    mem = Memory()
    last_addr = None
    for lineno, line in enumerate(text.splitlines(), 1):
        m = _ADDR_LINE.match(line)
        if m:
            addr = int(m.group(1), 16)
            rest = m.group(2)
        elif last_addr is not None and re.search(r"\b[0-9A-Fa-f]{2}\b", line):
            addr = last_addr
            rest = line
        else:
            continue
        # Stop at an obvious text comment.
        rest = re.split(r"\s[;#]", rest, maxsplit=1)[0]
        values = re.findall(r"(?<![0-9A-Fa-f])([0-9A-Fa-f]{2})(?![0-9A-Fa-f])", rest)
        if not values:
            continue
        data = bytes(int(v, 16) for v in values)
        mem.write(addr, data)
        last_addr = addr + len(data)
    if not any(mem.covered):
        raise DecodeError("no address/data lines found in text dump")
    return mem


def load_memory(path, fmt="auto", base=0):
    raw = Path(path).read_bytes()
    if fmt == "auto":
        if len(raw) == RAM_SIZE:
            fmt = "raw"
        elif looks_like_xex(raw):
            fmt = "xex"
        elif looks_like_text(raw):
            fmt = "text"
        else:
            fmt = "raw"
    if fmt == "raw":
        return load_raw(path, base)
    if fmt == "xex":
        return load_xex(path)
    if fmt == "text":
        return load_text(path)
    raise DecodeError(f"unknown dump format: {fmt}")


def parse_lbl(path):
    symbols = {}
    line_re = re.compile(r"^\s*al\s+([0-9A-Fa-f]+)\s+(\S+)")
    assign_re = re.compile(
        r"^\s*([A-Za-z_.$][\w.$]*)\s*=\s*\$?([0-9A-Fa-f]+)\s*$"
    )
    for line in Path(path).read_text(encoding="latin1").splitlines():
        m = line_re.match(line)
        if m:
            addr = int(m.group(1), 16)
            name = m.group(2)
            symbols[name] = addr
            symbols[name.lstrip(".-")] = addr
            continue
        m = assign_re.match(line)
        if m:
            addr = int(m.group(2), 16)
            name = m.group(1)
            symbols[name] = addr
            symbols[name.lstrip(".-")] = addr
    if not symbols:
        raise DecodeError(f"no symbols found in {path}")
    return symbols


@dataclass
class TokenMeta:
    name: str
    ident: int
    size: int
    label_off: int
    var0: int
    var1: int
    var2: int
    pattern: str


def parse_token_def(path):
    metas = {}
    for line in Path(path).read_text(encoding="latin1").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) < 8:
            continue
        name = parts[0]
        try:
            ident = int(parts[1], 10)
            size = int(parts[3], 10)
            label_off = int(parts[4], 10)
            var0 = int(parts[5], 10)
            var1 = int(parts[6], 10)
            var2 = int(parts[7], 10)
        except ValueError:
            continue
        pattern = parts[8] if len(parts) > 8 else ""
        metas[ident] = TokenMeta(
            name, ident, size, label_off, var0, var1, var2, pattern
        )
    if not metas:
        raise DecodeError(f"no token definitions found in {path}")
    return metas


@dataclass
class Item:
    off: int
    tok: int
    meta: Optional[TokenMeta]
    raw_ops: bytes
    total: int
    kind: str  # "token", "data", "cstring"
    length: int = 0
    marker: bool = False


def token_meta_by_name(metas, name):
    for meta in metas.values():
        if meta.name == name:
            return meta
    return None


def decode_items(mem, ir_base, ir_len, metas):
    tok_data = token_meta_by_name(metas, "TOK_DATA")
    tok_cstring = token_meta_by_name(metas, "TOK_CSTRING")
    data_id = tok_data.ident if tok_data else None
    cstring_id = tok_cstring.ident if tok_cstring else None

    items = []
    off = 0
    while off < ir_len:
        addr = ir_base + off
        tok = mem.read8(addr)
        meta = metas.get(tok)

        if tok == data_id:
            if off + 3 > ir_len:
                raise DecodeError(f"truncated TOK_DATA at IR offset ${off:04X}")
            length = int.from_bytes(mem.read(addr + 1, 2), "little")
            marker = length == 0xFFFF
            payload = 0 if marker else length
            total = 3 + payload
            items.append(
                Item(off, tok, meta, mem.read(addr + 1, 2), total,
                     "data", payload, marker)
            )
        elif tok == cstring_id:
            if off + 2 > ir_len:
                raise DecodeError(
                    f"truncated TOK_CSTRING at IR offset ${off:04X}"
                )
            length = mem.read8(addr + 1)
            total = 2 + length
            items.append(
                Item(off, tok, meta, mem.read(addr + 1, 1 + length), total,
                     "cstring", length)
            )
        else:
            size = meta.size if meta else 0
            # 0xFE/0xFF are handled above; a missing token is not decodable.
            if meta is None:
                raise DecodeError(
                    f"unknown token ${tok:02X} at IR offset ${off:04X}"
                )
            if size >= 0xFE:
                raise DecodeError(
                    f"special token {meta.name} without a handler at "
                    f"IR offset ${off:04X}"
                )
            total = 1 + size
            items.append(
                Item(off, tok, meta, mem.read(addr + 1, size), total, "token")
            )

        if total <= 0 or off + total > ir_len:
            raise DecodeError(
                f"item at IR offset ${off:04X} overruns IR end "
                f"(${off + total:04X} > ${ir_len:04X})"
            )
        off += total

    if off != ir_len:
        raise DecodeError(
            f"IR walk ended at ${off:04X}, expected ${ir_len:04X}"
        )
    return items


def read_labels(mem, symbols, ir_len, warnings):
    order_base_sym = symbols.get("mc_label_order_base")
    order_count_sym = symbols.get("mc_label_order_count")
    target_base_sym = symbols.get("mc_target_base")
    if not (order_base_sym and order_count_sym and target_base_sym):
        return {}
    try:
        order_base = mem.read16(order_base_sym)
        count = mem.read8(order_count_sym)
        target_base = mem.read16(target_base_sym)
    except DecodeError as exc:
        warnings.append(f"labels disabled: {exc}")
        return {}
    if count == 0 or count > 255:
        return {}
    labels = {}
    for pos in range(count):
        try:
            num = mem.read8(order_base + pos)
            off = mem.read16(target_base + 3 * num)
        except DecodeError as exc:
            warnings.append(f"label {pos} skipped: {exc}")
            continue
        if off > ir_len:
            warnings.append(
                f"label {num} target ${off:04X} outside IR length ${ir_len:04X}"
            )
            continue
        labels.setdefault(off, []).append(num)
    for off in labels:
        labels[off].sort()
    return labels


def _escape_bytes(data):
    out = []
    for b in data:
        if b == 0x22:
            out.append('\\"')
        elif b == 0x5C:
            out.append("\\\\")
        elif 0x20 <= b < 0x7F:
            out.append(chr(b))
        elif b == 0x9B:
            out.append("\\n")
        else:
            out.append(f"\\x{b:02X}")
    return "".join(out)


def _pattern_fields(meta, raw_ops):
    fields = []
    if not meta or not meta.pattern or meta.pattern == "-":
        if raw_ops:
            fields.append("bytes=" + " ".join(f"{b:02X}" for b in raw_ops))
        return fields

    widths = {"b": 1, "w": 2, "v": 1, "l": 2, "f": 6}
    i = 0
    for kind in meta.pattern:
        width = widths.get(kind)
        if width is None or i + width > len(raw_ops):
            break
        value = int.from_bytes(raw_ops[i:i + width], "little")
        if kind == "w":
            fields.append(f"word=0x{value:04X}")
        elif kind == "l":
            fields.append(f"label=0x{value:04X}")
        elif kind == "v":
            fields.append(f"var=0x{value:02X}")
        elif kind == "b":
            fields.append(f"byte=0x{value:02X}")
        else:
            fields.append(
                "float=" + " ".join(f"{b:02X}" for b in raw_ops[i:i + width])
            )
        i += width
    if i < len(raw_ops):
        fields.append(
            "bytes=" + " ".join(f"{b:02X}" for b in raw_ops[i:])
        )
    return fields


def format_item(item, mem, data_bytes):
    meta = item.meta
    name = meta.name if meta else f"TOK_{item.tok:02X}"
    fields = []


    if item.kind == "data":
        if item.marker:
            fields.append("marker")
        else:
            fields.append(f"len={item.length}")
            if data_bytes:
                payload = mem.read(
                    item.addr + 3, min(item.length, data_bytes)
                )
                fields.append(
                    "data=" + " ".join(f"{b:02X}" for b in payload)
                )
                if item.length > data_bytes:
                    fields.append("...")
    elif item.kind == "cstring":
        fields.append(f"len={item.length}")
        chars = item.raw_ops[1:1 + item.length]
        fields.append(f'string="{_escape_bytes(chars)}"')
    else:
        fields.extend(_pattern_fields(meta, item.raw_ops))

    return name, fields


def compact_operands(item, mem):
    if item.kind == "data":
        return ":?"
    if item.kind == "cstring":
        out = [":" + format(item.length, "02X")]
        out.extend(":" + format(b, "02X") for b in item.raw_ops[1:1 + item.length])
        return "".join(out)

    meta = item.meta
    if not meta:
        return ""
    out = []
    i = 0
    while i < len(item.raw_ops):
        if meta.label_off == i:
            out.append(":L")
            i += 2
        else:
            out.append(":" + format(item.raw_ops[i], "02X"))
            i += 1
    return "".join(out)


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Decode a dumped Atari memory image as FastBasic MC IR.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=__doc__,
    )
    parser.add_argument("dump", help="memory dump file")
    parser.add_argument("--lbl", help="ld65 label file (for IR symbols)")
    parser.add_argument(
        "--tokens",
        help="mc-tokens.def path (default: build/gen/atari-<target>/mc-tokens.def)",
    )
    parser.add_argument(
        "--target", choices=("fp", "int"), default=None,
        help="token table target (default: infer from --lbl, else fp)",
    )
    parser.add_argument(
        "--format", choices=("auto", "raw", "xex", "text"), default="auto",
        help="dump format (default: auto)",
    )
    parser.add_argument(
        "--base", type=parse_addr, default=0,
        help="load address for raw dumps (default: 0)",
    )
    parser.add_argument("--ir-base", help="override IR base address or symbol")
    parser.add_argument("--ir-end", help="override IR end address or symbol")
    parser.add_argument(
        "--no-labels", action="store_true", help="do not reconstruct Lxx items"
    )
    parser.add_argument(
        "--compact", action="store_true",
        help="print the native Txx[:operands] stream instead of a table",
    )
    parser.add_argument(
        "--data-bytes", type=int, default=16,
        help="DATA/CSTRING preview bytes (0 disables DATA preview)",
    )
    parser.add_argument(
        "--max-items", type=int, default=0,
        help="stop after this many items (0 = no limit)",
    )
    parser.add_argument(
        "--quiet", action="store_true", help="do not print the header"
    )
    args = parser.parse_args(argv)

    if args.target is None:
        if args.lbl and "fbci" in Path(args.lbl).name:
            args.target = "int"
        else:
            args.target = "fp"
    if args.tokens is None:
        args.tokens = str(
            Path("build") / "gen" / f"atari-{args.target}" / "mc-tokens.def"
        )

    try:
        symbols = parse_lbl(args.lbl) if args.lbl else {}
        metas = parse_token_def(args.tokens)

        ir_base = _parse_named_addr(args.ir_base, symbols, "IR base")
        ir_end = _parse_named_addr(args.ir_end, symbols, "IR end")

        if ir_base is None:
            page_sym = symbols.get("mc_ir_page")
            if page_sym is None:
                raise DecodeError(
                    "no --ir-base and no mc_ir_page symbol; pass --lbl or "
                    "--ir-base"
                )
            page = None
            # The dump is loaded after we know the IR address, but the page
            # byte is in the dump; delay the read below.
        if ir_end is None:
            end_sym = symbols.get("mc_ir_end")
            if end_sym is None:
                raise DecodeError(
                    "no --ir-end and no mc_ir_end symbol; pass --lbl or "
                    "--ir-end"
                )

        mem = load_memory(args.dump, args.format, args.base)

        if ir_base is None:
            page = mem.read8(page_sym)
            if page == 0:
                heap_sym = symbols.get("__HEAP_RUN__")
                if heap_sym is not None:
                    page = (heap_sym >> 8) & 0xFF
            if page == 0:
                raise DecodeError("mc_ir_page is zero and no usable HEAP symbol")
            ir_base = page << 8
        if ir_end is None:
            ir_end = mem.read16(end_sym)

        if ir_end <= ir_base:
            raise DecodeError(
                f"invalid IR range ${ir_base:04X}-${ir_end:04X}"
            )
        ir_len = ir_end - ir_base
        if ir_len > RAM_SIZE:
            raise DecodeError(f"IR length ${ir_len:04X} is too large")

        items = decode_items(mem, ir_base, ir_len, metas)
        for item in items:
            item.addr = ir_base + item.off

        labels = {}
        if not args.no_labels and symbols:
            labels = read_labels(mem, symbols, ir_len, mem.warnings)

        token_offsets = {item.off for item in items}
        token_offsets.add(ir_len)
        for off in sorted(labels):
            if off not in token_offsets:
                mem.warnings.append(
                    f"label(s) at IR offset ${off:04X} do not fall on an item "
                    "boundary; skipped"
                )

        if not args.quiet:
            print(
                f"# dump={args.dump} format={args.format} "
                f"IR=${ir_base:04X}-${ir_end:04X} "
                f"({ir_len} bytes), {len(items)} items",
                file=sys.stderr,
            )
            for warning in mem.warnings:
                print(f"# warning: {warning}", file=sys.stderr)

        # Only labels on real item boundaries are printed.
        label_out = {
            off: labs for off, labs in labels.items() if off in token_offsets
        }
        limit = args.max_items if args.max_items > 0 else len(items)

        if args.compact:
            emitted = 0
            for item in items:
                for lab in label_out.get(item.off, []):
                    sys.stdout.write(f"L{lab:02X} ")
                sys.stdout.write(f"T{item.tok:02X}")
                sys.stdout.write(compact_operands(item, mem))
                sys.stdout.write(" ")
                emitted += 1
                if emitted >= limit:
                    break
            for lab in label_out.get(ir_len, []):
                sys.stdout.write(f"L{lab:02X} ")
            sys.stdout.write("\n")
            return 0

        emitted = 0
        for item in items:
            for lab in label_out.get(item.off, []):
                print(f"{item.addr:04X}  L{lab:02X}")
            name, fields = format_item(item, mem, args.data_bytes)
            raw = f"{item.tok:02X}"
            if item.kind == "data":
                if item.marker:
                    raw += " FF FF"
                else:
                    raw += f" {item.length & 0xFF:02X} {item.length >> 8:02X}"
            elif item.kind == "cstring":
                raw += " " + " ".join(f"{b:02X}" for b in item.raw_ops)
            elif item.raw_ops:
                raw += " " + " ".join(f"{b:02X}" for b in item.raw_ops)
            suffix = ("  " + " ".join(fields)) if fields else ""
            print(f"{item.addr:04X}  {raw:<18} {name}{suffix}")
            emitted += 1
            if emitted >= limit:
                break
        for lab in label_out.get(ir_len, []):
            print(f"{ir_base + ir_len:04X}  L{lab:02X}")
        return 0
    except (DecodeError, OSError) as exc:
        print(f"mc-ir-decode: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
