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
        .importzp       move_source
        .import         dbg_print_hex8
        .import         mc_dump_i, mc_dump_size, mc_dump_lab
        .include        "mc-walker.inc"
.ifdef MC_DUMP_IR
        .import         mc_walk_first, mc_walk_next
        .importzp       mc_w_tok, mc_w_label, mc_w_ptr
        .import         mc_tok_class, mc_lay_size, mc_lay_label
.endif
.ifdef MC_LABEL_DEBUG
        .import         __HEAP_RUN__
.endif

        .segment "MCGEN"

.ifdef MC_DUMP_IR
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
.ifdef MC_DUMP_OPERANDS
        jsr     mc_dump_operands
.endif
        lda     #' '
        jsr     putc
dump_item_next:
        jsr     mc_walk_next
        jmp     dump_item_loop
dump_item_done:
        lda     #$9B
        jsr     putc
        rts
.export mc_dump_items

.ifdef MC_DUMP_OPERANDS
; Print the current token's operands as :XX, with :L for label operands.
mc_dump_operands:
        lda     mc_w_ptr
        sta     move_source
        lda     mc_w_ptr+1
        sta     move_source+1
        ldx     mc_w_tok
        ldy     mc_tok_class,x
        lda     mc_lay_size,y
        cmp     #$FF
        beq     dump_ops_string
        cmp     #$FE
        beq     dump_ops_data
        sec
        sbc     #1
        sta     mc_dump_size
        lda     mc_lay_label,y
        sta     mc_dump_lab
        lda     #0
        sta     mc_dump_i
dump_ops_loop:
        lda     mc_dump_i
        cmp     mc_dump_size
        beq     dump_ops_done
        cmp     mc_dump_lab
        bne     dump_ops_byte
        lda     #':'
        jsr     putc
        lda     #'L'
        jsr     putc
        lda     mc_dump_i
        clc
        adc     #2
        sta     mc_dump_i
        jmp     dump_ops_loop
dump_ops_byte:
        lda     #':'
        jsr     putc
        ldy     mc_dump_i
        iny
        lda     (move_source),y
        jsr     dbg_print_hex8
        inc     mc_dump_i
        jmp     dump_ops_loop
dump_ops_string:
        lda     #':'
        jsr     putc
        ldy     #1
        lda     (move_source),y
        sta     mc_dump_size
        jsr     dbg_print_hex8
        lda     #2
        sta     mc_dump_i
dump_ops_str_loop:
        lda     mc_dump_size
        beq     dump_ops_done
        lda     #':'
        jsr     putc
        ldy     mc_dump_i
        lda     (move_source),y
        jsr     dbg_print_hex8
        inc     mc_dump_i
        dec     mc_dump_size
        jmp     dump_ops_str_loop
dump_ops_data:
        lda     #':'
        jsr     putc
        lda     #'?'
        jsr     putc
dump_ops_done:
        rts
.endif
.endif

.ifdef MC_LABEL_DEBUG
mc_dump_ir:
        lda     #<__HEAP_RUN__
        sta     move_source
        lda     #>__HEAP_RUN__
        sta     move_source+1
        ldy     #0
:       lda     (move_source),y
        jsr     dbg_print_hex8
        lda     #' '
        jsr     putc
        iny
        cpy     #$60
        bne     :-
        lda     #$9B
        jsr     putc
        rts
.export mc_dump_ir
.endif

; vi:syntax=asm_ca65
