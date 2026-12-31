/*
 * FastBasic Help container format (FBH3)
 *
 * Little-endian on-disk format.  A 12-byte header is followed by one zx02
 * stream (the index) and then the compressed page chunks.  The decompressed
 * index has a fixed table order and power-of-two record sizes:
 *
 *   chunk table (chunk_count * 4)
 *   page table  (page_count * 8)
 *   alias table (alias_count * 4)
 *   string pool (unique NUL-terminated strings, fills the rest of the index)
 *
 * Chunks are compressed using the page/alias/string part of the index as a
 * dictionary prefix.  Each page's display stream is NUL-terminated inside
 * its chunk; the final two bytes of each page record are reserved zeros.
 */
#ifndef FBH_FORMAT_H
#define FBH_FORMAT_H

#include <stdint.h>

#define FBH_MAGIC "FBH3"

/* On-disk sizes. */
#define FBH_HEADER_SIZE 12
#define FBH_PAGE_SIZE 8
#define FBH_ALIAS_SIZE 4
#define FBH_CHUNK_SIZE 4

/* Format limits. */
#define FBH_MAX_PAGE_COUNT 255
#define FBH_MAX_ALIAS_COUNT 255
#define FBH_MAX_CHUNK_COUNT 127
#define FBH_MAX_CHUNK_RAW 4096

/* Header field offsets. */
#define FBH_OFF_MAGIC 0
#define FBH_OFF_FLAGS 4
#define FBH_OFF_PAGE_COUNT 5
#define FBH_OFF_ALIAS_COUNT 6
#define FBH_OFF_CHUNK_COUNT 7
#define FBH_OFF_INDEX_SIZE 8
#define FBH_OFF_DATA_OFFSET 10

/* Container flags. */
#define FBH_FLAG_RAW_CHUNKS 0x01 /* debug: index and chunks are uncompressed */

/* Page record field offsets. */
#define FBH_PAGE_TITLE_OFF 0
#define FBH_PAGE_PARENT 2
#define FBH_PAGE_CHUNK 3
#define FBH_PAGE_OFFSET 4
#define FBH_PAGE_RESERVED 6 /* two reserved zero bytes */

/* Page chunk field: chunk index 0..126, or 0x7F for a page with no body.
   Bit 7 is reserved and must be zero. */
#define FBH_PAGE_NO_CHUNK 0x7F
#define FBH_NO_PAGE 0xFF

/* Alias record field offsets. */
#define FBH_ALIAS_KEY_OFF 0
#define FBH_ALIAS_PAGE 2

/* Chunk record field offsets.  length is stored bytes (compressed length, or
   raw length in debug mode); uncompressed length is derived from pages. */
#define FBH_CHUNK_DATA_OFF 0
#define FBH_CHUNK_LENGTH 2

/* Display text stream tokens.  Printable ASCII bytes are text; these
   high-bit bytes introduce structure. */
#define FBH_CHAR_LINK_START 0x80 /* followed by 1-byte page index */
#define FBH_CHAR_LINK_END 0x81   /* end current link */
#define FBH_CHAR_EOL 0x9B        /* end of normal visual line */
#define FBH_CHAR_EOL_HEADING 0x9C /* end of heading/title line */
#define FBH_CHAR_EOL_CODE 0x9D   /* end of code/table line */

enum FbhLineClass {
    FBH_LINE_NORMAL = 0,
    FBH_LINE_HEADING = 1,
    FBH_LINE_CODE = 2,
};

static inline uint16_t fbh_rd16(const uint8_t *p)
{
    return (uint16_t)(p[0] | ((uint16_t)p[1] << 8));
}

static inline void fbh_wr16(uint8_t *p, uint16_t v)
{
    p[0] = (uint8_t)(v & 0xFF);
    p[1] = (uint8_t)((v >> 8) & 0xFF);
}

#endif
