; mc-data.asm: extract DATA/CSTRING blocks and patch DATA addresses
; ------------------------------------------------------------------
;
; DATA and CSTRING blocks are copied out of the IR into the output buffer;
; the IR keeps code markers.  mc_patch_data resolves the recorded DATA address
; words once the final output layout is known.

.ifdef MC_WRITE_XEX
.include "mc-defs.inc"
.include "mc-state.inc"
.include "mc-walker.inc"

        .import         mc_walk_first, mc_walk_next
        .importzp       mc_w_tok, mc_w_ptr
        .importzp       TOK_DATA, TOK_CSTRING
        .import         bytecode_start
        .import         move_dwn
        .import         mc_err_too_large
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest

        .export         mc_extract_data, mc_patch_data, mc_extract_cstrings

        .segment "MCGEN"

; Extract DATA blocks into the generated data area and record source/dest
; offsets.  DATA tokens with length $FFFF are code markers and produce no
; bytes.
mc_extract_data:
        lda     #0
        sta     mc_data_len
        sta     mc_data_len+1
        sta     mc_data_map_count
        jsr     mc_walk_first
mc_data_scan:
        cmp     #IR_END
        bne     :+
mc_data_scan_done:
        rts
:       cmp     #IR_TOKEN
        bne     mc_data_scan_next_jmp
        lda     mc_w_tok
        cmp     #TOK_DATA
        beq     :+
mc_data_scan_next_jmp:
        jmp     mc_data_scan_next
:
        ; Length at mc_w_ptr+1/+2.
        ldy     #1
        lda     (mc_w_ptr),y
        sta     mc_data_copy_len
        iny
        lda     (mc_w_ptr),y
        sta     mc_data_copy_len+1
        ; Valid DATA lengths are below 256 pages; $FFxx is the code marker.
        cmp     #$FF
        beq     mc_data_scan_next_jmp
        ; Bounds: all output must stay below the heap scratch tables.
        clc
        lda     mc_data_len
        adc     mc_data_copy_len
        sta     tmp1
        lda     mc_data_len+1
        adc     mc_data_copy_len+1
        sta     tmp1+1
        lda     tmp1
        cmp     mc_out_max
        lda     tmp1+1
        sbc     mc_out_max+1
        bcs     mc_data_overflow
        lda     mc_data_map_count
        cmp     #64
        bcs     mc_data_overflow
        ; Record the original source block start (relocation values use it)
        ; and its final output address.
        clc
        lda     mc_w_ptr
        adc     #3
        sta     tmp2
        lda     mc_w_ptr+1
        adc     #0
        sta     tmp3
        ldx     mc_data_map_count
        lda     tmp2
        sta     mc_data_src_lo,x
        sec
        lda     tmp3
        sbc     mc_ir_delta_pages
        sta     mc_data_src_hi,x
        clc
        lda     #<MC_FINAL_DATA
        adc     mc_data_len
        sta     mc_data_final_lo,x
        lda     #>MC_FINAL_DATA
        adc     mc_data_len+1
        sta     mc_data_final_hi,x

        ; Staging destination = CODE + mc_data_len.
        clc
        lda     #<bytecode_start
        adc     mc_data_len
        sta     move_dest
        lda     #>bytecode_start
        adc     mc_data_len+1
        sta     move_dest+1

        ; Move any DATA address words that live inside this block.
        jsr     mc_adjust_reloc_block

        lda     tmp2
        sta     move_source
        lda     tmp3
        sta     move_source+1
        jsr     mc_copy_data
        clc
        lda     mc_data_len
        adc     mc_data_copy_len
        sta     mc_data_len
        lda     mc_data_len+1
        adc     mc_data_copy_len+1
        sta     mc_data_len+1
        inc     mc_data_map_count
mc_data_scan_next:
        jsr     mc_walk_next
        jmp     mc_data_scan
mc_data_overflow:
        jmp     mc_err_too_large

; Move relocation locations that point inside the current DATA block.
; Input: tmp2/tmp3 = block source, mc_data_copy_len = length,
;        move_dest = working destination.
mc_adjust_reloc_block:
        clc
        lda     tmp2
        adc     mc_data_copy_len
        sta     mc_data_orig_len
        lda     tmp3
        adc     mc_data_copy_len+1
        sta     mc_data_orig_len+1
        ; delta = destination - source
        sec
        lda     move_dest
        sbc     tmp2
        sta     tmp1
        lda     move_dest+1
        sbc     tmp3
        sta     tmp1+1
        ldy     #0
adj_reloc_loop:
        cpy     mc_num_reloc_labels
        beq     adj_reloc_done
        lda     mc_reloc_label_hi,y
        cmp     mc_data_orig_len+1
        bcc     adj_reloc_low
        bne     adj_reloc_next
        lda     mc_reloc_label_lo,y
        cmp     mc_data_orig_len
        bcs     adj_reloc_next
adj_reloc_low:
        lda     mc_reloc_label_hi,y
        cmp     tmp3
        bcc     adj_reloc_next
        bne     adj_reloc_inside
        lda     mc_reloc_label_lo,y
        cmp     tmp2
        bcc     adj_reloc_next
adj_reloc_inside:
        clc
        lda     mc_reloc_label_lo,y
        adc     tmp1
        sta     mc_reloc_label_lo,y
        lda     mc_reloc_label_hi,y
        adc     tmp1+1
        sta     mc_reloc_label_hi,y
adj_reloc_next:
        iny
        bne     adj_reloc_loop
adj_reloc_done:
        rts

; Copy disjoint DATA/CSTRING bytes from the IR heap to the lower BSS buffer.
mc_copy_data:
        lda     mc_data_copy_len
        ldx     mc_data_copy_len+1
        jmp     move_dwn

; Copy CSTRING data in IR order after the DATA blocks.  Code generation sees
; the same order and advances mc_str_addr by one length byte plus characters.
mc_extract_cstrings:
        lda     mc_data_len
        sta     mc_cstr_start
        sta     mc_str_addr
        lda     mc_data_len+1
        sta     mc_cstr_start+1
        sta     mc_str_addr+1
        jsr     mc_walk_first
mc_cstr_scan:
        cmp     #IR_END
        bne     :+
        jmp     mc_cstr_scan_done
:       cmp     #IR_TOKEN
        bne     mc_cstr_scan_next
        lda     mc_w_tok
        cmp     #TOK_CSTRING
        bne     mc_cstr_scan_next
        ; Copy [length][bytes] from the IR to the data buffer.
        ldy     #1
        lda     (mc_w_ptr),y
        sta     mc_data_orig_len
        lda     #0
        sta     mc_data_orig_len+1
        inc     mc_data_orig_len
        bne     :+
        inc     mc_data_orig_len+1
:
        ; Bounds: all output must stay below the heap scratch tables.
        clc
        lda     mc_data_len
        adc     mc_data_orig_len
        sta     tmp1
        lda     mc_data_len+1
        adc     mc_data_orig_len+1
        sta     tmp1+1
        lda     tmp1
        cmp     mc_out_max
        lda     tmp1+1
        sbc     mc_out_max+1
        bcs     mc_cstr_overflow

        clc
        lda     mc_w_ptr
        adc     #1
        sta     move_source
        lda     mc_w_ptr+1
        adc     #0
        sta     move_source+1
        clc
        lda     #<bytecode_start
        adc     mc_data_len
        sta     move_dest
        lda     #>bytecode_start
        adc     mc_data_len+1
        sta     move_dest+1
        lda     mc_data_orig_len
        sta     mc_data_copy_len
        lda     mc_data_orig_len+1
        sta     mc_data_copy_len+1
        jsr     mc_copy_data

        clc
        lda     mc_data_len
        adc     mc_data_orig_len
        sta     mc_data_len
        lda     mc_data_len+1
        adc     mc_data_orig_len+1
        sta     mc_data_len+1
mc_cstr_scan_next:
        jsr     mc_walk_next
        jmp     mc_cstr_scan
mc_cstr_overflow:
        jmp     mc_err_too_large
mc_cstr_scan_done:
        rts

; Convert every recorded DATA address word to its final output address.
mc_patch_data:
        ldy     #0
        sty     mc_reloc_idx
patch_loop:
        ldy     mc_reloc_idx
        cpy     mc_num_reloc_labels
        beq     patch_done
        lda     mc_reloc_label_lo,y
        sta     tmp1
        lda     mc_reloc_label_hi,y
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        sta     tmp3
        ldx     mc_data_map_count
        dex
        bmi     patch_next
patch_find:
        lda     tmp2
        cmp     mc_data_src_lo,x
        lda     tmp3
        sbc     mc_data_src_hi,x
        bcs     patch_found
        dex
        bpl     patch_find
        bmi     patch_next
patch_found:
        sec
        lda     tmp2
        sbc     mc_data_src_lo,x
        sta     tmp2
        lda     tmp3
        sbc     mc_data_src_hi,x
        sta     tmp3
        clc
        lda     mc_data_final_lo,x
        adc     tmp2
        sta     tmp2
        lda     mc_data_final_hi,x
        adc     tmp3
        sta     tmp3
        ldy     #0
        lda     tmp2
        sta     (tmp1),y
        iny
        lda     tmp3
        sta     (tmp1),y
patch_next:
        inc     mc_reloc_idx
        bne     patch_loop
patch_done:
        rts

.endif
