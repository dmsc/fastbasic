; Tests for the sorted FOR direct-store token set.

        .import         mc_for_is_store0
        .importzp       TOK_VAR_ADDR, TOK_VAR_SADDR, TOK_VAR_STORE
        .importzp       TOK_INCVAR, TOK_DECVAR, TOK_VAR_STORE_0, TOK_DIM
        .importzp       TOK_CALL, TOK_USR_CALL, TOK_ADD_VAR_STORE, TOK_SUB_VAR_STORE
        .include        "mc-unit.inc"

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init

        lda     #$01
        sta     mc_test_id
        lda     #TOK_VAR_ADDR
        jsr     mc_for_is_store0
        beq     :+
        jmp     token_fail
:
        lda     #$02
        sta     mc_test_id
        lda     #TOK_VAR_SADDR
        jsr     mc_for_is_store0
        beq     :+
        jmp     token_fail
:
        lda     #$03
        sta     mc_test_id
        lda     #TOK_VAR_STORE
        jsr     mc_for_is_store0
        beq     :+
        jmp     token_fail
:
        lda     #$04
        sta     mc_test_id
        lda     #TOK_INCVAR
        jsr     mc_for_is_store0
        beq     :+
        jmp     token_fail
:
        lda     #$05
        sta     mc_test_id
        lda     #TOK_DECVAR
        jsr     mc_for_is_store0
        beq     :+
        jmp     token_fail
:
        lda     #$06
        sta     mc_test_id
        lda     #TOK_VAR_STORE_0
        jsr     mc_for_is_store0
        beq     :+
        jmp     token_fail
:
        lda     #$07
        sta     mc_test_id
        lda     #TOK_DIM
        jsr     mc_for_is_store0
        beq     :+
        jmp     token_fail
:

        ; Nearby tokens and tokens handled by other paths must not match.
        lda     #$10
        sta     mc_test_id
        lda     #0
        jsr     mc_for_is_store0
        bne     :+
        jmp     token_fail
:
        lda     #$11
        sta     mc_test_id
        lda     #3
        jsr     mc_for_is_store0
        bne     :+
        jmp     token_fail
:
        lda     #$12
        sta     mc_test_id
        lda     #6
        jsr     mc_for_is_store0
        bne     :+
        jmp     token_fail
:
        lda     #$13
        sta     mc_test_id
        lda     #53
        jsr     mc_for_is_store0
        bne     :+
        jmp     token_fail
:
        lda     #$14
        sta     mc_test_id
        lda     #56
        jsr     mc_for_is_store0
        bne     :+
        jmp     token_fail
:
        lda     #$15
        sta     mc_test_id
        lda     #57
        jsr     mc_for_is_store0
        bne     :+
        jmp     token_fail
:
        lda     #$16
        sta     mc_test_id
        lda     #59
        jsr     mc_for_is_store0
        bne     :+
        jmp     token_fail
:
        lda     #$17
        sta     mc_test_id
        lda     #TOK_CALL
        jsr     mc_for_is_store0
        bne     :+
        jmp     token_fail
:
        lda     #$18
        sta     mc_test_id
        lda     #TOK_USR_CALL
        jsr     mc_for_is_store0
        bne     :+
        jmp     token_fail
:
        lda     #$19
        sta     mc_test_id
        lda     #TOK_ADD_VAR_STORE
        jsr     mc_for_is_store0
        bne     :+
        jmp     token_fail
:
        lda     #$1A
        sta     mc_test_id
        lda     #TOK_SUB_VAR_STORE
        jsr     mc_for_is_store0
        bne     :+
        jmp     token_fail
:
        lda     #$1B
        sta     mc_test_id
        lda     #159
        jsr     mc_for_is_store0
        bne     :+
        jmp     token_fail
:
        jmp     mc_test_pass

token_fail:
        jmp     mc_test_fail

; vi:syntax=asm_ca65
