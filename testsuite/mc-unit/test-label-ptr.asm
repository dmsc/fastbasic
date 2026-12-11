; Direct tests for MC label-target pointer arithmetic.

        .import         mc_label_target_ptr
        .importzp       mc_target_base
        .importzp       tmp1
        .include        "mc-unit.inc"

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init

        ; Base $12FC plus label 2's three-byte stride is $1302.  The low-byte
        ; addition must propagate carry into the high byte.
        lda     #$FC
        sta     mc_target_base
        lda     #$12
        sta     mc_target_base+1
        lda     #2
        jsr     mc_label_target_ptr
        lda     tmp1
        cmp     #$02
        beq     label2_high
        lda     #$01
        jmp     mc_test_fail
label2_high:
        lda     tmp1+1
        cmp     #$13
        beq     label2_ok
        lda     #$02
        jmp     mc_test_fail
label2_ok:

        ; Label 255 has stride $02FD; $F204 + $02FD = $F501.
        lda     #$04
        sta     mc_target_base
        lda     #$F2
        sta     mc_target_base+1
        lda     #255
        jsr     mc_label_target_ptr
        lda     tmp1
        cmp     #$01
        beq     label255_high
        lda     #$03
        jmp     mc_test_fail
label255_high:
        lda     tmp1+1
        cmp     #$F5
        beq     label255_ok
        lda     #$04
        jmp     mc_test_fail
label255_ok:
        jmp     mc_test_pass

; vi:syntax=asm_ca65
