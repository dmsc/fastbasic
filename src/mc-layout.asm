; mc-layout.asm: place the IR and tables in memory
; -------------------------------------------------
;
; The IR starts page-aligned.  It is moved to the top for DATA extraction,
; then just after the extracted DATA for the passes, and finally back to the
; top for CSTRING extraction and code generation.

.ifdef MC_WRITE_XEX
.include "mc-defs.inc"
.include "mc-state.inc"

        .import         __HEAP_RUN__
        .include        "atari.inc"
        .import         move_up, move_dwn
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest

        .export         mc_move_ir_to_top, mc_move_ir_to_data_end
        .export         mc_move_ir_to_top_final

        .segment "MCGEN"

; Move the IR and retained tables to a page-aligned top of RAM.  The space
; between CODE and the moved IR becomes the DATA/CSTRING/code output buffer.
; The two pages below the IR hold the label code-offset table.
mc_move_ir_to_top:
        lda     mc_tables_end
        sta     mc_data_copy_len
        sec
        lda     mc_tables_end+1
        sbc     #>__HEAP_RUN__
        sta     mc_data_copy_len+1
        sec
        lda     MEMTOP
        sbc     mc_data_copy_len
        lda     MEMTOP+1
        sbc     mc_data_copy_len+1
        sta     mc_ir_page
        bcc     mc_ir_fail
        cmp     #>(__HEAP_RUN__ + 1)
        bcc     mc_ir_fail
        jsr     mc_setup_scratch
        bcs     mc_ir_fail
        jmp     mc_ir_ready
mc_ir_fail:
        jmp     mc_ir_no_room
mc_ir_ready:

        lda     #<__HEAP_RUN__
        sta     move_source
        lda     #>__HEAP_RUN__
        sta     move_source+1
        lda     #0
        sta     move_dest
        lda     mc_ir_page
        sta     move_dest+1
        lda     mc_data_copy_len
        ldx     mc_data_copy_len+1
        jsr     move_up

        lda     mc_ir_page
        sec
        sbc     #>__HEAP_RUN__
        sta     mc_ir_delta_pages
        sta     tmp1
        ; Relocation locations move with the IR; delta is page aligned.
        ldy     #0
adj_ir_reloc_loop:
        cpy     mc_num_reloc_labels
        beq     adj_ir_reloc_done
        clc
        lda     mc_reloc_label_hi,y
        adc     tmp1
        sta     mc_reloc_label_hi,y
        iny
        bne     adj_ir_reloc_loop
adj_ir_reloc_done:
        clc
        lda     mc_ir_end+1
        adc     tmp1
        sta     mc_ir_end+1
        ; mc_target_base aliases mc_ir_end, so it is adjusted above.
        clc
        lda     mc_ref_base+1
        adc     tmp1
        sta     mc_ref_base+1
        clc
        lda     mc_label_order_base+1
        adc     tmp1
        sta     mc_label_order_base+1
        clc
        lda     mc_tables_end+1
        adc     tmp1
        sta     mc_tables_end+1
        clc
        rts

; Configure the label scratch below the current IR page and the maximum
; DATA/CSTRING offset.  The code buffer ends where the label table starts.
; The fix list is no longer used: pass 1 emits placeholder operands and pass 2
; resolves labels directly from the offsets collected by pass 1.
; Returns carry set when the scratch overlaps CODE.
mc_setup_scratch:
        lda     mc_ir_page
        sec
        sbc     #>MC_LABEL_SIZE
        cmp     #>bytecode_start
        bcc     mc_setup_fail
        beq     mc_setup_fail
        sta     mc_label_code+1
        sta     mc_code_end+1
        lda     #0
        sta     mc_label_code
        sta     mc_code_end
        sec
        lda     #0
        sbc     #<bytecode_start
        sta     mc_out_max
        lda     mc_label_code+1
        sbc     #>bytecode_start
        sta     mc_out_max+1
        clc
        rts
mc_setup_fail:
        sec
        rts

; Move the IR and tables to page A.  Only page-aligned high bytes change.
; The relocation list is already consumed by P2, so it is not adjusted.
mc_move_ir_to_page:
        sta     mc_ir_delta_pages
        cmp     mc_ir_page
        beq     move_page_done
        bcc     move_page_down

        lda     mc_tables_end
        sta     mc_data_copy_len
        sec
        lda     mc_tables_end+1
        sbc     mc_ir_page
        sta     mc_data_copy_len+1
        lda     #0
        sta     move_source
        lda     mc_ir_page
        sta     move_source+1
        lda     #0
        sta     move_dest
        lda     mc_ir_delta_pages
        sta     move_dest+1
        lda     mc_data_copy_len
        ldx     mc_data_copy_len+1
        jsr     move_up
        lda     mc_ir_delta_pages
        sec
        sbc     mc_ir_page
        sta     tmp1
        ldy     #6
move_page_up_loop:
        lda     mc_ir_end+1,y
        clc
        adc     tmp1
        sta     mc_ir_end+1,y
        dey
        dey
        bpl     move_page_up_loop
        lda     mc_ir_delta_pages
        sta     mc_ir_page
move_page_done:
        clc
        rts

move_page_down:
        lda     mc_tables_end
        sta     mc_data_copy_len
        sec
        lda     mc_tables_end+1
        sbc     mc_ir_page
        sta     mc_data_copy_len+1
        lda     #0
        sta     move_source
        lda     mc_ir_page
        sta     move_source+1
        lda     #0
        sta     move_dest
        lda     mc_ir_delta_pages
        sta     move_dest+1
        lda     mc_data_copy_len
        ldx     mc_data_copy_len+1
        jsr     move_dwn
        lda     mc_ir_page
        sec
        sbc     mc_ir_delta_pages
        sta     tmp1
        ldy     #6
move_page_down_loop:
        lda     mc_ir_end+1,y
        sec
        sbc     tmp1
        sta     mc_ir_end+1,y
        dey
        dey
        bpl     move_page_down_loop
        lda     mc_ir_delta_pages
        sta     mc_ir_page
        clc
        rts

; Move the IR to the first page after the already extracted DATA.  This keeps
; the IR above the DATA even for large blocks and leaves all remaining memory
; above it free for peephole growth.  The compiler's CODE segment below is
; dead by now, so the IR can use that space.
mc_move_ir_to_data_end:
        clc
        lda     #<bytecode_start
        adc     mc_data_len
        sta     tmp1
        lda     #>bytecode_start
        adc     mc_data_len+1
        sta     tmp2
        lda     tmp1
        beq     :+
        inc     tmp2
:
        ; Reject a block that would reach or exceed MEMTOP.
        lda     mc_tables_end
        sta     mc_data_copy_len
        sec
        lda     mc_tables_end+1
        sbc     mc_ir_page
        sta     mc_data_copy_len+1
        lda     tmp2
        clc
        adc     mc_data_copy_len+1
        bcs     mc_data_end_fail
        cmp     MEMTOP+1
        bcs     mc_data_end_fail
        lda     tmp2
        jsr     mc_move_ir_to_page
        clc
        rts
mc_data_end_fail:
        sec
        rts

; Move the IR and tables to the real top of RAM and re-create the scratch
; layout used by CSTRING extraction and code generation.
mc_move_ir_to_top_final:
        lda     mc_tables_end
        sta     mc_data_copy_len
        sec
        lda     mc_tables_end+1
        sbc     mc_ir_page
        sta     mc_data_copy_len+1
        sec
        lda     MEMTOP
        sbc     mc_data_copy_len
        lda     MEMTOP+1
        sbc     mc_data_copy_len+1
        bcc     mc_top_final_fail
        jsr     mc_move_ir_to_page
        jsr     mc_setup_scratch
        bcc     mc_top_final_ok
mc_top_final_fail:
        sec
        rts
mc_top_final_ok:
        clc
        rts

mc_ir_no_room:
        sec
        rts

.endif
