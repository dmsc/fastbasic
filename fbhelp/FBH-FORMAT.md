# FBH3 help container

FBH3 is a little-endian structured help file.  A small 12-byte header is kept
uncompressed; everything after the header and before the chunk data is one
zx02 stream containing the fixed-layout index.  Page display text is stored in
independently compressed zx02 chunks, with each page stream terminated by a
NUL byte inside its chunk.

## Layout

```text
Header (12 bytes)
Index section (zx02 stream, data_offset - 12 bytes on disk;
               stored raw in debug mode)
Chunk data (compressed, or raw in debug mode)
```

The decompressed index (called the index tail) has a fixed layout and no
per-table offsets:

```text
Chunk table  (chunk_count * 4 bytes)
Page table   (page_count * 8 bytes)
Alias table  (alias_count * 4 bytes)
String pool  (NUL-terminated strings filling the rest of the index)
```

The viewer reads the header, reads `data_offset - 12` bytes of index, and
either decompresses the index tail (normal files) or copies it verbatim (raw
debug files).  Table locations are derived directly from the counts and the
power-of-two record sizes.

Chunks are compressed with a zx02 dictionary prefix made from the page table,
alias table and string pool (everything after the chunk table through the end
of the index tail).  At decompression time the index tail ends immediately
before the chunk output buffer, so that prefix is immediately before the
output buffer.  The chunk table is excluded because its records contain the
final chunk offsets and lengths after chunk compression.

The current FastBasic manual with 4 KB target chunks has a 3,526-byte
uncompressed index tail, compressed to 2,267 bytes; with 17 chunks it has
30,645 compressed chunk bytes and a total file size of 32,924 bytes (including
the 12-byte header).  Without the table dictionary prefix the file is 34,679
bytes, a 1,755-byte saving.

## Limits

- `page_count`: 1..255 (page indices 0..254)
- `alias_count`: 0..255
- `chunk_count`: 1..127 (chunk indices 0..126)
- raw chunk length: at most 4096 bytes including NUL page terminators
- page display body: at most 4095 bytes (plus its NUL terminator)
- total file size and index-tail size are 16-bit fields

## Header

| Offset | Size | Field |
| ---: | ---: | --- |
| 0 | 4 | magic `"FBH3"` |
| 4 | 1 | flags |
| 5 | 1 | `page_count` |
| 6 | 1 | `alias_count` |
| 7 | 1 | `chunk_count` |
| 8 | 2 | `index_size` (decompressed index tail bytes) |
| 10 | 2 | `data_offset` (file offset of chunk data) |

Flags: bit 0 (`0x01`) marks an uncompressed debug file (the index tail and
chunks are stored raw).  All other bits are reserved and must be zero.  The
native viewer accepts only normal compressed files (`flags == 0`).

## Page table

Each 8-byte record identifies a page and its position in the manual hierarchy.

| Offset | Size | Field |
| ---: | ---: | --- |
| 0 | 2 | title string offset in the string pool |
| 2 | 1 | parent page index (`0xFF` = root) |
| 3 | 1 | chunk byte |
| 4 | 2 | display stream offset inside decompressed chunk |
| 6 | 2 | reserved, must be zero |

The chunk byte stores a chunk index from 0 to 126, or `0x7F` for a page with
no body (an empty page).  Bit 7 is reserved and must be zero.

Page 0 is conventionally the generated **Contents** index and page 1 the
generated **Keywords** index (both root pages); manual pages follow in document
order.  Page kinds (chapter/section/statement/function) are no longer stored
in the file; the converter uses them while building the two generated front
pages.  Contents contains the flattened manual tree with indented links to
every manual page.  Keywords contains primary statement and
function aliases merged into one symbol-insensitively sorted list, laid out in
a four-column grid when the keywords fit in 40 columns (falling back
to fewer columns otherwise).  Both index pages are ordinary display-stream
pages with links.

Pages are always stored whole.  The converter appends a NUL terminator to
each nonempty display stream and packs each terminator-inclusive page into
the first chunk with room up to the chunk target, maximizing chunk fill.  A
single page stream larger than the target (but within `FBH_MAX_CHUNK_RAW`) is
placed alone in its own chunk with a warning; a page stream larger than the
hard limit is rejected.  Pages with no body use the special chunk byte and
have no terminator.

## Alias table

Sorted by uppercase key, used for search and the generated Keywords page.

| Offset | Size | Field |
| ---: | ---: | --- |
| 0 | 2 | key string offset in the string pool |
| 2 | 2 | page index |

## Chunk table

| Offset | Size | Field |
| ---: | ---: | --- |
| 0 | 2 | stored data offset (relative to header `data_offset`) |
| 2 | 2 | stored length (compressed length, or raw length in debug mode) |

The uncompressed length of a chunk is not stored; viewers decode it within
the 4096-byte raw chunk bound and locate each page stream by its NUL
terminator.  In debug raw mode, the stored length is the raw chunk length.
Each chunk is one zx02 stream, except in debug raw mode where both the index
and chunks are stored uncompressed.  Chunk offsets are relative to the header
field at offset 10 (the file offset of the compressed chunk data).

## String pool

NUL-terminated plain ASCII/ATASCII strings addressed by the page and alias
tables.  Each distinct string is stored once across both tables, so equal
page titles and alias keys always have the same offset.  Viewers may compare
string offsets/pointers instead of comparing contents.

## Display text stream

Each nonempty page stream starts at its page-record offset and ends at a NUL
byte (`0x00`); the terminator is not part of the displayed text.  Inside that
stream, each line is an already-wrapped visual line of at most 40 columns.
Printable ASCII bytes (`0x20`..`0x7E`) are text.  High-bit bytes introduce
structure:

- `$80 <page>`: start link to 1-byte page index
- `$81`: end link
- `$9B`: end of a normal visual line
- `$9C`: end of a heading/title visual line
- `$9D`: end of a code/table visual line

The line class is encoded in the EOL byte (`token - $9B` gives 0/1/2 for
normal, heading, and code/table), so styling adds no stream bytes.  Wrapped
continuation lines inherit the logical line's class.  Links are implicitly
closed at every end of line; there are no per-glyph style tokens.  Viewers may
render heading/code lines with a complete-line band and brighter text while
keeping inverse video exclusively for selected-link highlighting.

The converter joins the source manual's PDF line breaks within each paragraph
and list item, pre-wraps the resulting text to 40 columns with continuation
indentation, and emits those visual lines directly.  Fully bold title/signature
lines use the heading class; code-block lines and table body rows use the
code/table class; table header rows use the heading class.  Code blocks, tables
and the generated Keywords grid are also pre-rendered into lines of at most 40
columns.  Tables use aligned columns and fall back to short row-wise lines if
wider than the target width.  Pages with child pages get one linked line per
direct child appended after the page text by the converter.  The generated
Contents and Keywords pages use the same stream
format.  A link covers every byte of its text, including spaces between words,
so viewers highlight the whole linked phrase (and the spaces within it).
