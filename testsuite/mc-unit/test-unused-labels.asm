; Direct tests for unused-label removal and undefined-slot preservation.

        .import         mc_remove_unused_labels
        .import         mc_target_base, mc_ref_base, mc_ref_count
        .import         mc_label_order_base, mc_label_order_count
        .importzp       label_count
        .include        "mc-unit.inc"

        .segment "BSS"
test_targets:  .res    12
test_refs:     .res    3
test_order:    .res    4

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init

        ; Label 0: unused code, offset 0.
        lda     #0
        sta     test_targets
        sta     test_targets+1
        sta     test_targets+2
        ; Label 1: DATA label, offset 10.
        lda     #10
        sta     test_targets+3
        lda     #0
        sta     test_targets+4
        lda     #1
        sta     test_targets+5
        ; Label 2: undefined sentinel, offset 30.
        lda     #30
        sta     test_targets+6
        lda     #0
        sta     test_targets+7
        lda     #$FE
        sta     test_targets+8
        ; Label 3: referenced code label, offset 20, used bit initially set.
        lda     #20
        sta     test_targets+9
        lda     #0
        sta     test_targets+10
        lda     #$81
        sta     test_targets+11

        ; One reference to label 3.
        lda     #0
        sta     test_refs
        sta     test_refs+1
        lda     #3
        sta     test_refs+2

        lda     #<test_targets
        sta     mc_target_base
        lda     #>test_targets
        sta     mc_target_base+1
        lda     #<test_refs
        sta     mc_ref_base
        lda     #>test_refs
        sta     mc_ref_base+1
        lda     #<test_order
        sta     mc_label_order_base
        lda     #>test_order
        sta     mc_label_order_base+1
        lda     #4
        sta     label_count
        sta     mc_label_order_count
        lda     #1
        sta     mc_ref_count
        lda     #0
        sta     mc_ref_count+1

        jsr     mc_remove_unused_labels

        ; Kinds after cleanup: unused code -> FE, DATA -> 1,
        ; undefined -> FE, referenced code -> 1.
        lda     #$01
        sta     mc_test_id
        lda     test_targets+2
        cmp     #$FE
        bne     unused_fail
        lda     #$02
        sta     mc_test_id
        lda     test_targets+5
        cmp     #1
        bne     unused_fail
        lda     #$03
        sta     mc_test_id
        lda     test_targets+8
        cmp     #$FE
        bne     unused_fail
        lda     #$04
        sta     mc_test_id
        lda     test_targets+11
        cmp     #1
        bne     unused_fail

        ; Only DATA label 1 and referenced code label 3 remain in order.
        lda     #$05
        sta     mc_test_id
        lda     mc_label_order_count
        cmp     #2
        bne     unused_fail
        lda     test_order
        cmp     #1
        bne     unused_fail
        lda     test_order+1
        cmp     #3
        bne     unused_fail
        jmp     mc_test_pass

unused_fail:
        jmp     mc_test_fail

; vi:syntax=asm_ca65
