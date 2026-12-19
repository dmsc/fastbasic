; Direct tests for unused-label removal and undefined-slot preservation.

        .import         mc_remove_unused_labels
        .importzp       mc_target_base, mc_ref_base, mc_ref_count
        .importzp       mc_label_order_base, mc_label_order_count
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

        ; Label 0: unused label, offset 0.
        lda     #0
        sta     test_targets
        sta     test_targets+1
        sta     test_targets+2
        ; Label 1: another unused label, offset 10.
        lda     #10
        sta     test_targets+3
        lda     #0
        sta     test_targets+4
        sta     test_targets+5
        ; Label 2: undefined sentinel, offset 30.
        lda     #30
        sta     test_targets+6
        lda     #0
        sta     test_targets+7
        lda     #$FE
        sta     test_targets+8
        ; Label 3: referenced label, offset 20.  mc_rebuild_refs marks
        ; referenced targets in the original kind byte with bit 7.
        lda     #20
        sta     test_targets+9
        lda     #0
        sta     test_targets+10
        lda     #$80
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

        ; Kinds after cleanup: every unused or undefined slot is FE, and the
        ; referenced label is cleared back to 0.
        lda     #$01
        sta     mc_test_id
        lda     test_targets+2
        cmp     #$FE
        bne     unused_fail
        lda     #$02
        sta     mc_test_id
        lda     test_targets+5
        cmp     #$FE
        bne     unused_fail
        lda     #$03
        sta     mc_test_id
        lda     test_targets+8
        cmp     #$FE
        bne     unused_fail
        lda     #$04
        sta     mc_test_id
        lda     test_targets+11
        cmp     #0
        bne     unused_fail

        ; Only referenced label 3 remains in order.
        lda     #$05
        sta     mc_test_id
        lda     mc_label_order_count
        cmp     #1
        bne     unused_fail
        lda     test_order
        cmp     #3
        bne     unused_fail
        jmp     mc_test_pass

unused_fail:
        jmp     mc_test_fail

; vi:syntax=asm_ca65
