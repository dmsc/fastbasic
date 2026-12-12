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
; In addition to the permissions in the GNU General Public License, the
; authors give you unlimited permission to link the compiled version of
; this file into combinations with other programs, and to distribute those
; combinations without any restriction coming from the use of this file.
; (The General Public License restrictions do apply in other respects; for
; example, they cover modification of the file, and distribution when not
; linked into a combine executable.)


; Load Floating Point numbers and constants
; -----------------------------------------

.include "mc.inc"
        .import         push_fr0
        .importzp       next_instruction, cptr

        .include "atari.inc"

        .segment        "RUNTIME"

.ifdef FB_MC
        .export         mc_fp_const

; Inline FP constant loader for MC code:
;
;         jsr   mc_fp_const
;         .byte <6 constant bytes>
;         <next instruction>
;
; Loads the constant into FR0 (pushing the old value) and returns after
; the six bytes.  FLPTR points to the constant while the shared tail loads
; it, and the CPU stack holds the address after the constant.
.proc   mc_fp_const
        ; The JSR return address is the byte before the constant.
        pla
        clc
        adc     #1
        tay
        pla
        adc     #0
        tax

        ; Push the address after the six constant bytes.
        tya
        clc
        adc     #5
        sta     FLPTR
        txa
        adc     #0
        pha
        lda     FLPTR
        pha
        tya
.endproc        ; Falls through to EXE_FP_LOAD
.else
.proc   EXE_FLOAT
        lda     cptr
        pha
        clc
        adc     #6
        sta     cptr
        lda     cptr+1
        tax
        adc     #0
        sta     cptr+1
        pla
.endproc        ; Falls through to EXE_FP_LOAD
.endif

.proc   EXE_FP_LOAD
        sta     FLPTR
        stx     FLPTR+1
.endproc        ; Falls through to load_fp

        ; Load the FP number pointed to by FLPTR into FR0, pushing the old
        ; value.  Interpreter code returns to the dispatcher; MC code returns
        ; to its caller or to the address pushed by mc_fp_const.
load_fp:
        jsr     push_fr0
        jsr     FLD0P
        NEXT_LDY

        .include "deftok.inc"
        deftoken "FLOAT"
        deftoken_mc "FP_LOAD"

; vi:syntax=asm_ca65
