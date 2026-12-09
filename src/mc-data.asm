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
        .importzp       mc_w_tok, mc_w_ptr, mc_sort_i
        .importzp       TOK_DATA, TOK_CSTRING
        .import         bytecode_start
        .import         move_dwn
        .import         mc_err_too_large
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest

        .export         mc_extract_data, mc_patch_data, mc_extract_cstrings

; The DATA map count is live only from extraction through patching, after the
; label order has been sorted and before the next sort.  Reuse the sorter's
; scratch byte instead of reserving another BSS byte.
mc_data_map_count = mc_sort_i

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
:       bmi     mc_data_scan_next_jmp
        lda     mc_w_tok
        cmp     #TOK_DATA
        beq     :+
mc_data_scan_next_jmp:
        jmp     mc_data_scan_next
:
        ; Length at mc_w_ptr+1/+2.
        ldy     #1
        lda     (mc_w_ptr),y
        sta     tmp2
        iny
        lda     (mc_w_ptr),y
        sta     tmp3
        ; Valid DATA lengths are below 256 pages; $FFxx is the code marker.
        cmp     #$FF
        beq     mc_data_scan_next_jmp
        ldx     mc_data_map_count
        cpx     #64
        bcs     mc_data_overflow
        ; Record the original source block start (relocation values use it)
        ; and its final output address.
        clc
        lda     mc_w_ptr
        adc     #3
        sta     move_source
        lda     mc_w_ptr+1
        adc     #0
        sta     move_source+1
        lda     move_source
        sta     mc_data_src_lo,x
        sec
        lda     move_source+1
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

        ; Bounds: all output must stay below the heap scratch tables.  The
        ; old length is no longer needed, so advance it before the copy.
        clc
        lda     mc_data_len
        adc     tmp2
        sta     mc_data_len
        lda     mc_data_len+1
        adc     tmp3
        sta     mc_data_len+1
        lda     mc_data_len
        cmp     mc_out_max
        lda     mc_data_len+1
        sbc     mc_out_max+1
        bcs     mc_data_overflow

        ; Move any DATA address words that live inside this block.
        jsr     mc_adjust_reloc_block
        jsr     mc_copy_data
        inc     mc_data_map_count
mc_data_scan_next:
        jsr     mc_walk_next
        jmp     mc_data_scan
mc_data_overflow:
        jmp     mc_err_too_large

; Move relocation locations that point inside the current DATA block.
; Input: move_source/move_dest = block source/destination,
;        tmp2/tmp3 = block length.
mc_adjust_reloc_block:
        ldy     mc_num_reloc_labels
        beq     adj_reloc_done
        dey
adj_reloc_loop:
        ; diff = label - source; a borrow means it is before the block.
        sec
        lda     mc_reloc_label_lo,y
        sbc     move_source
        sta     tmp1
        lda     mc_reloc_label_hi,y
        sbc     move_source+1
        sta     tmp1+1
        bcc     adj_reloc_next
        ; diff < length means it is inside the block.
        lda     tmp1
        cmp     tmp2
        lda     tmp1+1
        sbc     tmp3
        bcs     adj_reloc_next
        ; label = destination + diff
        clc
        lda     move_dest
        adc     tmp1
        sta     mc_reloc_label_lo,y
        lda     move_dest+1
        adc     tmp1+1
        sta     mc_reloc_label_hi,y
adj_reloc_next:
        dey
        bpl     adj_reloc_loop
adj_reloc_done:
        rts

; Copy disjoint DATA/CSTRING bytes from the IR heap to the lower BSS buffer.
; Input: tmp2/tmp3 = length.
mc_copy_data:
        lda     tmp2
        ldx     tmp3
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
        beq     mc_cstr_scan_done
        bmi     mc_cstr_scan_next
        lda     mc_w_tok
        cmp     #TOK_CSTRING
        bne     mc_cstr_scan_next
        ; Copy [length][bytes] from the IR to the data buffer.
        ldy     #1
        lda     (mc_w_ptr),y
        sta     tmp2
        lda     #0
        sta     tmp3
        inc     tmp2
        bne     :+
        inc     tmp3
:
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

        ; Bounds: all output must stay below the heap scratch tables.  The
        ; destination above used the old length, so advance it now.
        clc
        lda     mc_data_len
        adc     tmp2
        sta     mc_data_len
        lda     mc_data_len+1
        adc     tmp3
        sta     mc_data_len+1
        lda     mc_data_len
        cmp     mc_out_max
        lda     mc_data_len+1
        sbc     mc_out_max+1
        bcs     mc_cstr_overflow
        jsr     mc_copy_data
mc_cstr_scan_next:
        jsr     mc_walk_next
        jmp     mc_cstr_scan
mc_cstr_scan_done:
        rts
mc_cstr_overflow:
        jmp     mc_err_too_large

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
