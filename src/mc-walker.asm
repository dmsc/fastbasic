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

; mc-walker.asm: IR item walker for the Atari MC compiler
; ------------------------------------------------------
;
; Presents the IR as a stream of IR_TOKEN, IR_LABEL and IR_END items.
; The walker state is in zero page and can be saved/restored by copying it.
;
; Item return values in A, with flags valid for immediate dispatch:
;   IR_TOKEN = 1   token at mc_w_ptr, operands follow; Z=0, N=0
;   IR_LABEL = 128 label target; mc_w_label is the parser label number; Z=0, N=1
;   IR_END   = 0   end of IR; Z=1, N=0
;
; Use BEQ for IR_END and BMI for IR_LABEL; otherwise the item is IR_TOKEN.
; While IR_TOKEN is current, mc_w_tok/mc_w_ptr/mc_w_off point at the token.
; The next call advances over the token and its operands first.

        .export         mc_walk_first, mc_walk_next, mc_walk_seek, mc_sort_label_order
        .export         mc_order_offset
        .exportzp       mc_w_off, mc_w_ptr, mc_w_tok, mc_w_have
        .exportzp       mc_w_next, mc_w_label, mc_w_ir_len, mc_sort_i, mc_sort_j

        .importzp       mc_ir_page
        .importzp       mc_ir_end, mc_target_base
        .importzp       mc_label_order_base
        .importzp       mc_label_order_count
        .import         mc_label_target_ptr
        .import         mc_tok_class_packed, mc_lay_size
        .export         mc_tok_class_get
        .importzp       TOK_DATA, TOK_CSTRING
        .importzp       tmp1, tmp2, tmp3, move_source

; This module defines the walker entry points; the include imports them for
; the other users.
MC_WALKER_IMPL = 1
        .include        "mc-walker.inc"

        .segment "MCZP": zeropage
mc_w_off:       .res    2
mc_w_ptr:       .res    2
mc_w_tok:       .res    1
mc_w_have:      .res    1
mc_w_next:      .res    1
mc_w_label:     .res    1
mc_w_ir_len:    .res    2
mc_sort_i:      .res    1
mc_sort_j:      .res    1

        .segment "BSS"
mc_sort_off:    .res    2

        .segment "MCGEN"
;----------------------------------------------------------------------
; Start a new walk at offset 0.
;----------------------------------------------------------------------
mc_walk_first:
        lda     #0
        sta     mc_w_off
        sta     mc_w_off+1
        jsr     mc_reset_walk
        jsr     mc_update_ptr
        jmp     mc_check_labels

; Reset the per-walk cursor fields and cache the current IR length.
mc_reset_walk:
        lda     #0
        sta     mc_w_next
        sta     mc_w_have
        lda     mc_ir_end
        sta     mc_w_ir_len
        sec
        lda     mc_ir_end+1
        sbc     mc_ir_page
        sta     mc_w_ir_len+1
        rts

;----------------------------------------------------------------------
; Sort the label-order list by target offset (insertion sort).
;----------------------------------------------------------------------
mc_sort_label_order:
        lda     mc_label_order_count
        cmp     #2
        bcc     sort_done
        lda     mc_label_order_base
        sta     move_source
        lda     mc_label_order_base+1
        sta     move_source+1
        ldy     #1
sort_outer:
        lda     (move_source),y
        sty     mc_sort_i
        pha
        jsr     mc_order_offset
        stx     mc_sort_off
        sta     mc_sort_off+1
        ldy     mc_sort_i
sort_inner:
        ; Y is the insertion slot; compare the item immediately before it.
        sty     mc_sort_j
        dey
        lda     (move_source),y
        jsr     mc_order_offset
        ; Low-first 16-bit compare; CPX supplies the borrow for SBC.
        cpx     mc_sort_off
        sbc     mc_sort_off+1
        ldy     mc_sort_j
        bcc     sort_place
        dey
        lda     (move_source),y
        iny
        sta     (move_source),y
        dey
        bne     sort_inner
sort_place:
        pla
        sta     (move_source),y
sort_next:
        ldy     mc_sort_i
        iny
        cpy     mc_label_order_count
        bcc     sort_outer
sort_done:
        rts

; A = label number; returns A = high byte, X = low byte of the target offset.
mc_order_offset:
        ldy     mc_target_base
        sty     tmp1
        ldy     mc_target_base+1
        sty     tmp1+1
        tay
        asl
        bcc     skip1
        inc     tmp1+1
        clc
skip1:  adc     tmp1
        sta     tmp1
        bcc     skip2
        inc     tmp1+1
skip2:  lda     (tmp1),y
        tax
        iny
        bne     :+
        ; Label 255 wraps Y; the high byte is one page above the pointer.
        inc     tmp1+1
:       lda     (tmp1),y
        rts

;----------------------------------------------------------------------
; Seek to an IR offset and return the first item there.
; Input: A = low offset, X = high offset.
;----------------------------------------------------------------------
mc_walk_seek:
        sta     mc_w_off
        stx     mc_w_off+1
        ; Refresh the IR length after a rewrite.  The heap is page aligned.
        jsr     mc_reset_walk
        lda     mc_label_order_base
        sta     tmp2
        lda     mc_label_order_base+1
        sta     tmp2+1
seek_loop:
        ldy     mc_w_next
        cpy     mc_label_order_count
        bcs     seek_ptr
        lda     (tmp2),y
        sta     mc_w_label
        jsr     mc_label_target_ptr
        ldy     #0
        lda     (tmp1),y
        cmp     mc_w_off
        iny
        lda     (tmp1),y
        sbc     mc_w_off+1
        bcs     seek_ptr
        inc     mc_w_next
        bne     seek_loop       ; the order count is below 256
seek_ptr:
        jsr     mc_update_ptr
        jmp     mc_check_labels

;----------------------------------------------------------------------
; Return the next item.
;----------------------------------------------------------------------
mc_walk_next:
        lda     mc_w_have
        beq     mc_check_labels

        ; Advance over the token returned by the previous call.
        lda     mc_w_tok
        cmp     #TOK_DATA
        beq     walk_data
        cmp     #TOK_CSTRING
        beq     walk_string

        tax
        jsr     mc_tok_class_get
        lda     mc_lay_size,y
        sta     tmp2
        lda     #0
        sta     tmp3
        beq     walk_advance

walk_data:
        ; TOK_DATA, length word, opaque bytes.
        ldy     #1
        lda     (mc_w_ptr),y
        sta     tmp2
        iny
        lda     (mc_w_ptr),y
        sta     tmp3
        ; $FFFF is the reserved code-label marker: the body follows it, so
        ; advance over only the three marker bytes.
        cmp     #$FF
        bne     data_block
        lda     #0
        sta     tmp2
        sta     tmp3
data_block:
        clc
        lda     tmp2
        adc     #3
        sta     tmp2
        lda     tmp3
        adc     #0
        sta     tmp3
        jmp     walk_advance

walk_string:
        ; TOK_CSTRING, length byte, characters.
        ldy     #1
        lda     (mc_w_ptr),y
        adc     #1
        sta     tmp2
        lda     #0
        adc     #0
        sta     tmp3

walk_advance:
        clc
        lda     mc_w_off
        adc     tmp2
        sta     mc_w_off
        lda     mc_w_off+1
        adc     tmp3
        sta     mc_w_off+1
        lda     #0
        sta     mc_w_have
        jsr     mc_update_ptr

;----------------------------------------------------------------------
; Return label targets at the current offset, then the token or IR_END.
;----------------------------------------------------------------------
mc_check_labels:
        ldy     mc_w_next
        cpy     mc_label_order_count
        bcs     mc_check_end

        ; target label number = order[next]
        lda     mc_label_order_base
        sta     tmp2
        lda     mc_label_order_base+1
        sta     tmp2+1
        lda     (tmp2),y
        sta     mc_w_label

        ; Compare target high, then low, without temporary stores.
        jsr     mc_label_target_ptr
        ldy     #1
        lda     (tmp1),y
        cmp     mc_w_off+1
        bcc     mc_label_stale
        bne     mc_check_end
        dey
        lda     (tmp1),y
        cmp     mc_w_off
        bcc     mc_label_stale
        bne     mc_check_end

        inc     mc_w_next
        lda     #IR_LABEL
        rts

mc_label_stale:
        ; Should not happen with an offset-sorted order list; skip it rather
        ; than looping forever.
        inc     mc_w_next
        bne     mc_check_labels ; the order count is below 256

mc_check_end:
        lda     mc_w_off
        cmp     mc_w_ir_len
        lda     mc_w_off+1
        sbc     mc_w_ir_len+1
        bcs     walk_end

        ldy     #0
        lda     (mc_w_ptr),y
        sta     mc_w_tok
        lda     #IR_TOKEN
        sta     mc_w_have
        rts

walk_end:
        lda     #IR_END
        rts

;----------------------------------------------------------------------
; Helpers.  tmp1..tmp3 are scratch.
;----------------------------------------------------------------------

; X = token; Y = class.  Classes are packed two per byte in token order.
mc_tok_class_get:
        txa
        lsr
        tay
        lda     mc_tok_class_packed,y
        bcc     :+
        lsr
        lsr
        lsr
        lsr
:       and     #$0F
        tay
        rts

; mc_w_ptr = (mc_ir_page << 8) + mc_w_off.
mc_update_ptr:
        lda     mc_w_off
        sta     mc_w_ptr
        lda     mc_w_off+1
        clc
        adc     mc_ir_page
        sta     mc_w_ptr+1
        rts

; vi:syntax=asm_ca65
