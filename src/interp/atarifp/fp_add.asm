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


; Floating Point add and error checking
; -------------------------------------

.include "mc.inc"
        .export         check_fp_err

        .import         pop_fr1
        .importzp       next_instruction, IOERROR

        .include "atari.inc"

        .segment        "RUNTIME"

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

        .include "deftok.inc"
        deftoken_mc "FP_ADD"

; vi:syntax=asm_ca65
