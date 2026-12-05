; Direct tests for MC label-order sorting.

        .import         mc_sort_label_order, mc_order_offset
        .import         mc_target_base, mc_label_order_base, mc_label_order_count
        .importzp       tmp1, tmp2, tmp3
        .include        "mc-unit.inc"

        .segment "BSS"
test_targets:  .res    768
test_order:    .res    16
test_label_tmp:.res    1

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init
        lda     #<test_targets
        sta     mc_target_base
        lda     #>test_targets
        sta     mc_target_base+1
        lda     #<test_order
        sta     mc_label_order_base
        lda     #>test_order
        sta     mc_label_order_base+1

        lda     #$00
        sta     tmp2
        lda     #$02
        sta     tmp3
        lda     #200
        jsr     set_target
        lda     #$10
        sta     tmp2
        lda     #$00
        sta     tmp3
        lda     #3
        jsr     set_target
        lda     #$00
        sta     tmp2
        lda     #$02
        sta     tmp3
        lda     #255
        jsr     set_target
        lda     #$00
        sta     tmp2
        lda     #$01
        sta     tmp3
        lda     #128
        jsr     set_target
        lda     #$01
        sta     tmp2
        lda     #$00
        sta     tmp3
        lda     #1
        jsr     set_target
        lda     #$FF
        sta     tmp2
        lda     #$00
        sta     tmp3
        lda     #254
        jsr     set_target
        lda     #$10
        sta     tmp2
        lda     #$00
        sta     tmp3
        lda     #2
        jsr     set_target
        lda     #$01
        sta     tmp2
        lda     #$01
        sta     tmp3
        lda     #129
        jsr     set_target

        ; Verify target arithmetic directly, including labels above 127.
        lda     #1
        jsr     mc_order_offset
        cmp     #$00
        beq     sort_target1_high
        lda     #$40
        sta     mc_test_id
        jmp     mc_test_fail
sort_target1_high:
        cpx     #$01
        beq     sort_target1_ok
        lda     #$41
        sta     mc_test_id
        jmp     mc_test_fail
sort_target1_ok:
        lda     #129
        jsr     mc_order_offset
        cmp     #$01
        beq     sort_target129_high
        lda     #$42
        sta     mc_test_id
        jmp     mc_test_fail
sort_target129_high:
        cpx     #$01
        beq     sort_target129_ok
        lda     #$43
        sta     mc_test_id
        jmp     mc_test_fail
sort_target129_ok:
        lda     #255
        jsr     mc_order_offset
        cmp     #$02
        beq     sort_target255_high
        lda     #$44
        sta     mc_test_id
        jmp     mc_test_fail
sort_target255_high:
        cpx     #$00
        bne     sort_target255_fail
        jmp     sort_targets_ok
sort_target255_fail:
        lda     #$45
        sta     mc_test_id
        jmp     mc_test_fail
sort_targets_ok:

        lda     #200
        sta     test_order
        lda     #3
        sta     test_order+1
        lda     #255
        sta     test_order+2
        lda     #128
        sta     test_order+3
        lda     #1
        sta     test_order+4
        lda     #254
        sta     test_order+5
        lda     #2
        sta     test_order+6
        lda     #129
        sta     test_order+7
        lda     #8
        sta     mc_label_order_count
        jsr     mc_sort_label_order

        ldy     #0
sort_check_loop:
        lda     test_order,y
        cmp     expected_order,y
        beq     sort_check_next
        tya
        clc
        adc     #$20
        sta     mc_test_id
        jmp     mc_test_fail
sort_check_next:
        iny
        cpy     #8
        bne     sort_check_loop

        ; Empty and singleton lists must remain untouched.
        lda     #0
        sta     mc_label_order_count
        lda     #$5A
        sta     test_order
        jsr     mc_sort_label_order
        lda     test_order
        cmp     #$5A
        beq     sort_empty_ok
        lda     #$30
        sta     mc_test_id
        jmp     mc_test_fail
sort_empty_ok:
        lda     #1
        sta     mc_label_order_count
        lda     #200
        sta     test_order
        jsr     mc_sort_label_order
        lda     test_order
        cmp     #200
        beq     sort_single_ok
        lda     #$31
        sta     mc_test_id
        jmp     mc_test_fail
sort_single_ok:
        jmp     mc_test_pass

; A = label number, tmp2/tmp3 = target offset.  Fill its three-byte entry.
set_target:
        sta     test_label_tmp
        lda     #0
        sta     tmp1+1
        lda     test_label_tmp
        asl     a
        sta     tmp1
        lda     #0
        rol     tmp1+1
        clc
        lda     tmp1
        adc     test_label_tmp
        sta     tmp1
        lda     tmp1+1
        adc     #0
        sta     tmp1+1
        clc
        lda     #<test_targets
        adc     tmp1
        sta     tmp1
        lda     #>test_targets
        adc     tmp1+1
        sta     tmp1+1
        ldy     #0
        lda     tmp2
        sta     (tmp1),y
        iny
        lda     tmp3
        sta     (tmp1),y
        iny
        lda     #0
        sta     (tmp1),y
        rts

        .segment "DATA"
expected_order:
        .byte 1, 2, 3, 254, 128, 129, 255, 200

; vi:syntax=asm_ca65
