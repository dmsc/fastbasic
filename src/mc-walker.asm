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
; The walker state is in BSS and can be saved/restored by copying it.
;
; Item return values (A, Z=1 only for IR_END):
;   IR_TOKEN = 1   token at mc_w_ptr, operands follow
;   IR_LABEL = 2   label target; mc_w_label is the parser label number
;   IR_END   = 0   end of IR
;
; While IR_TOKEN is current, mc_w_tok/mc_w_ptr/mc_w_off point at the token.
; The next call advances over the token and its operands first.

        .export         mc_walk_first, mc_walk_next, mc_walk_seek, mc_sort_label_order
        .export         mc_w_off, mc_w_ptr, mc_w_tok, mc_w_have
        .export         mc_w_next, mc_w_label, mc_w_ir_len

        .import         __HEAP_RUN__
        .import         mc_ir_end, mc_target_base
        .import         mc_label_order_base, mc_label_order_count
        .import         mc_tok_size
        .importzp       TOK_DATA, TOK_CSTRING
        .importzp       tmp1, tmp2, tmp3, move_source

        .include        "mc-walker.inc"

        .segment "BSS"
mc_w_off:       .res    2
mc_w_ptr:       .res    2
mc_w_tok:       .res    1
mc_w_have:      .res    1
mc_w_next:      .res    1
mc_w_label:     .res    1
mc_w_ir_len:    .res    2
mc_sort_i:      .res    1
mc_sort_j:      .res    1
mc_sort_id:     .res    1
mc_sort_tmp:    .res    1
mc_sort_off:    .res    2

        .segment "MCGEN"
;----------------------------------------------------------------------
; Start a new walk at offset 0.
;----------------------------------------------------------------------
mc_walk_first:
        lda     #0
        sta     mc_w_off
        sta     mc_w_off+1
        sta     mc_w_next
        sta     mc_w_have
        sec
        lda     mc_ir_end
        sbc     #<__HEAP_RUN__
        sta     mc_w_ir_len
        lda     mc_ir_end+1
        sbc     #>__HEAP_RUN__
        sta     mc_w_ir_len+1
        jsr     mc_update_ptr
        jmp     mc_check_labels

;----------------------------------------------------------------------
; Sort the label-order list by target offset (insertion sort).
;----------------------------------------------------------------------
mc_sort_label_order:
        lda     mc_label_order_count
        cmp     #2
        bcs     :+
        rts
:       lda     mc_label_order_base
        sta     move_source
        lda     mc_label_order_base+1
        sta     move_source+1
        lda     #1
        sta     mc_sort_i
sort_outer:
        lda     mc_sort_i
        cmp     mc_label_order_count
        bcs     sort_done
        ldy     mc_sort_i
        lda     (move_source),y
        sta     mc_sort_id
        jsr     mc_order_offset
        lda     tmp2
        sta     mc_sort_off
        lda     tmp3
        sta     mc_sort_off+1
        lda     mc_sort_i
        sta     mc_sort_j
sort_inner:
        lda     mc_sort_j
        beq     sort_place
        ldy     mc_sort_j
        dey
        lda     (move_source),y
        jsr     mc_order_offset
        lda     tmp2
        cmp     mc_sort_off
        lda     tmp3
        sbc     mc_sort_off+1
        bcc     sort_place
        ldy     mc_sort_j
        dey
        lda     (move_source),y
        iny
        sta     (move_source),y
        dec     mc_sort_j
        jmp     sort_inner
sort_place:
        ldy     mc_sort_j
        lda     mc_sort_id
        sta     (move_source),y
        inc     mc_sort_i
        jmp     sort_outer
sort_done:
        rts

; A = label number; returns its target offset in tmp2/tmp3.
mc_order_offset:
        sta     mc_sort_tmp
        sta     tmp1
        lda     #0
        sta     tmp1+1
        asl     tmp1
        rol     tmp1+1
        lda     tmp1
        clc
        adc     mc_sort_tmp
        sta     tmp1
        lda     tmp1+1
        adc     #0
        sta     tmp1+1
        clc
        lda     mc_target_base
        adc     tmp1
        sta     tmp1
        lda     mc_target_base+1
        adc     tmp1+1
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        sta     tmp3
        rts

;----------------------------------------------------------------------
; Seek to an IR offset and return the first item there.
; Input: A = low offset, X = high offset.
;----------------------------------------------------------------------
mc_walk_seek:
        sta     mc_w_off
        stx     mc_w_off+1
        ; Refresh the IR length after a rewrite.
        sec
        lda     mc_ir_end
        sbc     #<__HEAP_RUN__
        sta     mc_w_ir_len
        lda     mc_ir_end+1
        sbc     #>__HEAP_RUN__
        sta     mc_w_ir_len+1
        lda     #0
        sta     mc_w_next
seek_loop:
        lda     mc_w_next
        cmp     mc_label_order_count
        bcs     seek_ptr
        lda     mc_label_order_base
        sta     tmp2
        lda     mc_label_order_base+1
        sta     tmp2+1
        ldy     mc_w_next
        lda     (tmp2),y
        sta     mc_w_label
        jsr     mc_target_ptr
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        sta     tmp3
        lda     tmp2
        cmp     mc_w_off
        lda     tmp3
        sbc     mc_w_off+1
        bcs     seek_ptr
        inc     mc_w_next
        jmp     seek_loop
seek_ptr:
        jsr     mc_update_ptr
        lda     #0
        sta     mc_w_have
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
        lda     mc_tok_size,x
        sta     tmp2
        lda     #0
        sta     tmp3
        inc     tmp2
        bne     walk_advance
        inc     tmp3
        jmp     walk_advance

walk_data:
        ; TOK_DATA, length word, opaque bytes.
        jsr     mc_ptr_tmp1
        ldy     #1
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        sta     tmp3
        ; $FFFF is the reserved code-label marker: the body follows it, so
        ; advance over only the three marker bytes.
        lda     tmp2
        cmp     #$FF
        bne     data_block
        lda     tmp3
        cmp     #$FF
        bne     data_block
        lda     #3
        sta     tmp2
        lda     #0
        sta     tmp3
        jmp     walk_advance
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
        jsr     mc_ptr_tmp1
        ldy     #1
        lda     (tmp1),y
        sta     tmp2
        lda     #0
        sta     tmp3
        clc
        lda     tmp2
        adc     #2
        sta     tmp2
        lda     tmp3
        adc     #0
        sta     tmp3

walk_advance:
        jsr     mc_add_off
        lda     #0
        sta     mc_w_have
        jsr     mc_update_ptr

;----------------------------------------------------------------------
; Return label targets at the current offset, then the token or IR_END.
;----------------------------------------------------------------------
mc_check_labels:
        lda     mc_w_next
        cmp     mc_label_order_count
        bcs     mc_check_end

        ; target label number = order[next]
        lda     mc_label_order_base
        sta     tmp2
        lda     mc_label_order_base+1
        sta     tmp2+1
        ldy     mc_w_next
        lda     (tmp2),y
        sta     mc_w_label

        ; target offset = targets[label][0..1]
        jsr     mc_target_ptr
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        sta     tmp3

        ; if ir_off < target: no label here, check the token/end.
        lda     mc_w_off
        cmp     tmp2
        lda     mc_w_off+1
        sbc     tmp3
        bcc     mc_check_end
        bne     mc_label_stale

        ; high bytes equal; equal low bytes mean this is our target.
        lda     mc_w_off
        cmp     tmp2
        bne     mc_label_stale

        inc     mc_w_next
        lda     #IR_LABEL
        rts

mc_label_stale:
        ; Should not happen with an offset-sorted order list; skip it rather
        ; than looping forever.
        inc     mc_w_next
        jmp     mc_check_labels

mc_check_end:
        lda     mc_w_off
        cmp     mc_w_ir_len
        lda     mc_w_off+1
        sbc     mc_w_ir_len+1
        bcs     walk_end

        jsr     mc_ptr_tmp1
        ldy     #0
        lda     (tmp1),y
        sta     mc_w_tok
        lda     #1
        sta     mc_w_have
        lda     #IR_TOKEN
        rts

walk_end:
        lda     #IR_END
        rts

;----------------------------------------------------------------------
; Helpers.  tmp1..tmp3 are scratch.
;----------------------------------------------------------------------

; mc_w_label -> tmp1 points at targets[label] (3 bytes: lo, hi, kind).
mc_target_ptr:
        lda     mc_w_label
        sta     tmp1
        lda     #0
        sta     tmp1+1
        asl     tmp1
        rol     tmp1+1
        lda     tmp1
        clc
        adc     mc_w_label
        sta     tmp1
        lda     tmp1+1
        adc     #0
        sta     tmp1+1
        clc
        lda     mc_target_base
        adc     tmp1
        sta     tmp1
        lda     mc_target_base+1
        adc     tmp1+1
        sta     tmp1+1
        rts

; Add tmp2/tmp3 to mc_w_off.
mc_add_off:
        clc
        lda     mc_w_off
        adc     tmp2
        sta     mc_w_off
        lda     mc_w_off+1
        adc     tmp3
        sta     mc_w_off+1
        rts

; tmp1 = mc_w_ptr, for indirect reads.
mc_ptr_tmp1:
        lda     mc_w_ptr
        sta     tmp1
        lda     mc_w_ptr+1
        sta     tmp1+1
        rts

; mc_w_ptr = __HEAP_RUN__ + mc_w_off.
mc_update_ptr:
        lda     mc_w_off
        sta     mc_w_ptr
        lda     mc_w_off+1
        clc
        adc     #>__HEAP_RUN__
        sta     mc_w_ptr+1
        rts

; vi:syntax=asm_ca65
