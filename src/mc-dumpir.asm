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

; MC IR dump routines.  Linked only into explicit dump compiler variants.

        .import         putc
        .import         dbg_print_hex8, mc_dump_operands
        .include        "mc-walker.inc"

        .segment "MCGEN"

; Compact post-optimization item stream for the conformance harness.
mc_dump_items:
        jsr     mc_walk_first
dump_item_loop:
        beq     dump_item_done
        bpl     dump_item_token
        lda     #'L'
        jsr     putc
        lda     mc_w_label
        jsr     dbg_print_hex8
        lda     #' '
        jsr     putc
        jmp     dump_item_next
dump_item_token:
        lda     #'T'
        jsr     putc
        lda     mc_w_tok
        jsr     dbg_print_hex8
        jsr     mc_dump_operands
        lda     #' '
        jsr     putc
dump_item_next:
        jsr     mc_walk_next
        jmp     dump_item_loop
dump_item_done:
        lda     #$9B
        jmp     putc
.export mc_dump_items

; vi:syntax=asm_ca65
