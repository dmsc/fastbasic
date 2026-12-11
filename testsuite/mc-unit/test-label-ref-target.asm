; Verify that a forward reference does not overwrite an earlier target.

        .import         mc_convert_labels
        .import         mc_laddr_start
        .importzp       mc_ir_end
        .import         __HEAP_RUN__
        .importzp       mem_end, prog_ptr, opos, label_count, tmp1
        .include        "mc-unit.inc"

        .segment "BSS"
; Eight bytes for the label-address list, then space for the output tables.
test_area:      .res    1810

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init

        ; Fill the future target table with $AA.
        lda     #$AA
        ldx     #0
fill_area:
        sta     test_area+8,x
        sta     test_area+8+256,x
        sta     test_area+8+512,x
        sta     test_area+8+768,x
        sta     test_area+8+1024,x
        sta     test_area+8+1280,x
        sta     test_area+8+1536,x
        inx
        bne     fill_area

        ; Entry 0: target for label 0 at IR offset 0.
        lda     #0
        sta     test_area
        lda     #128
        sta     test_area+1
        lda     #>__HEAP_RUN__
        sta     test_area+2
        lda     #<__HEAP_RUN__
        sta     test_area+3

        ; Entry 1: forward reference to label 1 at IR operand HEAP+8.
        lda     #1
        sta     test_area+4
        lda     #0
        sta     test_area+5
        lda     #>(__HEAP_RUN__ + 8)
        sta     test_area+6
        lda     #<(__HEAP_RUN__ + 8)
        sta     test_area+7

        lda     #<test_area
        sta     mc_laddr_start
        lda     #>test_area
        sta     mc_laddr_start+1
        lda     #<(test_area + 8)
        sta     mem_end
        lda     #>(test_area + 8)
        sta     mem_end+1

        lda     #<__HEAP_RUN__
        sta     prog_ptr
        lda     #>__HEAP_RUN__
        sta     prog_ptr+1
        lda     #16
        sta     opos
        lda     #2
        sta     label_count

        jsr     mc_convert_labels
        bcc     convert_ok
        lda     #1
        sta     mc_test_id
        jmp     mc_test_fail
convert_ok:
        ; Target 0 must still be offset 0, kind 0.
        lda     mc_ir_end
        sta     tmp1
        lda     mc_ir_end+1
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        bne     target_fail
        iny
        lda     (tmp1),y
        bne     target_fail
        iny
        lda     (tmp1),y
        bne     target_fail
        jmp     mc_test_pass
target_fail:
        lda     #2
        sta     mc_test_id
        jmp     mc_test_fail

; vi:syntax=asm_ca65
