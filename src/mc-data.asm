; mc-data.asm: extract DATA/CSTRING blocks and patch DATA addresses
; ------------------------------------------------------------------
;
; DATA and CSTRING blocks are copied out of the IR into the output buffer;
; the IR keeps code markers.  mc_patch_data resolves the recorded DATA address
; words once the final output layout is known.

.ifdef MC_WRITE_XEX
.include "mc-defs.inc"
.include "mc-walker.inc"

        .import         mc_num_reloc_labels
        .importzp       mc_data_len
        .import         mc_for_word0

        .importzp       TOK_DATA, TOK_CSTRING
        .import         bytecode_start
        .import         move_dwn
        .import         mc_err_too_large
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest

        .export         mc_extract_data, mc_patch_data, mc_extract_cstrings
        .export         mc_data_base
        .exportzp       mc_str_addr
        .importzp       mc_parser_zp
        .importzp       mc_ir_delta_pages
        .importzp       mc_out_max

; The DATA map count is live only from extraction through patching, after the
; label order has been sorted and before the next sort.  Reuse the sorter's
; scratch byte instead of reserving another BSS byte.
mc_data_map_count = mc_sort_i
; The patcher runs immediately after extraction and does not use the walker;
; the next mc_walk_first resets this offset.
mc_reloc_idx = mc_w_off

        .segment "MCZP_EXT2": zeropage
; Current CSTRING offset in the extracted data area; advanced in IR order.
mc_str_addr:    .res    2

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
        beq     mc_data_scan_done
        bmi     mc_data_scan_next
        lda     mc_w_tok
        cmp     #TOK_DATA
        bne     mc_data_scan_next
        ; Length at mc_w_ptr+1/+2.
        jsr     mc_for_word0
        stx     tmp2
        sta     tmp2+1
        ; Valid DATA lengths are below 256 pages; $FFxx is the code marker.
        cmp     #$FF
        beq     mc_data_scan_next
        ldx     mc_data_map_count
        cpx     #64
        bcs     mc_jmp_overflow
        ; Record the original source block start (relocation values use it)
        ; and its final output address.
        ; C is clear from the CPX #64 above.
        lda     mc_w_ptr
        adc     #3
        sta     move_source
        sta     mc_data_src_lo,x
        lda     mc_w_ptr+1
        adc     #0
        sta     move_source+1
        sec
        sbc     mc_ir_delta_pages
        sta     mc_data_src_hi,x
        clc
        lda     #<MC_FINAL_DATA
        adc     mc_data_len
        sta     mc_data_final_lo,x
        lda     #>MC_FINAL_DATA
        adc     mc_data_len+1
        sta     mc_data_final_hi,x

        ; Staging destination = CODE + mc_data_len.  The old length is no
        ; longer needed, so advance it before the copy.
        jsr     mc_data_dest_advance
        bcs     mc_jmp_overflow

        ; Move any DATA address words that live inside this block, then copy
        ; the block.
        jsr     mc_adjust_reloc_block
        inc     mc_data_map_count
mc_data_scan_next:
        jsr     mc_walk_next
        bne     mc_data_scan     ; END falls through to the shared return
mc_data_scan_done:
        rts

; Move relocation locations that point inside the current DATA block, then
; fall through to copy the block.
; Input: move_source/move_dest = block source/destination,
;        tmp2/tmp2+1 = block length.
mc_adjust_reloc_block:
        ldy     mc_num_reloc_labels
        beq     mc_copy_data
        dey
adj_reloc_loop:
        ; diff = label - source; a borrow means it is before the block.
        sec
        lda     mc_reloc_label_lo,y
        sbc     move_source
        tax                     ; diff low; the map index is dead here
        lda     mc_reloc_label_hi,y
        sbc     move_source+1
        sta     tmp1+1
        bcc     adj_reloc_next
        ; diff < length means it is inside the block.
        cpx     tmp2
        sbc     tmp2+1
        bcs     adj_reloc_next
        ; label = destination + diff; the failed compare left carry clear.
        txa
        adc     move_dest
        sta     mc_reloc_label_lo,y
        lda     move_dest+1
        adc     tmp1+1
        sta     mc_reloc_label_hi,y
adj_reloc_next:
        dey
        bpl     adj_reloc_loop

; Copy disjoint DATA/CSTRING bytes from the IR heap to the lower BSS buffer.
; Input: tmp2/tmp2+1 = length.
mc_copy_data:
        lda     tmp2
        ldx     tmp2+1
        jmp     move_dwn

mc_jmp_overflow:
        jmp     mc_err_too_large

; Return the staging base bytecode_start + mc_data_len in X (low) / A (high).
mc_data_base:
        clc
        lda     #<bytecode_start
        adc     mc_data_len
        tax
        lda     #>bytecode_start
        adc     mc_data_len+1
        rts

; Set move_dest to the staging address for the current mc_data_len, then
; advance mc_data_len by tmp2/tmp2+1.  Returns carry set when the new end reaches
; the output limit below the heap scratch tables.  The length is dead on
; overflow, so it is committed before the check.
mc_data_dest_advance:
        jsr     mc_data_base
        stx     move_dest
        sta     move_dest+1
        clc
        lda     mc_data_len
        adc     tmp2
        sta     mc_data_len
        tax                     ; new low; callers do not keep X
        lda     mc_data_len+1
        adc     tmp2+1
        sta     mc_data_len+1
        cpx     mc_out_max
        sbc     mc_out_max+1
        rts

; Copy CSTRING data in IR order after the DATA blocks.  Code generation sees
; the same order and advances mc_str_addr by one length byte plus characters.
mc_extract_cstrings:
        lda     mc_data_len
        sta     mc_parser_zp
        lda     mc_data_len+1
        sta     mc_parser_zp+1
        jsr     mc_walk_first
mc_cstr_scan:
        beq     mc_data_scan_done
        bmi     mc_cstr_scan_next
        lda     mc_w_tok
        cmp     #TOK_CSTRING
        bne     mc_cstr_scan_next
        ; Copy [length][bytes] from the IR to the data buffer.
        ldy     #1
        lda     (mc_w_ptr),y
        sta     tmp2
        inc     tmp2
        beq     :+
        dey
:       sty     tmp2+1
        ; C is set from the successful CMP #TOK_CSTRING above.
        lda     mc_w_ptr
        adc     #0
        sta     move_source
        lda     mc_w_ptr+1
        adc     #0
        sta     move_source+1

        ; Destination uses the old length.  Then advance it and check that all
        ; output stays below the heap scratch tables.
        jsr     mc_data_dest_advance
        bcs     mc_jmp_overflow
        jsr     mc_copy_data
mc_cstr_scan_next:
        jsr     mc_walk_next
        jmp     mc_cstr_scan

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
        ldy     #1
        lda     (tmp1),y
        sta     tmp3
        dey
        lda     (tmp1),y
        sta     tmp2
        ldx     mc_data_map_count
patch_find:
        dex
        bmi     patch_next
        sec
        lda     tmp2
        sbc     mc_data_src_lo,x
        sta     move_dest
        lda     tmp3
        sbc     mc_data_src_hi,x
        sta     move_dest+1
        bcc     patch_find
patch_found:
        clc
        lda     mc_data_final_lo,x
        adc     move_dest
        sta     (tmp1),y
        lda     mc_data_final_hi,x
        adc     move_dest+1
        iny
        sta     (tmp1),y
patch_next:
        inc     mc_reloc_idx
        bne     patch_loop
patch_done:
        rts

.endif
