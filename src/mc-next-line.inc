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

        .import         mc_laddr_start

;----------------------------------------------------------------------
; mc_next_line: present the next source line to the parser.
;
; Returns carry clear with buf_ptr/end_ptr set to one line, or carry set
; at EOF.  The line buffer is compacted after the parser advances buf_ptr.
;----------------------------------------------------------------------
mc_next_line:
        lda     mc_have_line
        beq     mc_scan

        ; consumed = buf_ptr - mc_buf
        lda     buf_ptr
        sec
        sbc     #<mc_buf
        sta     tmp1
        lda     buf_ptr+1
        sbc     #>mc_buf
        sta     tmp1+1

        ; remaining = mc_len - consumed
        lda     mc_len
        sec
        sbc     tmp1
        sta     tmp2
        lda     mc_len+1
        sbc     tmp1+1
        sta     tmp2+1

        ; Move the unprocessed bytes to the front.  Copy forwards: the
        ; destination is below the source, so a forward copy cannot overwrite
        ; unread bytes.
        lda     tmp2
        sta     mc_len
        lda     tmp2+1
        sta     mc_len+1
        lda     tmp2
        ora     tmp2+1
        beq     mc_compacted
        lda     #<mc_buf
        clc
        adc     tmp1
        sta     move_source
        lda     #>mc_buf
        adc     tmp1+1
        sta     move_source+1
        lda     #<mc_buf
        sta     move_dest
        lda     #>mc_buf
        sta     move_dest+1

        ; A normal line consumes at least one byte from the 256-byte buffer,
        ; so the non-zero remainder always fits in tmp2 alone.
        ldy     #0
mc_copy_loop:
        lda     (move_source), y
        sta     (move_dest), y
        iny
        cpy     tmp2
        bne     mc_copy_loop
mc_compacted:
        lda     #0
        sta     mc_have_line

; Scan the buffered bytes for an end of line.  The parser uses X as its
; quoted-string state and relies on mc_next_line returning with X = 0.
mc_scan:
        ldx     #0
        lda     #<mc_buf
        sta     tmp1
        lda     #>mc_buf
        sta     tmp1+1
        lda     mc_len
        sta     tmp2
        lda     mc_len+1
        sta     tmp2+1
mc_scan_loop:
        lda     tmp2
        ora     tmp2+1
        beq     mc_no_line
        ldy     #0
        lda     (tmp1), y
        cmp     #$9B
        beq     mc_found
        inc     tmp1
        bne     :+
        inc     tmp1+1
:       lda     tmp2
        bne     :+
        dec     tmp2+1
:       dec     tmp2
        jmp     mc_scan_loop

mc_found:
        lda     tmp1
        adc     #0
        sta     end_ptr
        lda     tmp1+1
        adc     #0
        sta     end_ptr+1
mc_line_ret:
        lda     #<mc_buf
        sta     buf_ptr
        lda     #>mc_buf
        sta     buf_ptr+1
        lda     #1
        sta     mc_have_line
        clc
        rts

mc_no_line:
        lda     mc_eof
        bne     mc_eof_line
        lda     mc_len+1
        bne     mc_long_line
        jmp     mc_read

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
        ; Append an EOL to the final unterminated line.
        lda     #<mc_buf
        clc
        adc     mc_len
        sta     tmp1
        lda     #>mc_buf
        adc     mc_len+1
        sta     tmp1+1
        ldy     #0
        lda     #$9B
        sta     (tmp1), y
        inc     mc_len
        bne     mc_found
        inc     mc_len+1
        jmp     mc_found

mc_long_line:
        ; No EOL in 256 bytes: hand the first 256 bytes to the parser, which
        ; reports the normal "line too long" error.
        lda     #<(mc_buf+256)
        sta     end_ptr
        lda     #>(mc_buf+256)
        sta     end_ptr+1
        jmp     mc_line_ret

mc_read:
        ; CIO GETCHR on the selected input IOCB, length = 256 - mc_len.
        ldx     mc_input_iocb
        lda     #<mc_buf
        clc
        adc     mc_len
        sta     ICBAL,x
        lda     #>mc_buf
        adc     mc_len+1
        sta     ICBAH,x
        sec
        lda     #0
        sbc     mc_len
        sta     ICBLL,x
        lda     #1
        sbc     mc_len+1
        sta     ICBLH,x
        lda     #GETCHR
        sta     ICCOM,x
        jsr     CIOV

        ; Y is the CIO status: 1 = ok, 136 = EOF.  Any other status is an
        ; I/O error; partial data from an EOF read is still processed.
        cpy     #1
        beq     mc_read_status
        cpy     #136
        beq     mc_read_eof
        lda     #1
        sta     mc_io_error
        jmp     mc_read_set_eof
mc_read_eof:
        lda     #1
        sta     mc_eof
mc_read_status:
        ldx     mc_input_iocb
        lda     ICBLL,x
        ora     ICBLH,x
        bne     mc_read_got
        lda     #1
mc_read_set_eof:
        sta     mc_eof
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
        lda     mc_len
        ora     mc_len+1
        bne     :+
        lda     #1
        sta     mc_len+1
:       jmp     mc_scan
