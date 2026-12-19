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

; mc-errors.inc: shared compiler error reporting
; ----------------------------------------------

        .import         EXE_PRINT_STR, EXE_INT_STR
        .importzp       linenum, bmax

mc_error:
        lda     #<err_line
        ldx     #>err_line
        jsr     EXE_PRINT_STR
        lda     linenum
        ldx     linenum+1
        jsr     mc_print_dec16
        lda     #<err_pos
        ldx     #>err_pos
        jsr     EXE_PRINT_STR
        lda     bmax
        jsr     mc_print_dec8
mc_eol_exit:
        lda     #<err_eol
        ldx     #>err_eol
error_msg:
        jsr     EXE_PRINT_STR
mc_exit:
        jmp     (DOSVEC)

mc_nomem:
        lda     #<err_nomem_msg
        ldx     #>err_nomem_msg
        bne     error_msg


; AX -> decimal string -> console, using the runtime's existing formatter.
mc_print_dec8:
        ldx     #0
; AX -> decimal string -> console, using the runtime's existing formatter.
mc_print_dec16:
        jsr     EXE_INT_STR
        jmp     EXE_PRINT_STR

err_line:  .byte 9, " at line "
err_pos:   .byte 8, " column "
err_nomem_msg: .byte 14, "out of memory", $9B
err_eol:   .byte 1, $9B
