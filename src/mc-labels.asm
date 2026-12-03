; mc-labels.asm: label conversion, target/reference tables, local labels
; ---------------------------------------------------------------------
;
; The parser records label targets and references as absolute addresses in a
; temporary list.  This module converts that list into compact target and
; reference tables, creates the local labels used by FOR/IF jumps, and rebuilds
; the label-order list used by the walker.

.include "mc-defs.inc"
.include "mc-state.inc"

        .import         __HEAP_RUN__
        .include        "atari.inc"
        .import         mc_sort_label_order
        .import         mc_walk_first, mc_walk_next
        .importzp       mc_w_tok, mc_w_ptr
        .import         mc_tok_class, mc_lay_label, mc_lay_size
        .importzp       label_count, var_count, prog_ptr, opos, mem_end
        .importzp       var_ptr, var_buf, label_buf, laddr_buf, bpos, bmax, linenum
        .importzp       TOK_DATA, TOK_CSTRING
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest
        .import         move_up, move_dwn

        .export         mc_convert_labels, mc_target_ptr_label
        .export         mc_rebuild_label_order, mc_add_local_labels
        .export         mc_reloc_copy

        .segment "MCGEN"

; Copy the 512-byte parse-time relocation list to the low scratch area and
; restore the memory top.
mc_reloc_copy:
        lda     #<MC_SCRATCH_BASE
        sta     move_dest
        lda     #>MC_SCRATCH_BASE
        sta     move_dest+1
        lda     mc_reloc_base
        sta     move_source
        lda     mc_reloc_base+1
        sta     move_source+1
        lda     #0
        ldx     #2
        jsr     move_dwn
        lda     mc_reloc_old_top
        sta     MEMTOP
        lda     mc_reloc_old_top+1
        sta     MEMTOP+1
        rts

;----------------------------------------------------------------------
; mc_convert_labels: turn the parser's label-address list into compact
; relative tables.
;
; The parser stores the final absolute address of every label target and
; every forward reference, relative to __HEAP_RUN__.  After parsing:
;   [__HEAP_RUN__, mc_ir_end)     IR, including the final TOK_END
;   [mc_ir_end, mc_tables_end)    labels and refs
;
; Targets are indexed by label number, 3 bytes each:
;   offset low, offset high, kind (0=code, 1=data)
; References are in patch-offset order, 3 bytes each:
;   patch offset low, patch offset high, target label number
;
; Returns carry set when the converted tables do not fit in memory.
;----------------------------------------------------------------------
mc_convert_labels:
.ifndef MC_WRITE_XEX
        lda     label_count
        sta     mc_global_labels
.endif
        ; IR end = prog_ptr + opos
        clc
        lda     prog_ptr
        adc     opos
        sta     mc_ir_end
        lda     prog_ptr+1
        adc     #0
        sta     mc_ir_end+1

        ; N = number of 4-byte entries in the label-address list.
        lda     mem_end
        sec
        sbc     mc_laddr_start
        sta     tmp1
        lda     mem_end+1
        sbc     mc_laddr_start+1
        sta     tmp1+1
        lsr     tmp1+1
        ror     tmp1
        lsr     tmp1+1
        ror     tmp1

        ; Reserve capacity for local labels created from the parser's
        ; absolute FOR/IF jump targets.  Label numbers are bytes, so use all
        ; slots remaining after the parser labels.
        lda     label_count
        eor     #$FF
        sta     mc_extra_labels
:       clc
        lda     label_count
        adc     mc_extra_labels
        sta     mc_label_limit

        ; target_bytes = label_limit * 3.  Failed syntax rules can leave
        ; extra label names behind, so slots without a target are kept but
        ; marked undefined.
        lda     mc_label_limit
        sta     tmp2
        lda     #0
        sta     tmp2+1
        asl     tmp2
        rol     tmp2+1
        lda     tmp2
        clc
        adc     mc_label_limit
        sta     mc_target_bytes
        lda     tmp2+1
        adc     #0
        sta     mc_target_bytes+1

        ; Count actual target entries (type 128).
        lda     mc_laddr_start
        sta     move_source
        lda     mc_laddr_start+1
        sta     move_source+1
        lda     #0
        sta     mc_patch
        sta     mc_patch+1
conv_count:
        lda     move_source
        cmp     mem_end
        lda     move_source+1
        sbc     mem_end+1
        bcs     conv_counted
        ldy     #1
        lda     (move_source),y
        cmp     #128
        bne     :+
        inc     mc_patch
        bne     :+
        inc     mc_patch+1
:       clc
        lda     move_source
        adc     #4
        sta     move_source
        bcc     conv_count
        inc     move_source+1
        jmp     conv_count

conv_counted:
        ; R = N - target entries
        lda     tmp1
        sec
        sbc     mc_patch
        sta     mc_ref_count
        lda     tmp1+1
        sbc     mc_patch+1
        sta     mc_ref_count+1
        bcc     conv_fail_jmp
        clc
        lda     mc_ref_count
        adc     mc_extra_labels
        sta     mc_ref_limit
        lda     mc_ref_count+1
        adc     #0
        sta     mc_ref_limit+1
        ; total = target_bytes + ref_limit * 3 + label_limit
        lda     mc_ref_limit
        sta     tmp2
        lda     mc_ref_limit+1
        sta     tmp2+1
        asl     tmp2
        rol     tmp2+1
        lda     tmp2
        clc
        adc     mc_ref_limit
        sta     tmp2
        lda     tmp2+1
        adc     mc_ref_limit+1
        sta     tmp2+1
        clc
        lda     mc_target_bytes
        adc     tmp2
        sta     mc_total_bytes
        lda     mc_target_bytes+1
        adc     tmp2+1
        sta     mc_total_bytes+1
        clc
        lda     mc_total_bytes
        adc     mc_label_limit
        sta     mc_total_bytes
        lda     mc_total_bytes+1
        adc     #0
        sta     mc_total_bytes+1

        ; Make sure the temporary output tables fit below MEMTOP.
        clc
        lda     mem_end
        adc     mc_total_bytes
        tay
        lda     mem_end+1
        adc     mc_total_bytes+1
        tax
        bcc     :+
        jmp     conv_fail
:       cpy     MEMTOP
        txa
        sbc     MEMTOP+1
        bcc     :+
conv_fail_jmp:
        jmp     conv_fail
:

        ; Output starts at the current end of parser memory.  mc_scan_target
        ; is conversion-only scratch; mc_target_base aliases the final IR end.
        lda     mem_end
        sta     mc_scan_target
        lda     mem_end+1
        sta     mc_scan_target+1
        clc
        lda     mc_scan_target
        adc     mc_target_bytes
        sta     mc_ref_base
        lda     mc_scan_target+1
        adc     mc_target_bytes+1
        sta     mc_ref_base+1
        lda     mc_ref_base
        sta     move_dest
        lda     mc_ref_base+1
        sta     move_dest+1
        ; The label-order list follows the reference table.

        ; Mark all target kind bytes as unset.
        lda     mc_scan_target
        sta     tmp2
        lda     mc_scan_target+1
        sta     tmp2+1
        ldx     mc_label_limit
        lda     #$FE
        ldy     #2
        sta     (tmp2),y
        lda     tmp2
        adc     #3
        sta     tmp2
        bcc     :+
        inc     tmp2+1
:       dex
        bne     :-

        ; Walk the label-address list.
        lda     mc_laddr_start
        sta     move_source
        lda     mc_laddr_start+1
        sta     move_source+1
conv_scan:
        lda     move_source
        cmp     mem_end
        lda     move_source+1
        sbc     mem_end+1
        bcc     :+
        jmp     conv_scanned
:
        ldy     #0
        lda     (move_source),y
        sta     tmp3            ; label number
        ldy     #1
        lda     (move_source),y
        cmp     #128
        beq     conv_target

        ; Reference: entry[2]=address high, entry[3]=address low.
        ldy     #3
        lda     (move_source),y
        sta     mc_patch
        dey
        lda     (move_source),y
        sec
        sbc     #>__HEAP_RUN__
        sta     mc_patch+1

        ; Store the label number directly in the IR operand.  The
        ; post-peephole pass rebuilds the patch table from this stream.
        lda     mc_patch
        sta     tmp2
        lda     mc_patch+1
        clc
        adc     #>__HEAP_RUN__
        sta     tmp2+1
        ldy     #0
        lda     tmp3
        sta     (tmp2),y
        iny
        lda     #0
        sta     (tmp2),y

        ldy     #0
        lda     mc_patch
        sta     (move_dest),y
        iny
        lda     mc_patch+1
        sta     (move_dest),y
        iny
        lda     tmp3
        sta     (move_dest),y

        clc
        lda     move_dest
        adc     #3
        sta     move_dest
        bcs     :+
        jmp     conv_next
:       inc     move_dest+1
        jmp     conv_next

conv_target:
        ; Target: entry[2]=address high, entry[3]=address low.
        ldy     #3
        lda     (move_source),y
        sta     mc_patch
        dey
        lda     (move_source),y
        sbc     #>__HEAP_RUN__
        sta     mc_patch+1

        ; target_ptr = target_base + label * 3
        lda     tmp3
        sta     tmp2
        lda     #0
        sta     tmp2+1
        asl     tmp2
        rol     tmp2+1
        lda     tmp2
        clc
        adc     tmp3
        sta     tmp2
        lda     tmp2+1
        adc     #0
        sta     tmp2+1
        clc
        lda     mc_scan_target
        adc     tmp2
        sta     tmp2
        lda     mc_scan_target+1
        adc     tmp2+1
        sta     tmp2+1

        ldy     #0
        lda     mc_patch
        sta     (tmp2),y
        iny
        lda     mc_patch+1
        sta     (tmp2),y
        iny
        lda     #$FF
        sta     (tmp2),y
conv_next:
        clc
        lda     move_source
        adc     #4
        sta     move_source
        bcs     :+
        jmp     conv_scan
:       inc     move_source+1
        jmp     conv_scan

conv_scanned:
        ; Fill target kinds from the label name table.  PROC labels have
        ; type 0; DATA/DLI labels store their array type via E_LABEL_SET_TYPE.
        lda     var_ptr
        sta     tmp2
        lda     var_ptr+1
        sta     tmp2+1
        ldx     #0
conv_kind_loop:
        cpx     label_count
        beq     conv_copy
        ldy     #0
conv_kind_name:
        lda     (tmp2),y
        bmi     conv_kind_type
        iny
        bne     conv_kind_name
        inc     tmp2+1
        jmp     conv_kind_name
conv_kind_type:
        iny
        lda     (tmp2),y
        cmp     #0
        beq     :+
        lda     #1
:       sta     mc_patch
        iny
        tya
        clc
        adc     tmp2
        sta     tmp2
        bcc     :+
        inc     tmp2+1
:
        ; target kind address = target_base + label * 3 + 2
        stx     tmp3
        lda     #0
        sta     tmp3+1
        asl     tmp3
        rol     tmp3+1
        txa
        clc
        adc     tmp3
        sta     tmp3
        lda     tmp3+1
        adc     #0
        sta     tmp3+1
        clc
        lda     tmp3
        adc     #2
        sta     tmp3
        lda     tmp3+1
        adc     #0
        sta     tmp3+1
        clc
        lda     mc_scan_target
        adc     tmp3
        sta     tmp3
        lda     mc_scan_target+1
        adc     tmp3+1
        sta     tmp3+1
        ldy     #0
        lda     (tmp3),y
        cmp     #$FE
        beq     :+
        lda     mc_patch
        sta     (tmp3),y
:       inx
        jmp     conv_kind_loop

conv_copy:
        ; Move the converted tables down over the now-unused name tables.
        ; The target table alone makes mc_total_bytes nonzero.
        lda     mem_end
        sta     move_source
        lda     mem_end+1
        sta     move_source+1
        lda     mc_ir_end
        sta     move_dest
        lda     mc_ir_end+1
        sta     move_dest+1
        lda     mc_total_bytes
        sta     tmp1
        lda     mc_total_bytes+1
        sta     tmp1+1
        ldy     #0
conv_copy_loop:
        lda     (move_source),y
        sta     (move_dest),y
        iny
        bne     :+
        inc     move_source+1
        inc     move_dest+1
:       lda     tmp1
        bne     :+
        dec     tmp1+1
:       dec     tmp1
        lda     tmp1
        ora     tmp1+1
        bne     conv_copy_loop

conv_copied:
        ; Final table locations.  mc_target_base already aliases mc_ir_end.
        clc
        lda     mc_ir_end
        adc     mc_target_bytes
        sta     mc_ref_base
        lda     mc_ir_end+1
        adc     mc_target_bytes+1
        sta     mc_ref_base+1
        clc
        lda     mc_ir_end
        adc     mc_total_bytes
        sta     mc_tables_end
        lda     mc_ir_end+1
        adc     mc_total_bytes+1
        sta     mc_tables_end+1
        sec
        lda     mc_tables_end
        sbc     mc_label_limit
        sta     mc_label_order_base
        lda     mc_tables_end+1
        sbc     #0
        sta     mc_label_order_base+1

        ; The parser memory now starts after the converted tables.
        lda     mc_tables_end
        sta     var_buf
        sta     label_buf
        sta     laddr_buf
        sta     mem_end
        lda     mc_tables_end+1
        sta     var_buf+1
        sta     label_buf+1
        sta     laddr_buf+1
        sta     mem_end+1
        lda     mc_ir_end
        sta     prog_ptr
        lda     mc_ir_end+1
        sta     prog_ptr+1
        lda     #0
        sta     opos
        clc
        rts

conv_fail:
        sec
        rts

;----------------------------------------------------------------------
; Helpers for local (parser-patched) control-flow labels.
;----------------------------------------------------------------------

; tmp1 = target table pointer for label X.
mc_target_ptr_label:
        stx     mc_scan_label
        lda     #0
        sta     tmp1+1
        txa
        asl
        rol     tmp1+1
        adc     mc_scan_label
        sta     tmp1
        lda     tmp1+1
        adc     #0
        sta     tmp1+1
        lda     mc_target_base
        adc     tmp1
        sta     tmp2
        lda     mc_target_base+1
        adc     tmp1+1
        sta     tmp2+1
        rts

; Advance tmp1 over the IR item at that offset.
mc_next_item:
        lda     tmp1
        sta     tmp3
        lda     tmp1+1
        clc
        adc     #>__HEAP_RUN__
        sta     tmp3+1
        ldy     #0
        lda     (tmp3),y
        cmp     #TOK_DATA
        beq     next_item_data
        cmp     #TOK_CSTRING
        beq     next_item_string
        tax
        ldy     mc_tok_class,x
        lda     mc_lay_size,y
        sta     tmp2
        lda     #0
        sta     tmp2+1
        jmp     next_item_add
next_item_data:
        ldy     #1
        lda     (tmp3),y
        sta     tmp2
        iny
        lda     (tmp3),y
        sta     tmp2+1
        cmp     #$FF
        bne     next_item_data_add
        lda     #3
        sta     tmp2
        lda     #0
        sta     tmp2+1
        jmp     next_item_add
next_item_data_add:
        lda     tmp2
        adc     #3
        sta     tmp2
        lda     tmp2+1
        adc     #0
        sta     tmp2+1
        jmp     next_item_add
next_item_string:
        ldy     #1
        lda     (tmp3),y
        adc     #1
        sta     tmp2
        lda     #0
        sta     tmp2+1
next_item_add:
        clc
        lda     tmp1
        adc     tmp2
        sta     tmp1
        lda     tmp1+1
        adc     tmp2+1
        sta     tmp1+1
        rts

; Search labels for a code target at mc_scan_target.
; Returns carry set and A = label number when found.
mc_find_target:
        ldx     #0
find_target_loop:
        cpx     label_count
        beq     find_target_no
        jsr     mc_target_ptr_label
        ldy     #0
        lda     (tmp2),y
        cmp     mc_scan_target
        bne     find_target_next
        iny
        lda     (tmp2),y
        cmp     mc_scan_target+1
        bne     find_target_next
        iny
        lda     (tmp2),y
        cmp     #0
        bne     find_target_next
        txa
        sec
        rts
find_target_next:
        inx
        jmp     find_target_loop
find_target_no:
        clc
        rts

; Rebuild the offset-sorted label order list from defined targets.
mc_rebuild_label_order:
        lda     #0
        sta     mc_label_order_count
        ldx     #0
rebuild_order_loop:
        cpx     label_count
        beq     rebuild_order_done
        jsr     mc_target_ptr_label
        ldy     #2
        lda     (tmp2),y
        cmp     #$FE
        beq     rebuild_order_next
        ldy     mc_label_order_count
        lda     mc_label_order_base
        sta     tmp1
        lda     mc_label_order_base+1
        sta     tmp1+1
        txa
        sta     (tmp1),y
        inc     mc_label_order_count
rebuild_order_next:
        inx
        jmp     rebuild_order_loop
rebuild_order_done:
        ; The walker consumes targets in offset order, so keep the order
        ; list sorted after every rebuild.  Label numbers themselves stay
        ; unchanged.
        jmp     mc_sort_label_order
.export mc_rebuild_label_order

; Convert parser-patched absolute control-flow targets into local label
; numbers, appending targets as needed.
mc_add_local_labels:
        lda     #0
        sta     tmp1
        sta     tmp1+1
        lda     mc_ir_end
        sta     mc_scan_end
        lda     mc_ir_end+1
        sec
        sbc     #>__HEAP_RUN__
        sta     mc_scan_end+1
add_local_loop:
        lda     tmp1
        cmp     mc_scan_end
        lda     tmp1+1
        sbc     mc_scan_end+1
        bcc     :+
        jmp     add_local_done
:
        lda     tmp1
        sta     mc_scan_off
        lda     tmp1+1
        sta     mc_scan_off+1

        lda     tmp1
        sta     tmp3
        lda     tmp1+1
        adc     #>__HEAP_RUN__
        sta     tmp3+1
        ldy     #0
        lda     (tmp3),y
        tax
        ldy     mc_tok_class,x
        lda     mc_lay_label,y
        cmp     #$FF
        beq     add_local_next

        ; patch offset = item offset + 1 + label operand offset
        sta     tmp2
        lda     #0
        sta     tmp2+1
        clc
        lda     tmp1
        adc     tmp2
        sta     mc_scan_patch
        lda     tmp1+1
        adc     tmp2+1
        sta     mc_scan_patch+1
        inc     mc_scan_patch
        bne     :+
        inc     mc_scan_patch+1
:
        lda     mc_scan_patch
        sta     tmp3
        lda     mc_scan_patch+1
        clc
        adc     #>__HEAP_RUN__
        sta     tmp3+1
        ldy     #0
        lda     (tmp3),y
        sta     mc_scan_target
        iny
        lda     (tmp3),y
        sta     mc_scan_target+1
        beq     add_local_next
        ; absolute target address -> IR offset
        lda     mc_scan_target+1
        sec
        sbc     #>__HEAP_RUN__
        sta     mc_scan_target+1

        jsr     mc_find_target
        bcs     add_local_store
        lda     label_count
        cmp     mc_label_limit
        bcs     add_local_overflow
        tax
        jsr     mc_target_ptr_label
        ldy     #0
        lda     mc_scan_target
        sta     (tmp2),y
        iny
        lda     mc_scan_target+1
        sta     (tmp2),y
        iny
        lda     #0
        sta     (tmp2),y
        lda     label_count
        inc     label_count
add_local_store:
        ; A = label number; tmp3 still points at the operand patch.
        sta     mc_scan_label
        ldy     #0
        lda     mc_scan_label
        sta     (tmp3),y
        iny
        lda     #0
        sta     (tmp3),y

add_local_next:
        lda     mc_scan_off
        sta     tmp1
        lda     mc_scan_off+1
        sta     tmp1+1
        jsr     mc_next_item
        jmp     add_local_loop
add_local_done:
        jsr     mc_rebuild_label_order
        clc
        rts
add_local_overflow:
        sec
        rts
.export mc_add_local_labels

