;
; FastBasic - Fast basic interpreter for the Atari 8-bit computers
; Copyright (C) 2017-2025 Daniel Serpell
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
; with this program.  If not, see <http://www.gnu.org/licenses/>
;
; In addition to the permissions in the GNU General Public License, the
; authors give you unlimited permission to link the compiled version of
; this file into combinations with other programs, and to distribute those
; combinations without any restriction coming from the use of this file.
; (The General Public License restrictions do apply in other respects; for
; example, they cover modification of the file, and distribution when not
; linked into a combine executable.)


; Load Floating Point constant (and also, ADD)
; --------------------------------------------

.include "mc.inc"
        .export         check_fp_err

        .import         push_fr0, pop_fr1
        .importzp       next_instruction, cptr, IOERROR

        .include "atari.inc"

        .segment        "RUNTIME"

.ifndef FB_MC
.proc   EXE_FLOAT
        jsr     push_fr0

        ldy     #5
ldloop: lda     (cptr), y
        sta     FR0,y
        dey
        bpl     ldloop

        lda     cptr
        clc
        adc     #6
        sta     cptr
        bcc     xit
        inc     cptr+1
        bcs     xit
.endproc
.endif

.proc   EXE_FP_ADD
        jsr     pop_fr1
        jsr     FADD
.endproc        ; Fall-through
        ; Checks FP error, restores INT stack
        ; and returns to interpreter
.proc   check_fp_err
        ; Check error from last FP op
        bcc     xit
        lda     #3
        sta     IOERROR
::xit:
        NEXT_LDY
.endproc

.ifdef FB_MC
        .export         mc_fp_const
        .importzp       tmp1, sptr

; Inline FP constant loader for MC code:
;
;         jsr   mc_fp_const
;         .byte <6 constant bytes>
;         <next instruction>
;
; Loads the constant into FR0 (pushing the old value) and returns after
; the six bytes.
.proc   mc_fp_const
        pla
        sta     tmp1
        pla
        sta     tmp1+1
        jsr     push_fr0
        ldy     #6
loop:   lda     (tmp1), y
        sta     FR0-1, y
        dey
        bne     loop

        ; Return address = (last byte of the six) + 1
        clc
        lda     tmp1
        adc     #6
        sta     tmp1
        bcc     :+
        inc     tmp1+1
:
        lda     tmp1+1
        pha
        lda     tmp1
        pha
        ldy     sptr
        rts
.endproc
.endif

        .include "deftok.inc"
        deftoken "FLOAT"
        deftoken_mc "FP_ADD"

; vi:syntax=asm_ca65
