;
; FastBasic Help Viewer for Atari 8-bit
; Direct-screen viewer with line-class DLI styling and inverse link selection.
;
; Assembles with ca65 (-t atari).  Linker config has only CODE/DATA/HEAP.
;

        .include "atari.inc"

; ----------------------------------------------------------------------
; Memory layout constants
; ----------------------------------------------------------------------

PREFIX_MAX      = 8192
CHUNK_MAX       = 4096
MAX_LINKS       = 255

; FBH3 header offsets
FBH_OFF_MAGIC        = 0
FBH_OFF_FLAGS        = 4
FBH_OFF_PAGE_COUNT   = 5
FBH_OFF_ALIAS_COUNT  = 6
FBH_OFF_CHUNK_COUNT  = 7
FBH_OFF_INDEX_SIZE   = 8
FBH_OFF_DATA_OFFSET  = 10

FBH_HEADER_SIZE = 12

; FBH3 record field offsets and markers
FBH_PAGE_TITLE_OFF  = 0
FBH_PAGE_PARENT     = 2
FBH_PAGE_CHUNK      = 3
FBH_PAGE_OFFSET     = 4
FBH_PAGE_RESERVED   = 6
FBH_PAGE_NO_CHUNK   = $7F
FBH_CHUNK_DATA_OFF  = 0
FBH_CHUNK_LENGTH    = 2

; Display stream tokens (high-bit bytes; printable bytes are text)
FBH_EOL             = $9B
FBH_EOL_HEADING     = $9C
FBH_EOL_CODE        = $9D
FBH_LINK_START      = $80
FBH_LINK_END        = $81

; Special page_id values / home page ids
PAGE_CONTENTS   = 0
PAGE_KEYWORDS   = 1
PAGE_SEARCH     = $FF

BODY_TOP  = 1
BODY_ROWS = 20

QUERY_MAX = 16
HISTORY_SIZE = 256

CACHE_LINES       = 255
CACHE_PADDING     = 192
LINE_CACHE_SIZE   = CACHE_LINES*40 + CACHE_PADDING
MAX_SEGS          = 255

SCAN_BETWEEN    = 0
SCAN_WORD       = 1
SCAN_NOWRAP     = 2
SCAN_LINE_START = 3

; Per-line-class COLPF1/COLPF2 colors: normal, heading, code/table.
STYLE_FG_NORMAL  = $CA
STYLE_FG_HEADING = $0E
STYLE_FG_CODE    = $0A
STYLE_BG_NORMAL  = $72
STYLE_BG_HEADING = $06
STYLE_BG_CODE    = $94

; DLI chrome colors (inverse header/footer rows use the normal foreground).
STYLE_BG_HEADER  = $00
STYLE_FG_FOOTER  = $00
STYLE_BG_FOOTER  = $C8

.globalzp offset_hi, zx0_src, zx0_dst, bitr, pntr

; ----------------------------------------------------------------------
; Zero page
; fbhelp variables and the included zx02 decoder share the ZEROPAGE segment.
; ----------------------------------------------------------------------

        .zeropage

buf_ptr:             .res  2 ; general destination pointer, also zx02 source
zx0_src = buf_ptr
str_ptr:             .res  2 ; source string pointer
io_len = str_ptr        ; I/O length; str_ptr is dead across all reads
pntr = str_ptr          ; zx02 match pointer; dead outside the decoder
row_ptr:             .res  2 ; screen row pointer
tmp_ptr:             .res  2 ; temp pointer
zx0_dst = tmp_ptr         ; record pointer is dead before either decode entry

; Hot scratch/state variables.
cache_line_count:    .res  1
link_count:          .res  1
page_stack_n:        .res  1 ; 256-entry circular history index
page_scroll:         .res  1
link_sel:            .res  1
search_sel:          .res  1
search_result_count: .res  1
page_id:             .res  1
search_top:          .res  1
query_len:           .res  1
tmp_hi:              .res  1 ; scratch
cur_link_occ:        .res  1
page_max:            .res  1
chunk_table_base:    .res  2
page_table_base:     .res  2
; Indexed table-base chain writes/reads this slot as chunk_table_base+4.
alias_table_base:    .res  2
string_base:         .res  2
fmt_num1:            .res  1
fmt_num2:            .res  1
; Chunk byte followed by contiguous page fields.
chunk_idx:           .res  1
page_offset:         .res  2
buf_col:             .res  1
draw_row_i:          .res  1
draw_line_idx:       .res  1
query_buf:           .res  17 ; chars + NUL (QUERY_MAX + 1)

; FBH3 header read directly over these variables.  Scratch bytes receive
; magic/flags and the temporary index_size before they are written for
; their normal roles; tmp_inv/tmp_max are both set before first use.
hdr_buf:
tmp_sel:             .res  1 ; +0 magic (ignored)
tmp_top:             .res  1 ; +1
tmp_item:            .res  1 ; +2
tmp_a:               .res  1 ; +3
tmp_b:               .res  1 ; +4 flags (ignored)
page_count:          .res  1 ; +5
alias_count:         .res  1 ; +6
chunk_count:         .res  1 ; +7
tmp_inv:             .res  1 ; +8 index_size low
tmp_max:             .res  1 ; +9 index_size high
data_off:            .res  2 ; +10 data_offset
        .assert (page_count - hdr_buf = FBH_OFF_PAGE_COUNT), error, "page_count header offset"
        .assert (alias_count - hdr_buf = FBH_OFF_ALIAS_COUNT), error, "alias_count header offset"
        .assert (chunk_count - hdr_buf = FBH_OFF_CHUNK_COUNT), error, "chunk_count header offset"
        .assert (data_off - hdr_buf = FBH_OFF_DATA_OFFSET), error, "data_off header offset"

front_color:         .res  23
back_color:          .res  23
; Keep these last: startup clears everything before them and sets them to $FF.
cached_chunk:        .res  1
cache_page_id:       .res  1

ZP_VARS = buf_ptr
ZP_VARS_SIZE = * - ZP_VARS
; Startup also clears (ZP_VARS_SIZE - 2) bytes past top_end for the title row.
.assert (ZP_VARS_SIZE - 2) >= 17, error, "zero-page clear too small for title padding"
; ----------------------------------------------------------------------
; CODE
; ----------------------------------------------------------------------

        .code

; ----------------------------------------------------------------------
; Startup, DLI, colors and E: reset helpers
; ----------------------------------------------------------------------

        .export start
start:
        lda     #0
        ldx     #(ZP_VARS_SIZE - 3)
:       sta     ZP_VARS,x
        sta     top_end,x
        dex
        bpl     :-
        stx     cached_chunk
        stx     cache_page_id

        jsr     load_fbh
        ; ZX02 exit leaves A=X=0 with Z=1; clear the 256-byte circular history.
:       sta     page_stack,x
        inx
        bne     :-

        ; Initialize line colors
        jsr     fill_all_normal

        ; Disable interrupts to prevent glitches in the display list
        ; (The OS does not read SDLSTL/H if interrupts are disabled)
        sei

        ; Install our own display list and DLI handler
        lda     #<help_dl
        ldx     #>help_dl
        sta     SDLSTL
        stx     SDLSTH
        lda     #<dli_handler
        ldx     #>dli_handler
        sta     VDSLST
        stx     VDSLST+1

        ; Enable interrupts and DLI
        cli
        lda     #$C0
        sta     NMIEN

ui_loop:
        jsr     draw_current_view
        jsr     get_raw_key
        cmp     #'a'
        bcc     :+
        cmp     #'z'+1
        bcs     :+
        and     #$DF    ; Convert to uppercase
:       jsr     handle_key
        jmp     ui_loop

; Per-row color DLI: COLRSH is cleared by the OS VBI each frame.
dli_handler:
        pha
        txa
        pha
        ldx     COLRSH
        lda     back_color,x
        sta     WSYNC
        sta     $D018
        lda     front_color,x
        sta     $D017
        inc     COLRSH
        pla
        tax
        pla
        rti

; Fill the DLI color tables for screen rows 1..23 (index = row-1):
; index 0 is the header, indices 1..21 normal, and index 22 is the footer.
; Store the colored footer first; lpc_sto then reloads
; the normal fg/bg before DEY, whose Z flag drives the BNE loop across RTS.
; When Y reaches
; zero, TYA sets A=STYLE_BG_HEADER and falls into lpc_sto to store the
; header entry (X still holds STYLE_FG_NORMAL).  lpc_ret is also the shared
; return RTS for load_page_chunk's cached/no-chunk exits.
fill_all_normal:
        ldy     #BODY_ROWS+BODY_TOP
        lda     #STYLE_BG_FOOTER
        ldx     #STYLE_FG_FOOTER
:       jsr     lpc_sto
        bne     :-
        tya                     ; Y=0 -> A=STYLE_BG_HEADER
lpc_sto:
        stx     front_color,y
        sta     back_color,y
        ldx     #STYLE_FG_NORMAL
        lda     #STYLE_BG_NORMAL
        dey
lpc_ret:
        rts


; Reset E: (mode 12) to remove the DLI, restore colors and clear screen.
; Channel 0 must be closed before reopening E:, otherwise OPEN reports busy.
reset_screen:
        ldx     #0      ; IOCB#0
        lda     #12     ; mode = R/W
        ldy     #<str_e ; "E:"

; Open channel X with mode A, device/filename low byte Y, and high byte
; >filename.  The channel is closed first, so OPEN does not report busy.
cio_open:
        pha
        tya
        sta     ICBAL,x
        jsr     close_iocb
        pla
        sta     ICAX1,x
        lda     #>filename
        sta     ICBAH,x
        lda     #OPEN           ; Any nonzero length high byte suffices
        sta     ICBLH,x
; Issue command A on channel X and tail-call CIOV.
cio_com:
        sta     ICCOM,x
        jmp     CIOV

; Close IOCB 1 (the help file), or the channel in X via close_iocb.
close_file:
        ldx     #$10
close_iocb:
        lda     #CLOSE
        bne     cio_com         ; CLOSE is nonzero, so Z=0

; ----------------------------------------------------------------------
; Page chunk loading
; ----------------------------------------------------------------------

; Load the chunk containing page index A into chunk_buf and set
; chunk_idx/page_offset from the page record.  Copying the reserved
; zero byte over buf_col also clears buf_col before scanning.
; No-chunk and cached returns use fill_all_normal's shared RTS.
load_page_chunk:
        jsr     page_record_ptr
        ldy     #FBH_PAGE_RESERVED
        ldx     #4
:       lda     (tmp_ptr),y
        sta     chunk_idx-1,x
        dey
        dex
        bne     :-
        cmp     #FBH_PAGE_NO_CHUNK
        beq     lpc_ret
        cmp     cached_chunk
        beq     lpc_ret
        sta     cached_chunk
        ; X=0: chunk record pointer = chunk_table_base + chunk_idx * 4.
        jsr     mul4_record
        stx     ICAX5+$10
        ldx     #$10
        lda     data_off
        adc     (tmp_ptr),y      ; mul4_record high sum didn't carry
        sta     ICAX3,x
        iny
        lda     data_off+1
        adc     (tmp_ptr),y
        sta     ICAX4,x
        iny
        lda     (tmp_ptr),y
        sta     io_len
        iny
        lda     (tmp_ptr),y
        sta     io_len+1
        lda     #37             ; POINT / SEEK command
        jsr     cio_com
        bmi     fail_read
        ; Read compressed data into the line cache (rebuilt after this load)
        ; and decompress to chunk_buf.  Seek success left Y=1 and
        ; chunk_src_buf low byte is 1.  read_bytes returns N=0 on success,
        ; so BPL reaches the decoder and errors fall through to fail_read.
        lda     #>chunk_src_buf
        jsr     read_bytes_ay
        bpl     zx02_decompress
        ; Fall through

; ----------------------------------------------------------------------
; Error helpers
; ----------------------------------------------------------------------

; Patch the shared error message from "load" to "read", then print it.
fail_read:
        lda     #'r'
        sta     msg_err_load+7
        lda     #'e'
        sta     msg_err_load+8

; Print the shared error message (open failures keep "load"); reset_screen
; leaves ICBAL/ICBAH = error message/page and ICBLH > 0.
fail_open:
        jsr     reset_screen
        lda     #PUTREC
        jsr     cio_com

        jsr     get_raw_key

exit_to_dos:
        jsr     close_file
        jsr     reset_screen
        lda     #$40
        sta     NMIEN
        jmp     (DOSVEC)

; ----------------------------------------------------------------------
; FBH loader
; ----------------------------------------------------------------------

load_fbh:
        lda     #4              ; read mode
        ldy     #<filename
        ldx     #$10            ; IOCB #1
        jsr     cio_open
        bmi     fail_open

        lda     #FBH_HEADER_SIZE
        sta     io_len
        lda     #>hdr_buf
        ldy     #<hdr_buf
        jsr     read_bytes_ay
        bmi     fail_read

        ; Header fields were read directly into page/alias/chunk counts, the
        ; index_size bytes, and data_off.
        ; Tail base = chunk_buf - index_size.
        lda     #<chunk_buf
        sec
        sbc     hdr_buf+FBH_OFF_INDEX_SIZE
        sta     chunk_table_base
        lda     #>chunk_buf
        sbc     hdr_buf+FBH_OFF_INDEX_SIZE+1
        sta     chunk_table_base+1
        lda     chunk_count
        ldx     #0              ; preceding base = chunk table
        jsr     add_scaled4
        lda     page_count
        jsr     page_record_ptr ; page_table_base + page_count * 8
        jsr     store_scaled    ; X=2 targets alias table
        lda     alias_count
        ldx     #4              ; preceding base = alias table
        jsr     add_scaled4
        ; Stored index length = data_off - header size.
        lda     data_off
        sec
        sbc     #FBH_HEADER_SIZE
        sta     io_len
        lda     data_off+1
        sbc     #0
        sta     io_len+1

        ; Read stored index tail into the unused line cache.
        ; Y is 0 and index_load_buf is page-aligned (low byte 0).
        lda     #>index_load_buf
        jsr     read_bytes_ay
        bmi     fail_read

        ; Decompress the index tail directly before chunk_buf.  zx0_src
        ; still holds the index read pointer in buf_ptr.
        lda     chunk_table_base
        sta     zx0_dst
        lda     chunk_table_base+1
        sta     zx0_dst+1
; Tail-call decoder: its RTS returns to load_fbh's caller.
        .include "zx02_dec.asm"

; Set buf_ptr from high byte A and low byte Y before reading.
read_bytes_ay:
        sta     buf_ptr+1
        sty     buf_ptr
; Read io_len bytes into buf_ptr using GETCHR.  On success returns N=0 and Y=0
; (including status 3 at EOF); errors return N=1.
read_bytes:
        ldx     #$1
rb_cpy:
        lda     buf_ptr,x
        sta     ICBAL+$10,x
        lda     io_len,x
        sta     ICBLL+$10,x
        dex
        bpl     rb_cpy
        ldx     #$10
        lda     #GETCHR
        jsr     cio_com
        bmi     ch_rts         ; non-error (including status 3 at EOF)
        ldy     #0
ch_rts:
        rts

; ----------------------------------------------------------------------
; Page table helpers
; ----------------------------------------------------------------------

; Input A=count, X=preceding table-base offset (0,2,4 from
; chunk_table_base).  Multiply via mul4_record and store the next base at
; chunk_table_base+2,x.
add_scaled4:
        jsr     mul4_record
store_scaled:
        lda     tmp_ptr
        sta     chunk_table_base+2,x
        lda     tmp_ptr+1
        sta     chunk_table_base+3,x
        rts

; Input A = alias index. Returns key string pointer in AX, stores it in
; str_ptr, and leaves the alias record pointer in tmp_ptr with Y=1.
alias_key_ptr:
        ldx     #4
        jsr     mul4_record
        jsr     record_string_ptr
        sta     str_ptr
        stx     str_ptr+1
        rts

; Input A = page index.  Returns title string pointer in AX.
page_title_ptr:
        jsr     page_record_ptr  ; tmp_ptr = record

; Input tmp_ptr = record, Y = 0.  Returns its string pointer (bytes 0/1).
record_string_ptr:
        lda     (tmp_ptr),y
        adc     string_base      ; caller leaves C=0
        pha
        iny
        lda     (tmp_ptr),y
        adc     string_base+1
        tax
        pla
        rts

; Input A = index.  Returns base + index*8 in tmp_ptr (X=2, Y=0).
page_record_ptr:
        ldy     #0
        sty     tmp_ptr+1
        asl
        rol     tmp_ptr+1
        ldx     #2              ; page_table_base = chunk_table_base + 2
        bne     mul4_shift      ; Z=0 from ldx #2

; Input A = index, X = base offset (0=chunk, 2=page, 4=alias).
; Returns base + index*4 in tmp_ptr.
mul4_record:
        ldy     #0
        sty     tmp_ptr+1
mul4_shift:
        asl
        rol     tmp_ptr+1
        asl
        rol     tmp_ptr+1
        adc     chunk_table_base,x
        sta     tmp_ptr
        lda     tmp_ptr+1
        adc     chunk_table_base+1,x
        sta     tmp_ptr+1
        rts

; ----------------------------------------------------------------------
; Screen drawing helpers
; ----------------------------------------------------------------------

; Convert printable ASCII display char in A ($20..$7E) to screen code,
; store it at row_ptr + buf_col, and advance buf_col; returns Y = old col.
; subtract 32 below $60, else the value is already the screen code.
store_convert_char:
        cmp     #96
        bcs     :+
        sbc     #31             ; C=0 from CMP -> subtract 32
:       ora     tmp_inv
        ldy     buf_col
        inc     buf_col
        sta     (row_ptr),y
        rts

; Add 40*Y to 16-bit AX (A low, X high); returns Y=0.
mul40_add:
        cpy     #0
        beq     m40_done
m40_loop:
        clc
        adc     #40
        bcc     :+
        inx
:       dey
        bne     m40_loop
m40_done:
        rts

; Input A=row (0..23), sets row_ptr to screen row address; clobbers X.
screen_row_ptr:
        tay
        ldx     #>scr_buffer
        lda     #<scr_buffer
        jsr     mul40_add
        stx     row_ptr+1
        sta     row_ptr
        rts

; ----------------------------------------------------------------------
; Additional UI helpers
; ----------------------------------------------------------------------

; Input A=row, X=fill screen code; fills the row and resets buf_col.
screen_row_fill:
        stx     tmp_inv         ; save fill code (screen_row_ptr clobbers X)
        jsr     screen_row_ptr
        lda     tmp_inv
        ldy     #40
:       dey
        sta     (row_ptr),y
        bne     :-
        sty     buf_col
        rts

; Draw the title/position header row from title pointer AX and fmt_num1/2,
; the static row-0 title bar, then fall into screen_row_fill for the row-2
; graphics-rule separator.
draw_header:
        pha
        txa
        pha
        lda     #0
        ldx     #$80
        jsr     screen_row_fill

        ; " HELP: " from col 0 (row fill already has inverse blanks)
        ldy     #7
        lda     #<str_help
        ldx     #>str_help
        jsr     buf_append_axy

        ; Draw "num1/num2" right-to-left ending at column 38.  draw_u8
        ; returns with Y just before the leftmost digit and C=0.
        ldy     #38
        lda     fmt_num2
        jsr     draw_u8
        lda     #$8F            ; inverse screen code for '/'
        sta     (row_ptr),y
        dey
        lda     fmt_num1
        jsr     draw_u8
        tya
        sbc     #6              ; title limit = start-8 (C=0)
        tay
        pla
        tax
        pla

; Append helpers: max length in Y (buf_append_axy), high pointer byte in X
; (buf_append_ax), or low pointer byte in A (buf_append_a).  They fall
; through into buf_append_str.
buf_append_axy:
        sty     tmp_max
buf_append_ax:
        stx     str_ptr+1
buf_append_a:
        sta     str_ptr

; Append up to tmp_max chars from NUL-terminated string at str_ptr.
; Preserves X; dsv_diff relies on that to keep the title high byte.
buf_append_str:
        ldy     #0
bas_loop:
        cpy     tmp_max
        bcs     buf_rts
        lda     (str_ptr),y
        beq     buf_rts
        iny
        sty     tmp_a
        jsr     store_convert_char
        ldy     tmp_a
        bne     bas_loop

; Shared return for buf_append_str (tmp_max <= 40, so INY cannot wrap).
buf_rts:
        rts

; Draw decimal value A (0..255) right-to-left at columns Y downward on the
; current inverse header row.  Returns Y before the first digit, A=X=0, C=0.
draw_u8:
        ldx     #0              ; quotient
du8_sub:
        cmp     #10
        bcc     du8_digit
        sbc     #10             ; C remains 1 while >= 10
        inx
        bcs     du8_sub
du8_digit:
        ora     #$90            ; inverse screen code for digit
        sta     (row_ptr),y
        dey
        txa
        bne     draw_u8
        rts

; ----------------------------------------------------------------------
; UI views
; ----------------------------------------------------------------------

draw_current_view:
        ldx     page_id
        inx
        beq     draw_search_view
        jmp     draw_page_view

draw_search_view:
        jsr     fill_all_normal
        ldx     search_result_count
        stx     fmt_num2
        beq     :+
        ldx     search_sel
        inx
:       stx     fmt_num1
        lda     #<lbl_search
        ldx     #>lbl_search
        jsr     draw_header

        ; Find input row
        lda     #BODY_TOP
        ldx     #0
        jsr     screen_row_fill
        lda     #<str_find
        ldx     #>str_find
        jsr     buf_append_ax
        lda     #<query_buf
        ldx     #0
        jsr     buf_append_ax
        ldy     buf_col
        lda     #$3F            ; '_' screen code (tmp_inv = 0)
        sta     (row_ptr),y

        lda     search_sel
        cmp     search_top
        bcs     dsv_adj_bottom
        sta     search_top
        bcc     dsv_adj_clamp
dsv_adj_bottom:
        sbc     search_top
        cmp     #(BODY_ROWS - 1)
        bcc     dsv_adj_clamp
        lda     search_sel
        sbc     #(BODY_ROWS - 2)
        sta     search_top
dsv_adj_clamp:
        lda     search_result_count
        sec
        sbc     #(BODY_ROWS - 1)
        bcs     :+
        txa                     ; X is still 0 from the input row
:       cmp     search_top
        bcs     dsv_adj_ready
        sta     search_top
dsv_adj_ready:
        lda     #(BODY_TOP + 1)
        sta     draw_row_i
        lda     search_top
        sta     tmp_item
dsv_loop:
        lda     tmp_item
        cmp     search_result_count
        bcc     dsv_item
        lda     draw_row_i
        jsr     screen_row_fill ; X=0 from dsv_copy/invariant
        beq     dsv_copy        ; Always taken
dsv_item:
        ; X is 0 on entry; fill the row before fetching record pointers.
        lda     tmp_item
        cmp     search_sel
        bne     :+
        ldx     #$80
:       lda     draw_row_i
        jsr     screen_row_fill
        ldy     tmp_item
        lda     search_results,y
        jsr     alias_key_ptr
        iny
        lda     (tmp_ptr),y
        jsr     page_title_ptr
        ; Canonical string pool: equal key/title text shares a start pointer.
        ; AX still holds the title pointer here.
        cmp     str_ptr
        bne     dsv_diff
        cpx     str_ptr+1
        beq     dsv_same
dsv_diff:
        pha                     ; save title low; buf_append_str keeps X
        lda     #10
        sta     tmp_max
        jsr     buf_append_str
        lda     #11
        sta     buf_col
        pla                     ; restore title low (X = title high)
        ldy     #29
        bne     dsv_app
dsv_same:
        ldy     #40
dsv_app:
        jsr     buf_append_axy
dsv_copy:
        ldx     #0              ; restore empty-row fill code
        inc     draw_row_i
        inc     tmp_item
        lda     draw_row_i
        cmp     #(BODY_TOP + BODY_ROWS)
        bcc     dsv_loop
dsv_done:
        lda     #<str_footer_search
        sta     footer_dl_low
        rts

; ----------------------------------------------------------------------
; Cached page renderer
;
; The page display stream is parsed once per opened page into a cache of
; pre-wrapped 40-column screen-code lines, link targets and link ranges.
; Redraws (scrolling, link selection) then only copy cached lines to the
; screen.  X is the stream offset inside the self-modifying absolute,X
; loads, Y is the cache row/word column, and buf_ptr points to the current
; cache row.
; ----------------------------------------------------------------------

; Build the line/link cache for page_id.
build_page_cache:
        lda     #0
        sta     cache_line_count
        sta     link_count
        sta     tmp_inv
        sta     row_ptr          ; line_cache is page-aligned (low byte 0)
        lda     #>line_cache
        sta     row_ptr+1
        lda     page_id
        sta     cache_page_id
        jsr     render_page
        lda     cache_line_count
        sec
        sbc     #(BODY_ROWS - 1)
        bcc     bc_one
        bne     bc_store
bc_one:
        lda     #1
bc_store:
        sta     page_max
        rts

; Scan the pre-wrapped display stream for page_id into the cache.
render_page:
        jsr     load_page_chunk
        ; Stream base = chunk_buf (page-aligned) + page_offset.  The operand
        ; low byte stays zero and X supplies page_offset low.
        lda     page_offset+1
        clc
        adc     #>chunk_buf
        sta     ld_stream+2
        ldx     page_offset
; Process pre-wrapped display lines into the cache.
scan_loop:
        jsr     next_byte
        tay
        beq     render_eof
        bmi     scan_token
scan_char:
        jsr     store_convert_char
        bne     scan_loop
scan_token:
        sec
        sbc     #FBH_EOL
        bcc     scan_link_token
scan_eol:
        ; Flush the completed cache row (the only caller of this code).
        ldy     cache_line_count
        sta     line_style_cache,y
        jsr     close_link
        inc     cache_line_count
        ldy     buf_col
        lda     #0
cfr_pad_loop:                   ; This loop overwrites up to 1 character on long lines
        sta     (row_ptr),y
        iny
        cpy     #40
        bcc     cfr_pad_loop
cfr_next:
        sta     buf_col
        lda     row_ptr
        clc
        adc     #40
        sta     row_ptr
        bcc     scan_loop
        inc     row_ptr+1
        bne     scan_loop
scan_link_token:
        ; Only LINK_START/$80 and LINK_END/$81 remain below FBH_EOL.
        lsr     a               ; bit 0 selects start (0) or end (1)
        jsr     close_link
        bcc     scan_loop
        ; Link start
        jsr     next_byte
        sta     link_target,y
        lda     cache_line_count
        sta     link_line_lo,y
        lda     buf_col
        sta     link_col_lo,y
        inc     link_count
        inc     cur_link_occ
        bne     scan_loop

; If a link is open, store its ending column; links close at every EOL.
close_link:
        ldy     link_count
        lda     cur_link_occ
        beq     cl_ret
        lda     #0
        sta     cur_link_occ
        lda     buf_col
        sta     link_end_lo-1,y
cl_ret:
render_eof:
        rts                     ; shared clean-exit / NUL-terminator return

; Read the next display-stream byte into A.  INX normally changes flags, so
; scan_loop's TAY tests the returned NUL terminator byte.
next_byte:
ld_stream:
        lda     $2000,x
        inx
        bne     :+
        inc     ld_stream+2
:       rts


; ----------------------------------------------------------------------
; Cached page body and selected link highlight
; ----------------------------------------------------------------------

; Refresh page chrome and cached body, rebuilding the cache if needed.
draw_page_view:
        lda     cache_page_id
        cmp     page_id
        beq     dpv_cached
        jsr     build_page_cache
dpv_cached:
        ldx     page_scroll
        inx
        stx     fmt_num1
        ldx     page_max
        stx     fmt_num2
        lda     page_id
        jsr     page_title_ptr
        jsr     draw_header
        lda     #<str_footer_links
        sta     footer_dl_low

draw_cached_body:
        ; buf_ptr = line_cache + page_scroll * 40
        ldx     #>line_cache
        lda     #<line_cache
        ldy     page_scroll
        sty     draw_line_idx
        jsr     mul40_add
        stx     buf_ptr+1
        sta     buf_ptr
        sty     draw_row_i      ; pointer loop leaves Y=0
        clc                     ; C=0 for first row's BODY_TOP add
dcb_row_loop:
        lda     draw_row_i
        adc     #BODY_TOP       ; C=0 from line_cache add or row CMP
        jsr     screen_row_ptr
        ldy     draw_line_idx
        lda     #0
        cpy     cache_line_count
        bcs     dcb_set_colors
        lda     line_style_cache,y
dcb_set_colors:
        ldx     draw_row_i
        tay
        lda     style_fg,y
        sta     front_color+BODY_TOP,x
        lda     style_bg,y
        sta     back_color+BODY_TOP,x
        bcs     dcb_blank_row
        ldy     #39
dcb_copy_loop:
        lda     (buf_ptr),y
        sta     (row_ptr),y
        dey
        bpl     dcb_copy_loop
        lda     buf_ptr
        adc     #40             ; C=0 from row-exists CPY onwards
        sta     buf_ptr
        bcc     dcb_next_row
        inc     buf_ptr+1
dcb_next_row:
        ldx     link_sel
        beq     dcb_no_link
        lda     link_line_lo-1,x
        cmp     draw_line_idx
        bne     dcb_no_link
        ldy     link_col_lo-1,x
        lda     link_end_lo-1,x
        sta     tmp_b
        ; Generated links always span a nonempty range (link_col < link_end).
dch_col_loop:
        lda     (row_ptr),y
        eor     #$80
        sta     (row_ptr),y
        iny
        cpy     tmp_b
        bcc     dch_col_loop
dcb_no_link:
        inc     draw_line_idx
        inc     draw_row_i
        lda     draw_row_i
        cmp     #BODY_ROWS
        bcc     dcb_row_loop
        rts

; This block sits after the body loop to keep its branch short.
dcb_blank_row:
        tya                     ; blank path has Y=0 style index
        ldy     #40
dcb_blank_loop:
        dey
        sta     (row_ptr),y
        bne     dcb_blank_loop
        beq     dcb_next_row

; ----------------------------------------------------------------------
; Keyboard handling and page/link navigation
; ----------------------------------------------------------------------

; Wait for one raw key via the OS keyboard GET-BYTE handler.  The vector
; points one byte before the handler, so push it high/low for the RTS jump.
get_raw_key:
        lda     KEYBDV+5
        pha
        lda     KEYBDV+4
        pha
        lda     #12
        sta     ICAX1Z
        rts

handle_key:
        ; Search text entry owns all keys while active; A holds the key.
        ldy     #(HK_KEY_COUNT - 1)
        ldx     page_id
        inx
        bne     hk_lookup
        ldy     #(HK_SEARCH_KEY_COUNT - 1)
        cmp     #33
        bcc     hk_lookup
        cmp     #96
        bcc     hsk_add
hk_lookup:
        cmp     hk_key_table,y
        beq     hk_found
        dey
        bpl     hk_lookup
        rts
hk_found:
        ; Entries 0..4 hold a page index in X for hpk_goto_page; entries
        ; 5+ hold the handler hi byte, pushed for the RTS dispatch.
        ldx     hk_target_hi,y
        cpy     #HK_KEY_DIRECT
        bcc     hpk_goto_page
        txa
        pha
        lda     hk_target_lo-HK_KEY_DIRECT,y
        pha
        rts

hsk_up:
        lda     search_sel
        beq     hsk_ret
        dec     search_sel
        rts
hsk_down:
        ldx     search_sel
        inx
        cpx     search_result_count
        bcs     hsk_ret
        stx     search_sel
hsk_ret:
        rts

hsk_bs:
        ldx     query_len
        beq     hsk_ret
        dex
        stx     query_len
        bpl     hsk_clear        ; new length 0..15 is non-negative

; Back through circular view history; pre-zeroed entries return to page 0.
page_back:
        dec     page_stack_n
        ldy     page_stack_n
        ldx     page_stack,y
        bcs     goto_no_history  ; C=1 on both entries, preserved by dec/ldy/ldx

rs_clear_sel:
        stx     search_sel
        stx     search_top
        rts

hpk_next_page:
        ldx     page_id
        inx
        cpx     page_count
        bcc     hpk_goto_page
        rts
hpk_prev_page:
        ldx     page_id
        beq     hpk_pg_ret
        dex
; Input X = target page index.  Push current page if different, then open it.
hpk_goto_page:
        cpx     page_id
        beq     goto_no_history
; Different page (list/search or navigation): push current view unconditionally.
goto_with_history:
; Push current page_id onto circular history.
        ldy     page_stack_n
        lda     page_id
        sta     page_stack,y
        inc     page_stack_n

; Open target page index in X and reset paging/selection.
goto_no_history:
        stx     page_id
        lda     #0
        sta     page_scroll
        sta     link_sel
hpk_pg_ret:
        rts

hsk_add:
        ldx     query_len
        cpx     #QUERY_MAX
        bcs     hsk_ret
        sta     query_buf,x
        inc     query_len
        inx                      ; new length
hsk_clear:
        lda     #0
        sta     query_buf,x
rebuild_search:
        ldx     #0
        stx     search_result_count
        lda     query_len
        beq     rs_clear_sel
rs_loop:
        txa
        pha
        jsr     alias_key_ptr
        pla
        tax
        dey                      ; alias_key_ptr leaves Y=1
rs_cmp:
        lda     query_buf,y
        beq     rs_match
        cmp     (str_ptr),y
        bne     rs_next
        iny
        bne     rs_cmp
rs_match:
        ldy     search_result_count
        txa
        sta     search_results,y
        inc     search_result_count
rs_next:
        inx
        cpx     alias_count
        bcc     rs_loop
rs_done:
        ldx     search_result_count
        beq     rs_clear_sel
        dex
        cpx     search_sel
        bcs     rs_ret
        stx     search_sel
rs_ret:
        rts

hpk_enter:
        ; link_sel is either 0 or a valid 1-based link index.
        ldy     link_sel
        beq     hpk_pg_ret
        ldx     link_target-1,y
        bcs     hpk_goto_page   ; C=1 from RTS key dispatch

hsk_enter:
        lda     search_result_count
        beq     hpk_pg_ret    ; shared plain RTS within branch range
        ldy     search_sel
        lda     search_results,y
        jsr     alias_key_ptr
        iny
        lda     (tmp_ptr),y
        tax
        jmp     goto_with_history

; Select the closest visible link on the next/previous line; otherwise scroll.
hpk_link_down:
        ldy     #0
        tya
        beq     link_move
hpk_link_up:
        ldy     #$7F
        lda     #39
link_move:
        sty     tmp_inv
        sty     tmp_top
        sta     tmp_sel
        lda     link_count
        beq     link_move_none
        ldy     link_sel
        beq     link_move_edge
        jsr     link_visible     ; selection is always in viewport
        eor     tmp_inv
        adc     #1              ; C=0, A=line: next transformed line
        sta     tmp_top
        lda     link_col_lo-1,y
        sta     tmp_sel
link_move_have:
        jsr     find_vertical_link
        beq     link_move_none
link_move_store:
        sta     link_sel
        rts
link_move_edge:
        lda     tmp_inv         ; select_edge_link takes the direction mask
        jsr     select_edge_link
        bne     link_move_rts
link_move_none:
        lda     tmp_inv
        bne     hpk_up
hpk_down:
        ldx     page_scroll
        inx
        cpx     page_max
        bcs     link_move_rts
        stx     page_scroll
        jsr     select_bottom_link
        beq     clamp_link_sel
link_move_rts:
        rts

; Navigate to the next visible link; otherwise scroll down one line.
hpk_nav_down:
        lda     #0
        sta     tmp_sel
        ldy     link_sel
        beq     hpk_nd_nosel
        cpy     link_count
        bcs     hpk_down
        iny
        jsr     link_visible
        bcs     hpk_down
        sty     link_sel
        rts
hpk_nd_nosel:
        jsr     select_top_link
        beq     hpk_down
        rts

; Backspace (ATASCII 126): scroll up one full screen page.
hpk_pageup:
        lda     page_scroll
        sbc     #BODY_ROWS      ; C=1 from RTS key dispatch
        bcs     hpk_pu_set
        lda     #0
        beq     hpk_pu_set

; Space: scroll down one full screen page (clamped to the last top row).
hpk_pagedown:
        lda     page_scroll
        adc     #(BODY_ROWS - 1) ; C=1 from dispatch adds BODY_ROWS
        cmp     page_max
        bcc     :+
        lda     page_max
        sbc     #1              ; C=1 from valid CMP
:       ; fall through to the shared scroll store
hpk_pu_set:
        sta     page_scroll
; Drop the selected link when scrolling leaves it outside the viewport.
clamp_link_sel:
        ldy     link_sel
        beq     cls_done
        jsr     link_visible
        bcc     cls_done
        lda     #0
        sta     link_sel
cls_done:
        rts

; Navigate to the previous visible link; otherwise scroll up one line.
hpk_nav_up:
        lda     #39
        sta     tmp_sel
        ldy     link_sel
        beq     hpk_nu_nosel
        dey
        beq     hpk_up  ; First link already selected, go up one line
        jsr     link_visible
        bcs     hpk_up
        sty     link_sel
hpk_rts:
        rts

; Navigate previous link when no link is selected.
hpk_nu_nosel:
        jsr     select_bottom_link
        bne     hpk_rts

hpk_up:
        lda     page_scroll
        beq     cls_done
        dec     page_scroll
        jsr     select_top_link
        beq     clamp_link_sel
        rts

; Select the topmost/bottommost visible link, using tmp_sel as the preferred
; column.  When a link is already selected, only accept a link on the newly
; revealed top/bottom row so a one-line scroll can select it immediately.
select_top_link:
        lda     #0
        beq     select_edge_link
select_bottom_link:
        lda     #$7F
select_edge_link:
        sta     tmp_inv
        and     #(BODY_ROWS - 1)
        sta     draw_row_i      ; Reuse draw_row_i for the last screen row

        lda     #0
        sta     tmp_top

        jsr     find_vertical_link ; candidate index already in A and X
        beq     sed_ret
        ldy     link_sel
        beq     sed_accept
        lda     link_line_lo-1,x
        sec
        sbc     page_scroll
        cmp     draw_row_i
        beq     sed_accept
        ldx     #0
sed_ret:
        rts
sed_accept:
        txa
        stx     link_sel
        rts

; Find the closest visible link on/after min line (down) or on/before max
; line (up), preferring nearest column to tmp_sel.  tmp_inv is the direction
; mask (0=down, $7F=up): transforming viewport-relative line 0..19 to
; 0..19 or 127..108 turns both directions into finding the smallest
; transformed line >= transformed bound in tmp_top.  Both ranges stay below
; the initial $FF tmp_hi sentinel, so the first candidate always initializes
; tmp_b.  tmp_top is already transformed by the caller.
; Returns 1-based link index in A and X (0 if none).
find_vertical_link:
        ldy     #$FF
        sty     tmp_hi
        iny                     ; Y=0 first candidate offset
        ldx     #0              ; best link index
fv_loop:
        cpy     link_count
        bcs     fv_done
        iny
        jsr     link_visible
        bcs     fv_loop
        eor     tmp_inv
        cmp     tmp_top
        bcc     fv_loop
        cmp     tmp_hi
        beq     fv_cont
        bcs     fv_loop

fv_new_line:
        sta     tmp_hi
        lda     #$FF
        sta     tmp_b
fv_cont:
; Compute the absolute column distance between candidate link Y and
; tmp_sel, then compare it with tmp_b: on a closer candidate save tmp_b and
; the candidate index (Y) in X, and resume scanning.
link_col_diff:
        lda     link_col_lo-1,y
        sec
        sbc     tmp_sel
        bcs     lcd_ret
        eor     #$FF
        adc     #1
lcd_ret:
        cmp     tmp_b
        bcs     fv_loop
        sta     tmp_b
        tya
        tax                     ; C=0 from CMP, TYA/TAX preserve carry
        bcc     fv_loop
fv_done:
        txa
        rts


; Test whether link index Y (1-based) is in the viewport.  Returns C=0 and
; its viewport-relative line in A when visible, C=1 otherwise.  If line <
; page_scroll, page_scroll <= 235 wraps A to >= 21, so CMP already sets C=1.
link_visible:
        lda     link_line_lo-1,y
        sec
        sbc     page_scroll
        cmp     #BODY_ROWS
        rts


; ----------------------------------------------------------------------
; DATA
; ----------------------------------------------------------------------

        .segment "DATA"

; DATA is 201 bytes with no padding.  Page-relative groups stay on one
; page as CODE shrinks: error strings, then footer strings.
; str_e reuses the leading 'E' of msg_err_load: E: OPEN only needs the first
; device letter and a non-zero length.  "read"/"load" share "ad", so fail_read
; changes the first two letters to "re"; filename and $9B stay shared.  str_e
; and filename share one high address so the error printer reuses ICBAL/ICBAH
; from reset_screen.
; Key dispatch target tables in hk_key_table order: hk_target_hi entries
; 0..4 are page indices loaded into X, entries 5+ are handler hi bytes
; pushed for the RTS dispatch; hk_target_lo holds the search and normal
; action lo bytes and is indexed at Y-5.
hk_target_lo:
        .byte   <(hsk_bs-1), <(hsk_enter-1), <(hsk_down-1), <(page_back-1), <(hsk_up-1)
        .byte   <(exit_to_dos-1), <(hpk_prev_page-1), <(hpk_next_page-1)
        .byte   <(hpk_link_up-1), <(hpk_nav_up-1), <(hpk_link_down-1), <(hpk_nav_down-1)
        .byte   <(hpk_nav_down-1), <(hpk_pagedown-1), <(hpk_pageup-1), <(hpk_enter-1)
hk_target_hi:
        .byte   PAGE_CONTENTS, PAGE_KEYWORDS, PAGE_SEARCH, PAGE_SEARCH, PAGE_SEARCH
        .byte   >(hsk_bs-1), >(hsk_enter-1), >(hsk_down-1), >(page_back-1), >(hsk_up-1)
        .byte   >(exit_to_dos-1), >(hpk_prev_page-1), >(hpk_next_page-1)
        .byte   >(hpk_link_up-1), >(hpk_nav_up-1), >(hpk_link_down-1), >(hpk_nav_down-1)
        .byte   >(hpk_nav_down-1), >(hpk_pagedown-1), >(hpk_pageup-1), >(hpk_enter-1)
lbl_search:
        .byte   "Search", 0
str_find:
        .byte   "Find: ", 0
str_help:
        .byte   " HELP: "
str_e:
msg_err_load:
        .byte   "ERROR: load "
filename:
        .byte   "D:MANUAL.FBH"
filename_len = * - filename + 1
        .byte   $9B
        .assert (>str_e = >filename), error, "error strings crossed a page boundary"

; Key bindings indexed in hk_target_* order (ATASCII codes).
hk_key_table:
        .byte   'C', 'K', '/', '?', 'S'
HK_KEY_DIRECT = * - hk_key_table
; Search entries 5..9, paired with the search handlers in hk_target_*.
; Keys shared with page view are repeated below and shadow these there,
; except ESC, which shares the search entry (same handler) in both modes.
hks_keys:
        .byte   126, $9B, 29, 27, 28
HK_SEARCH_KEY_COUNT = * - hk_key_table
; Normal key bindings
        .byte   'Q', 'P', 'N'
        .byte   28, 30, 29, 31, 127, 32, 126, $9B
HK_KEY_COUNT = * - hk_key_table
; Line-style indices used to select fg/bg colors for cached rows.
style_fg:       .byte   STYLE_FG_NORMAL, STYLE_FG_HEADING, STYLE_FG_CODE
style_bg:       .byte   STYLE_BG_NORMAL, STYLE_BG_HEADING, STYLE_BG_CODE

; Our display list
help_dl:
        .byte   $70,$70,$70                             ; 24 blank lines
        .byte   $42,<top_title,>top_title,$C0           ; Our main title
        .byte   $42,<(scr_buffer),>(scr_buffer),$A0     ; Summary
        .byte   $82,$82,$82,$82,$82,$82,$82,$82,$82,$82 ; 20 Lines, with DLI
        .byte   $82,$82,$82,$82,$82,$82,$82,$82,$82,$02
footer_dl_low = * + 2
        .byte   $80,$42,<str_footer,>str_footer         ; Footer
        .byte   $41,<help_dl,>help_dl                   ; JVB

        ; Use for SCRCODE macro
        ; This is a minimal version, converts only 32-126
.macro  scrcode arg
        ; Walk over all string chars
        .repeat .strlen(arg), i
                .if .strat(arg, i) <= 95
                        .byte   .strat(arg, i) - 32
                .else
                        .byte   .strat(arg, i)
                .endif
        .endrepeat
.endmacro

; Both footer strings share this page.
str_footer:
str_footer_links:
        scrcode "Content/Keyword/Next/Prev/Spc/BS/Ret/Esc"
str_footer_search:
        scrcode "Type  Arrows  Return:Open  Esc:Cancel   "
        .assert (>str_footer_links = >str_footer_search), error, "footer strings crossed a page boundary"
top_title = * - 2       ; Reuse last two blanks of the footer!
        scrcode "FastBasic Help Viewer"
top_end = *
; ----------------------------------------------------------------------
; HEAP
; ----------------------------------------------------------------------

        .segment "HEAP"

        ; Decompressed index tail (chunk/page/alias tables + strings) ends
        ; immediately before chunk_buf; its page..string part is the chunk
        ; decompression dictionary prefix.  HEAP is 256-aligned and PREFIX_MAX
        ; is a multiple of 256, so stream addresses need no low-byte add.
        .res    PREFIX_MAX
chunk_buf:        .res CHUNK_MAX+1
        .assert (<chunk_buf = 0), error, "chunk_buf is not page-aligned"
        ; CACHE_LINES is 255, so placing the style table here makes
        ; line_cache start on a 256-byte boundary.
line_style_cache: .res CACHE_LINES
line_cache:       .res LINE_CACHE_SIZE
        .assert (<line_cache = 0), error, "line_cache is not page-aligned"
        ; Compressed chunk data reuses the line cache as scratch.  Offset +1
        ; matches the seek-success Y=1 used by load_page_chunk's STY.
chunk_src_buf = line_cache + 1
        .assert (<chunk_src_buf = 1), error, "chunk_src_buf low byte changed"
search_results:   .res 256
link_target:      .res MAX_LINKS
link_line_lo:     .res MAX_LINKS
link_col_lo:      .res MAX_LINKS
link_end_lo:      .res MAX_LINKS
page_stack:       .res HISTORY_SIZE

scr_buffer:       .res 40*21

; The stored index is also read into the line cache before the first page.
index_load_buf = line_cache
index_comp_max = LINE_CACHE_SIZE
