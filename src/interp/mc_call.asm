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


; MC_CALL - generic call shim for tokens with inline operands
; -----------------------------------------------------------
;
; MC code for a token with inline operands is emitted as:
;
;         jsr   MC_CALL
;         .word EXE_token
;         <operand bytes, exactly as in the bytecode stream>
;         <next MC instruction>
;
; MC_CALL pops its own JSR return address, reads the routine address that
; follows it, points cptr at the first operand byte and calls the routine.
; The routine consumes its operands and ends with next_instruction, which
; returns to MC_CALL; the final JMP (cptr) continues with the next MC
; instruction (or with a jump target, for jump tokens).
;
; This file is only assembled in MC builds (FB_MC).

        .export         MC_CALL
        .importzp       sptr, cptr, mc_a, mc_x, mc_vec

        .segment        "RUNTIME"

.proc   MC_CALL
        ; Save the expression result
        sta     mc_a
        stx     mc_x

        ; cptr = address of the last byte of the JSR
        pla
        sta     cptr
        pla
        sta     cptr+1

        ; Read the routine address
        ldy     #1
        lda     (cptr), y
        sta     mc_vec
        iny
        lda     (cptr), y
        sta     mc_vec+1

        ; Skip the routine address, cptr = first operand byte
        clc
        lda     cptr
        adc     #3
        sta     cptr
        bcc     :+
        inc     cptr+1
:
        ; Restore the expression result and call the routine
        lda     mc_a
        ldx     mc_x
        ldy     sptr
        jsr     call_vec

        ; The routine advanced cptr past its operands (or set it to a jump
        ; target); continue there.
        jmp     (cptr)

call_vec:
        jmp     (mc_vec)
.endproc

; vi:syntax=asm_ca65
