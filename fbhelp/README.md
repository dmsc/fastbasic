# FastBasic Help Viewer

`fbhelp` is the structured, compressed help viewer used by the FastBasic
Atari 8-bit disk distribution, together with the host converter that builds its
`MANUAL.FBH` data file from `manual.md`.

The viewer opens `D:MANUAL.FBH` and provides generated Contents and Keywords
pages, prefix search, page scrolling, link navigation, history, and
previous/next page navigation.

## Build outputs

The main FastBasic build produces:

- `build/bin/mkfbh` - host converter from Markdown to `FBH3`
- `build/bin/fbhelp.xex` - native Atari 8-bit viewer
- `build/disk/fbhelp.com` - viewer copied into the ATR
- `build/disk/manual.fbh` - converted manual placed in the ATR

`manual.fbh` is generated from `manual.md` only.  The Atari 5200 appendix
(`a5200.md`) remains available for the PDF manual but is not included in the
Atari 8-bit help file.

The zx02 compressor needed by `mkfbh` is built into the converter from the
vendored library sources under `src/zx02_lib/`; no external compressor tool is
required.

## Layout

- `src/fbh_format.h` - FBH3 constants and little-endian helpers
- `src/mkfbh.c` - Markdown-to-FBH3 converter
- `src/zx02_lib/` - vendored zx02 compressor library and licenses
- `src/atari/fbhelp.asm` - native viewer
- `src/atari/zx02_dec.asm` - ca65 zx02 decoder
- `src/atari/fbhelp.cfg` - minimal `CODE`/`DATA`/`HEAP` linker config
- `FBH-FORMAT.md` - container and display-stream format specification

## Building and running the converter

Normal FastBasic builds create the converter and the ATR files.  To rebuild only
the generated help file after editing `manual.md`:

```sh
make build/disk/manual.fbh
```

Or run the converter directly:

```sh
build/bin/mkfbh --version 5.0-beta --stats manual.md build/MANUAL.FBH
```

Converter options:

- `--chunk-size N` - target raw chunk size (default 4096); a single larger
  page is placed in its own chunk with a warning
- `--version STR` - replacement for `%VERSION%` in the manual
- `--no-prefix` - compress without using the index dictionary
- `--raw` - write uncompressed index and chunks for debugging
- `--stats` - print page/alias/chunk and compression statistics

## Viewer controls

- `C` / `K` / `S` / `/` / `?` - Contents / Keywords / Search
- `Up` / `Down` - select the nearest visible link, or scroll one line
- `Tab` / `Right` - next visible link, or scroll one line
- `Left` - previous visible link, or scroll one line
- `P` / `N` - previous / next page in document order
- `Space` / `Backspace` - scroll down / up one full page
- `Enter` - open selected page or link
- `Esc` - go back through history
- `q` - quit

## Manual format notes

The converter expects the structure used by `manual.md`:

- setext headings (`===` for chapters, `---` for sections)
- statement entries in the `List Of Statements` chapter as contiguous bold
  signature lines
- function bullet entries inside the standard function sections

Prose is re-wrapped by the converter to 40 columns.  Code blocks and tables are
pre-rendered to at most 40 columns, so keep examples and tables narrow enough
for the Atari screen.  Markdown footnotes and external links are not specially
rendered and should be avoided or rewritten as plain text for the help file.
