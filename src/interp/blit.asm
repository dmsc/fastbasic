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
; with this program; if not, see <http://www.gnu.org/licenses/>.
;
; In addition to the permissions in the GNU General Public License,
; the authors give you unlimited permission to link this file into
; combinations with other programs, and to distribute those combinations
; without restriction coming from the use of this file.

; BLIT: copy a rectangular block of bytes
; ---------------------------------------

        .import         stack_l, stack_h, next_ins_incsp_2
        .importzp       sptr, tmp1, tmp2, tmp3
        .importzp       move_source, move_dest, move_loop

        .segment        "RUNTIME"

; Arguments: src, dst, width, rows, src_pitch, dst_pitch
; The last argument is in AX, the first five are on the stack.
; Width, rows and pitches are byte-sized (0..255).  Source and destination
; rectangles must not overlap.
.proc   EXE_BLIT
        sta     tmp2            ; dst_pitch
        lda     stack_l, y      ; src_pitch
        sta     tmp1

        ; update SP now, it is faster
        iny
        iny
        iny
        sty     sptr

        ; move_loop copies Y down to 1, so point one byte before the row.
        lda     stack_h+4-3, y  ; source hi
        sta     move_source+1
        ldx     stack_l+4-3, y
        bne     :+
        dec     move_source+1
:       dex
        stx     move_source

        lda     stack_h+3-3, y  ; destination hi
        sta     move_dest+1
        ldx     stack_l+3-3, y
        bne     :+
        dec     move_dest+1
:       dex
        stx     move_dest

        lda     stack_l+2-3, y  ; width
        beq     blit_done
        sta     tmp3
        ldx     stack_l+1-3, y  ; rows
        beq     blit_done

        clc
blit_row:
        ldy     tmp3            ; move_loop preserves X (rows)
        jsr     move_loop
        dex
        beq     blit_done

        lda     move_source
        adc     tmp1
        sta     move_source
        bcc     :+
        inc     move_source+1
        clc
:       lda     move_dest
        adc     tmp2
        sta     move_dest
        bcc     blit_row
        inc     move_dest+1
        clc
        bcc     blit_row

blit_done:
        ; Remove the five stack arguments.
        jmp     next_ins_incsp_2
.endproc

        .include "deftok.inc"
        deftoken_mc "BLIT"

; vi:syntax=asm_ca65
