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

; MC-only runtime support
; -----------------------
;
; The MC compiler inlines these interpreter operations, so the complete
; implementations are left out of the MC archives:
;
;   jump.asm      -> EXE_END only
;   saddr.asm     -> saddr zero-page pointer only
;   varaddr.asm   -> var_page storage byte only
;   for_exit.asm  -> next_ins_incsp_2 only
;
; Keep those few symbols here so the MC link does not pull the interpreter
; bodies just for the shared entry points.

.include "mc.inc"

        .exportzp       saddr
        .zeropage
saddr:  .res    2

        .segment        "RUNTIME"

; clear_data stores the variable page here.  MC code reads variables through
; inline absolute operands, so nothing reads this byte back.
        .export         var_page
var_page:       .byte   0

; Return to the compiler/DOS from error and END paths.
        .export         EXE_END
        .importzp       saved_cpu_stack
.proc   EXE_END
        ldx     saved_cpu_stack
        txs
        rts
.endproc

; Return after popping two more words from the integer stack.  Used by the
; MOVE/MSET/NMOVE/STR_IDX runtime helpers.
        .export         next_ins_incsp_2
.proc   next_ins_incsp_2
        inc     sptr
        NEXT_INCSP
.endproc

; vi:syntax=asm_ca65
