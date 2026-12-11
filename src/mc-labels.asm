; mc-labels.asm: label conversion, target/reference tables, local labels
; ---------------------------------------------------------------------
;
; The parser records label targets and references as absolute addresses in a
; temporary list.  This module converts that list into compact target and
; reference tables, creates the local labels used by FOR/IF jumps, and rebuilds
; the label-order list used by the walker.

.include "mc-defs.inc"
.include "mc-walker.inc"

        .import         mc_reloc_base, mc_reloc_old_top, mc_laddr_start
        .import         mc_global_labels
        .importzp       mc_ref_limit, mc_patch
        .importzp       mc_ir_end, mc_target_base, mc_ref_base
        .importzp       mc_label_order_base, mc_tables_end, mc_label_order_count

        .import         __HEAP_RUN__
        .include        "atari.inc"
        .import         mc_tok_class_get, mc_lay_label, mc_lay_size
        .import         mc_label_target_ptr
        .importzp       label_count, var_count, prog_ptr, opos, mem_end
        .importzp       var_buf, label_buf, laddr_buf, bpos, bmax, linenum
        .importzp       TOK_DATA, TOK_CSTRING
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest
        .import         move_up, move_dwn

        .export         mc_convert_labels, mc_target_ptr_label
        .export         mc_rebuild_label_order, mc_add_local_labels
        .export         mc_reloc_copy

        .segment "MCZP_EXT": zeropage
        .exportzp       mc_scan_target
mc_scan_target: .res    2

        .segment "MCZP_EXT2": zeropage
        .exportzp       mc_total_bytes
mc_total_bytes: .res    2

        .segment "MCGEN"

; Copy the 512-byte parse-time relocation list to the low scratch area and
; restore the memory top.
mc_reloc_copy:
        lda     #<mc_reloc_label_lo
        sta     move_dest
        lda     #>mc_reloc_label_lo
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
;   offset low, offset high, kind (0=defined, $FE=unused)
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
        lsr
        ror     tmp1
        lsr
        ror     tmp1
        tax

        ; Count actual target entries (type 128).
        lda     mc_laddr_start
        sta     move_source
        lda     mc_laddr_start+1
        sta     move_source+1
        bne     conv_count_cmp
conv_count:
        ldy     #1
        lda     (move_source),y
        bpl     conv_count_next
        lda     tmp1
        bne     :+
        dex
:       dec     tmp1
conv_count_next:
        clc
        lda     move_source
        adc     #4
        sta     move_source
        bcc     conv_count_cmp
        inc     move_source+1
conv_count_cmp:
        lda     move_source
        cmp     mem_end
        lda     move_source+1
        sbc     mem_end+1
        bcc     conv_count

conv_counted:
        ; tmp1/X = N - target entries

        ; Reserve capacity for local labels created from the parser's
        ; absolute FOR/IF jump targets.  Label numbers are bytes, so at most
        ; 255 labels fit.  Failed syntax rules can leave extra label names
        ; behind, so slots without a target are kept but marked undefined.
        clc
        lda     tmp1
        sbc     label_count
        sta     mc_ref_limit
        bcc     :+
        inx
:       stx     mc_ref_limit+1
        ; total = 256*3 + ref_limit * 3 + 255
        stx     tmp2+1
        asl
        rol     tmp2+1
        clc
        adc     mc_ref_limit
        sta     tmp2

        txa
        adc     tmp2+1
        clc
        ; 256*3 = 768, so only the high byte changes.
        adc     #>(256*3)
        tax
        clc
        lda     tmp2
        adc     #255
        sta     mc_total_bytes
        bcc     :+
        inx
:       stx     mc_total_bytes+1


        ; Make sure the temporary output tables fit below MEMTOP.
        clc
        lda     mem_end
        adc     mc_total_bytes
        tay
        txa     ; X = mc_total_bytes+1
        adc     mem_end+1
        bcs     conv_fail
        cpy     MEMTOP
        sbc     MEMTOP+1
        bcc     :+
conv_fail:
        sec
        rts
:

        ; Output starts at the current end of parser memory.  mc_scan_target
        ; is conversion-only scratch; mc_target_base aliases the final IR end.
        lda     mem_end
        sta     mc_scan_target
        sta     move_dest
        lda     mem_end+1
        sta     mc_scan_target+1
        sta     move_dest+1

        ; Clear all 256 target entries to $FE.  mem_set fills X*256 + tmp1
        ; bytes, so X=3 and tmp1=0 fill 768 bytes from mc_scan_target.
        ldy     #0
        ldx     #3
        lda     #$FE

:       sta     (move_dest),y
        iny
        bne     :-
        inc     move_dest+1
        dex
        bne     :-

        ; The label-order list follows the reference table.

        ; Walk the label-address list.
        lda     mc_laddr_start
        sta     move_source
        lda     mc_laddr_start+1
        sta     move_source+1
        jmp     conv_scan_end
conv_scan:
        ldy     #0
        lda     (move_source),y
        sta     tmp3            ; label number

        ; Reference/Target: entry[2]=address high, entry[3]=address low.
        ldy     #3
        lda     (move_source),y
        sta     mc_patch
        dey
        lda     (move_source),y
        sec
        sbc     #>__HEAP_RUN__
        sta     mc_patch+1

        dey
        lda     (move_source),y
        bmi     conv_target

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

        tya
        iny
        sta     (tmp2),y

        dey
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
        bcc     conv_next
        inc     move_dest+1
        bcs     conv_next

conv_target:
        ; target_ptr = target_base + label * 3
        lda     #0
        sta     tmp2+1
        lda     tmp3

        asl
        rol     tmp2+1
        clc
        adc     tmp3
        tax

        lda     tmp2+1
        adc     #0
        sta     tmp2+1
        ;clc
        txa
        adc     mc_scan_target
        sta     tmp2
        lda     tmp2+1
        adc     mc_scan_target+1
        sta     tmp2+1

        ldy     #0
        lda     mc_patch
        sta     (tmp2),y
        iny
        lda     mc_patch+1
        sta     (tmp2),y
        iny
        ; Kind 0 marks a defined target.
        lda     #0
        sta     (tmp2),y
conv_next:
        clc
        lda     move_source
        adc     #4
        sta     move_source
        bcc     conv_scan_end
        inc     move_source+1

conv_scan_end:
        lda     move_source
        cmp     mem_end
        lda     move_source+1
        sbc     mem_end+1
        bcs     :+
        jmp     conv_scan
:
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

        ; Move the table block down; move_up copies forward, which is safe
        ; when the destination is below the source.
        lda     mc_total_bytes
        ldx     mc_total_bytes+1
        jsr     move_up

        ; Final table locations.  mc_target_base already aliases mc_ir_end.
        clc
        lda     mc_ir_end
        ; 256*3 = 768, so only the high byte changes.
        sta     mc_ref_base
        lda     mc_ir_end+1
        adc     #>(256*3)
        sta     mc_ref_base+1
        ; Carry is clear after the high-byte add above (the IR is below MEMTOP).
        lda     mc_ir_end
        adc     mc_total_bytes
        sta     mc_tables_end
        lda     mc_ir_end+1
        adc     mc_total_bytes+1
        sta     mc_tables_end+1
        ; The table fits below MEMTOP, so carry is still clear; SBC #254
        ; subtracts 255.
        lda     mc_tables_end
        sbc     #254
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

;----------------------------------------------------------------------
; Helpers for local (parser-patched) control-flow labels.
;----------------------------------------------------------------------

; tmp2 = target table pointer for label X.  The shared helper uses tmp1,
; but callers of this wrapper keep an operand pointer there, so preserve it.
mc_target_ptr_label:
        lda     tmp1
        pha
        lda     tmp1+1
        pha
        txa
        jsr     mc_label_target_ptr
        lda     tmp1
        sta     tmp2
        lda     tmp1+1
        sta     tmp2+1
        pla
        sta     tmp1+1
        pla
        sta     tmp1
        rts

; Advance tmp3 over the IR item at that address.
mc_next_item:
        ldy     #0
        lda     (tmp3),y
        cmp     #TOK_DATA
        beq     next_item_data
        cmp     #TOK_CSTRING
        beq     next_item_string
        tax
        jsr     mc_tok_class_get
        lda     mc_lay_size,y
        sta     tmp2
        lda     #0
        sta     tmp2+1
        jmp     next_item_add
next_item_data:
        iny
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
        beq     next_item_add
next_item_data_add:
        lda     tmp2
        adc     #3
        sta     tmp2
        lda     tmp2+1
        adc     #0
        bcc     next_item_add
next_item_string:
        iny
        lda     (tmp3),y
        adc     #1
        sta     tmp2
        lda     #0
next_item_add:
        sta     tmp2+1
        clc
        lda     tmp3
        adc     tmp2
        sta     tmp3
        lda     tmp3+1
        adc     tmp2+1
        sta     tmp3+1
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
        bne     find_target_loop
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

add_local_done:
        jsr     mc_rebuild_label_order
        clc
        rts

; Convert parser-patched absolute control-flow targets into local label
; numbers, appending targets as needed.
mc_add_local_labels:
        lda     #<__HEAP_RUN__
        sta     tmp3
        lda     #>__HEAP_RUN__
        sta     tmp3+1
add_local_loop:
        lda     tmp3
        cmp     mc_ir_end
        lda     tmp3+1
        sbc     mc_ir_end+1
        bcs     add_local_done
        ldy     #0
        lda     (tmp3),y
        tax
        jsr     mc_tok_class_get
        lda     mc_lay_label,y
        cmp     #$FF
        beq     add_local_next

        ; patch address = item address + 1 + label operand offset.
        ; tmp3 stays the item pointer; the helpers below may clobber
        ; tmp2 but preserve tmp3, and tmp1 keeps the absolute operand
        ; address across them.
        sta     tmp2
        clc
        adc     tmp3
        sta     tmp1
        lda     #0
        adc     tmp3+1
        sta     tmp1+1
        inc     tmp1
        bne     :+
        inc     tmp1+1
:
        ldy     #0
        lda     (tmp1),y
        sta     mc_scan_target
        iny
        lda     (tmp1),y
        beq     add_local_next
        ; absolute target address -> IR offset
        sec
        sbc     #>__HEAP_RUN__
        sta     mc_scan_target+1

        jsr     mc_find_target
        bcs     add_local_store
        ldx     label_count
        inc     label_count
        beq     add_local_overflow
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
        txa
add_local_store:
        ; A = label number; tmp1 points at the operand.
        ldy     #0
        sta     (tmp1),y
        tya
        iny
        sta     (tmp1),y

add_local_next:
        jsr     mc_next_item
        bcc     add_local_loop
add_local_overflow:
        sec
        rts
.export mc_add_local_labels
