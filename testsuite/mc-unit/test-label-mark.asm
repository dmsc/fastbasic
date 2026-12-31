; Direct test for target-kind initialization in mc_convert_labels.

        .import         mc_convert_labels
        .import         mc_laddr_start
        .importzp       mc_ir_end
        .import         __HEAP_RUN__
        .importzp       mem_end, prog_ptr, opos, label_count, tmp1
        .include        "mc-unit.inc"

        .segment "BSS"
test_area:      .res    1800

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init

        ; Fill the future target table with a non-$FE pattern.
        lda     #$AA
        ldx     #0
fill_area:
        sta     test_area,x
        sta     test_area+256,x
        sta     test_area+512,x
        sta     test_area+768,x
        sta     test_area+1024,x
        sta     test_area+1280,x
        sta     test_area+1536,x
        inx
        bne     fill_area

        ; An empty label-address list with two labels models orphan labels,
        ; which the parser can leave behind after a failed syntax rule.
        lda     #<test_area
        sta     mc_laddr_start
        sta     mem_end
        lda     #>test_area
        sta     mc_laddr_start+1
        sta     mem_end+1

        lda     #<__HEAP_RUN__
        sta     prog_ptr
        lda     #>__HEAP_RUN__
        sta     prog_ptr+1
        lda     #4
        sta     opos
        lda     #2
        sta     label_count

        jsr     mc_convert_labels
        bcc     convert_ok
        lda     #1
        sta     mc_test_id
        jmp     mc_test_fail
convert_ok:
        ; Target kinds are at target_base + label * 3 + 2.
        lda     mc_ir_end
        sta     tmp1
        lda     mc_ir_end+1
        sta     tmp1+1
        ldy     #2
        lda     (tmp1),y
        cmp     #$FE
        beq     label0_ok
        lda     #2
        sta     mc_test_id
        jmp     mc_test_fail
label0_ok:
        clc
        lda     tmp1
        adc     #3
        sta     tmp1
        bcc     :+
        inc     tmp1+1
:       ldy     #2
        lda     (tmp1),y
        cmp     #$FE
        beq     mark_ok
        lda     #3
        sta     mc_test_id
        jmp     mc_test_fail
mark_ok:
        jmp     mc_test_pass

; vi:syntax=asm_ca65
