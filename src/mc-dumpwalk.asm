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

; MC walker dump routine.  Linked only into label-debug variants.

.ifdef MC_LABEL_DEBUG
        .export         mc_dump_walk
        .import         putc
        .importzp       tmp1, mc_w_tok, mc_w_label
        .import         dbg_print_hex8
        .import         mc_walk_first, mc_walk_next
        .import         mc_label_order_base, mc_label_order_count
        .include        "mc-walker.inc"

        .segment "MCGEN"

; Print the walker item stream: "Txx " or "Lxx ".
mc_dump_walk:
        lda     #'O'
        jsr     putc
        lda     mc_label_order_base
        sta     tmp1
        lda     mc_label_order_base+1
        sta     tmp1+1
        ldy     #0
ord_loop:
        cpy     mc_label_order_count
        beq     ord_done
        lda     (tmp1),y
        jsr     dbg_print_hex8
        iny
        jmp     ord_loop
ord_done:
        lda     #$9B
        jsr     putc
        jsr     mc_walk_first
walk_loop:
        cmp     #IR_END
        bne     :+
        jmp     walk_done
:       cmp     #IR_TOKEN
        bne     :+
        jmp     walk_token
:
        lda     #'L'
        jsr     putc
        lda     mc_w_label
        jsr     dbg_print_hex8
        lda     #' '
        jsr     putc
        jmp     walk_next
walk_token:
        lda     #'T'
        jsr     putc
        lda     mc_w_tok
        jsr     dbg_print_hex8
        lda     #' '
        jsr     putc
walk_next:
        jsr     mc_walk_next
        jmp     walk_loop
walk_done:
        lda     #$9B
        jsr     putc
        rts
.endif

; vi:syntax=asm_ca65
