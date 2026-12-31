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

        .export         mc_next_line
        .import         mc_laddr_start, __MCSCRATCH_CP_START__
        .importzp       buf_ptr, laddr_buf
        .importzp       mc_w_tok

; The source reader is live only while parsing, before the walker starts.
; Share its I/O error flag with the walker token, which is overwritten before
; the first pass reads it.
mc_io_error = mc_w_tok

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
; Uses CIO GETREC on IOCB #1 with a 256-byte limit.  Returns carry clear
; with buf_ptr set to the line in mc_buf, or carry set at EOF.  The caller
; resets X after the call.  The line includes its EOL unless it filled the
; buffer (error 137), in which case the parser reports the line as too long.
; A final unterminated line returned by EOF is terminated here.
;----------------------------------------------------------------------
mc_next_line:
        ldx     #$10              ; IOCB #1
        lda     #0
        sta     ICBLL,x
        .assert (<mc_buf) = 0, lderror, "mc_buf must be page aligned"
        ;lda     #<mc_buf
        sta     ICBAL,x
        sta     buf_ptr
        lda     #>mc_buf
        sta     buf_ptr+1
        sta     ICBAH,x
        lda     #1
        sta     ICBLH,x           ; length = 256
        lda     #GETREC
        sta     ICCOM,x
        jsr     CIOV

        ; CIOV returns status in Y with N set on error.  137 means the line
        ; filled the buffer; EOF (136) may still return partial data.
        bpl     mc_line_ok
        cpy     #137
        beq     mc_line_ok
        cpy     #136
        beq     mc_line_count
        inc     mc_io_error
mc_line_count:
        lda     ICBLL,x
        ora     ICBLH,x
        beq     mc_eof_line
        lda     ICBLH,x
        bne     mc_line_ok        ; 256 bytes without EOL
        ldy     ICBLL,x
        lda     #$9B
        sta     mc_buf,y

mc_line_ok:
        clc
        rts

mc_eof_line:
        ; parse_eof will advance laddr_buf through the table; keep its start.
        lda     laddr_buf
        sta     mc_laddr_start
        lda     laddr_buf+1
        sta     mc_laddr_start+1
        sec
        rts
