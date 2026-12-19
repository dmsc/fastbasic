;
; FastBasic - Fast basic interpreter for the Atari 8-bit computers
; Copyright (C) 2017-2026 Daniel Serpell
;
; This program is free software; you can redistribute it and/or modify
; it under the terms of the GNU General Public License as published by
; the Free Software Foundation, either version 2 of the License, or
; (at your option) any later version.
;
; This program is distributed in the hope that it will be useful,
; but WITHOUT ANY WARRANTY; without even the implied warranty of
; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
; GNU General Public License for more details.
;
; You should have received a copy of the GNU General Public License along
; with this program; if not, write to the Free Software Foundation, Inc.,
; 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
;

; mc-next-line.inc: source buffering for the parser
; -------------------------------------------------

        .import         mc_laddr_start, __MCSCRATCH_CP_START__
        .importzp       buf_ptr, end_ptr, laddr_buf
        .importzp       tmp1, tmp2, move_source, move_dest

; The streaming source buffer overlaps the pass-private scratch overlay.
; Filename input finishes before source reading starts, and parsing finishes
; before any pass reuses this area.  This keeps 256 bytes out of persistent BSS
; and leaves LBUFF available for runtime string formatting on error paths.
mc_buf = __MCSCRATCH_CP_START__ + $200
.assert <mc_buf = 0, lderror, "source buffer must be page aligned"
.assert mc_buf >= LBUFF + 128, lderror, "source buffer overlaps parser LBUFF"
.assert mc_buf >= $480 + 80, lderror, "source buffer overlaps runtime stack"

;----------------------------------------------------------------------
; mc_next_line: present the next source line to the parser.
;
; Returns carry clear with buf_ptr/end_ptr set to one line, or carry set
; at EOF.  The line buffer is compacted after the parser advances buf_ptr.
;----------------------------------------------------------------------
mc_next_line:
        lda     mc_have_line
        beq     mc_scan

        ; consumed = buf_ptr - mc_buf; mc_buf is page aligned.
        lda     buf_ptr
        sta     tmp1
        lda     buf_ptr+1
        sec
        sbc     #>mc_buf
        sta     tmp1+1

        ; remaining = mc_len - consumed.  Carry is set because buf_ptr is
        ; always at or above mc_buf.
        lda     mc_len
        sbc     tmp1
        sta     tmp2
        lda     mc_len+1
        sbc     tmp1+1
        sta     tmp2+1

        ; Move the unprocessed bytes to the front.  Copy forwards: the
        ; destination is below the source, so a forward copy cannot overwrite
        ; unread bytes.
        lda     tmp2+1
        sta     mc_len+1
        lda     tmp2
        sta     mc_len
        ora     tmp2+1
        beq     mc_compacted
        lda     #<mc_buf
        sta     move_dest
        clc
        adc     tmp1
        sta     move_source
        lda     #>mc_buf
        sta     move_dest+1
        adc     tmp1+1
        sta     move_source+1

        ; A normal line consumes at least one byte from the 256-byte buffer,
        ; so the non-zero remainder always fits in tmp2 alone.  Copy forwards:
        ; the destination is below the source, so copying backwards would
        ; overwrite unread bytes.
        ldy     #0
mc_copy_loop:
        lda     (move_source), y
        sta     (move_dest), y
        iny
        cpy     tmp2
        bne     mc_copy_loop
mc_compacted:
        dec     mc_have_line

; Scan the buffered bytes for an end of line.  The parser uses X as its
; quoted-string state and relies on mc_next_line returning with X = 0.
mc_scan:
        ldx     #0
        stx     tmp1
        clc
        lda     mc_len
        sta     tmp2
        lda     #>mc_buf
        sta     tmp1+1
        adc     mc_len+1
        sta     tmp2+1
        ldy     #0
mc_scan_loop:
        lda     tmp1
        cmp     tmp2
        lda     tmp1+1
        sbc     tmp2+1
        bcs     mc_no_line
        lda     (tmp1), y
        cmp     #$9B
        beq     mc_found
        inc     tmp1
        bne     mc_scan_loop
        inc     tmp1+1
        bne     mc_scan_loop

mc_found:
        lda     tmp1
        adc     #0
        sta     end_ptr
        lda     tmp1+1
        adc     #0
        sta     end_ptr+1
mc_line_ret:
        stx     buf_ptr           ; X=0 is <mc_buf
        lda     #>mc_buf
        sta     buf_ptr+1
        inc     mc_have_line
        clc
        rts

mc_no_line:
        lda     mc_eof
        bne     mc_eof_line
        lda     mc_len+1
        beq     mc_read

mc_long_line:
        ; No EOL in 256 bytes: hand the first 256 bytes to the parser, which
        ; reports the normal "line too long" error.
        .assert (>(mc_buf+256)) <> 0, lderror, "mc_buf above zero page"
        stx     end_ptr              ; X=0 is <(mc_buf+256)
        lda     #>(mc_buf+256)
        sta     end_ptr+1
        bne     mc_line_ret          ; high byte is non-zero

mc_eof_line:
        ; A full final line cannot receive an EOL inside the buffer.
        lda     mc_len+1
        bne     mc_long_line
        lda     mc_len
        bne     mc_final_line
        ; parse_eof will advance laddr_buf through the table; keep its start.
        lda     laddr_buf
        sta     mc_laddr_start
        lda     laddr_buf+1
        sta     mc_laddr_start+1
        sec
        rts

mc_final_line:
        ; Append an EOL to the final unterminated line; tmp1 already points
        ; at mc_buf + mc_len from the scan loop and Y is still 0.
        lda     #$9B
        sta     (tmp1), y
        inc     mc_len
        bne     mc_found
        inc     mc_len+1
        bne     mc_found

mc_read:
        ; CIO GETCHR on the selected input IOCB, length = 256 - mc_len.
        ; Entry has mc_buf page aligned and mc_len+1 = 0.
        ldx     #$10              ; IOCB #1
        lda     mc_len
        sta     ICBAL,x
        lda     #>mc_buf
        sta     ICBAH,x
        sec
        lda     #0
        sbc     mc_len
        sta     ICBLL,x
        lda     #1
        sbc     #0
        sta     ICBLH,x
        lda     #GETCHR
        sta     ICCOM,x
        jsr     CIOV

        ; CIOV sets N on error with Y holding the error code; Y=136 is EOF.
        ; Partial data from an EOF read is still processed.
        bpl     mc_read_status
        cpy     #136
        beq     mc_read_eof
        inc     mc_io_error
        bne     mc_read_set_eof
mc_read_eof:
        inc     mc_eof
mc_read_status:
        lda     ICBLL,x
        ora     ICBLH,x
        bne     mc_read_got
mc_read_set_eof:
        inc     mc_eof
mc_scan_jmp:
        jmp     mc_scan
mc_read_got:
        clc
        lda     mc_len
        adc     ICBLL,x
        sta     mc_len
        lda     mc_len+1
        adc     ICBLH,x
        sta     mc_len+1
        ; Preserve 256 as non-zero so it is not mistaken for an empty buffer.
        ora     mc_len
        bne     :+
        inc     mc_len+1
:       bne     mc_scan_jmp
