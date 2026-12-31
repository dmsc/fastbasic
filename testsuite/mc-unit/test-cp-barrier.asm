; Tests for constant-propagation barrier token classification.

        .import         mc_cp_is_barrier
        .include        "mc-walker.inc"
        .importzp       TOK_END, TOK_RET, TOK_CRET, TOK_CNRET
        .importzp       TOK_FOR, TOK_FOR_NEXT, TOK_FOR_EXIT
        .importzp       TOK_CNRET_Z, TOK_CRET_Z, TOK_CJUMP
        .importzp       TOK_NUM, TOK_VAR_STORE, TOK_COMP_0_BYTE
        .include        "mc-unit.inc"

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init

        lda     #$01
        sta     mc_test_id
        lda     #TOK_END
        jsr     expect_barrier
        lda     #$02
        sta     mc_test_id
        lda     #TOK_RET
        jsr     expect_barrier
        lda     #$03
        sta     mc_test_id
        lda     #TOK_CRET
        jsr     expect_barrier
        lda     #$04
        sta     mc_test_id
        lda     #TOK_CNRET
        jsr     expect_barrier
        lda     #$05
        sta     mc_test_id
        lda     #TOK_FOR
        jsr     expect_barrier
        lda     #$06
        sta     mc_test_id
        lda     #TOK_FOR_NEXT
        jsr     expect_barrier
        lda     #$07
        sta     mc_test_id
        lda     #TOK_FOR_EXIT
        jsr     expect_barrier
        lda     #$08
        sta     mc_test_id
        lda     #TOK_CNRET_Z
        jsr     expect_barrier
        lda     #$09
        sta     mc_test_id
        lda     #TOK_CRET_Z
        jsr     expect_barrier

        ; Tokens without label operands are not barriers.
        lda     #$10
        sta     mc_test_id
        lda     #TOK_NUM
        jsr     expect_not_barrier
        lda     #$11
        sta     mc_test_id
        lda     #TOK_VAR_STORE
        jsr     expect_not_barrier
        lda     #$12
        sta     mc_test_id
        lda     #TOK_COMP_0_BYTE
        jsr     expect_not_barrier

        ; The label-operand fallback still makes CJUMP a barrier.
        lda     #$13
        sta     mc_test_id
        lda     #TOK_CJUMP
        jsr     expect_barrier
        jmp     mc_test_pass

expect_barrier:
        sta     mc_w_tok
        jsr     mc_cp_is_barrier
        bcs     barrier_fail
        rts
expect_not_barrier:
        sta     mc_w_tok
        jsr     mc_cp_is_barrier
        bcc     barrier_fail
        rts
barrier_fail:
        jmp     mc_test_fail

; vi:syntax=asm_ca65
