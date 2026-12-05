; Direct tests for the MC IR walker.

        .import         mc_walk_first, mc_walk_next, mc_walk_seek
        .import         mc_ir_end, mc_target_base
        .import         mc_ir_page
        .import         mc_label_order_base, mc_label_order_count
        .importzp       mc_w_tok, mc_w_label, mc_w_off, mc_w_ir_len
        .importzp       TOK_NUM, TOK_0, TOK_CSTRING, TOK_DATA, TOK_END
        .import         __HEAP_RUN__
        .include        "mc-unit.inc"
        .include        "mc-walker.inc"

        .segment "BSS"
test_expected_tok: .res    1
test_expected_off: .res    2
test_expected_val: .res    1

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init

        ; Synthetic IR:
        ; 0: NUM $1234
        ; 3: 0
        ; 4: CSTRING "AB"
        ; 8: DATA 2, $AA, $BB
        ; 13: END
        lda     #TOK_NUM
        sta     __HEAP_RUN__
        lda     #$34
        sta     __HEAP_RUN__+1
        lda     #$12
        sta     __HEAP_RUN__+2
        lda     #TOK_0
        sta     __HEAP_RUN__+3
        lda     #TOK_CSTRING
        sta     __HEAP_RUN__+4
        lda     #2
        sta     __HEAP_RUN__+5
        lda     #'A'
        sta     __HEAP_RUN__+6
        lda     #'B'
        sta     __HEAP_RUN__+7
        lda     #TOK_DATA
        sta     __HEAP_RUN__+8
        lda     #2
        sta     __HEAP_RUN__+9
        lda     #0
        sta     __HEAP_RUN__+10
        lda     #$AA
        sta     __HEAP_RUN__+11
        lda     #$BB
        sta     __HEAP_RUN__+12
        lda     #TOK_END
        sta     __HEAP_RUN__+13

        clc
        lda     #<__HEAP_RUN__
        adc     #14
        sta     mc_ir_end
        lda     #>__HEAP_RUN__
        adc     #0
        sta     mc_ir_end+1

        ; Targets start at mc_ir_end; the order list follows 13 three-byte
        ; target entries at heap offset 62.
        clc
        lda     mc_ir_end
        adc     #48
        sta     mc_label_order_base
        lda     mc_ir_end+1
        adc     #0
        sta     mc_label_order_base+1
        lda     #3
        sta     mc_label_order_count

        ; Label 12 is stale at offset 2, inside NUM.  Labels 10 and 11 are
        ; at offsets 3 and 8.  Their entries begin at heap offsets 50, 44,
        ; and 47 respectively.
        lda     #2
        sta     __HEAP_RUN__+50
        lda     #0
        sta     __HEAP_RUN__+51
        sta     __HEAP_RUN__+52
        lda     #3
        sta     __HEAP_RUN__+44
        lda     #0
        sta     __HEAP_RUN__+45
        sta     __HEAP_RUN__+46
        lda     #8
        sta     __HEAP_RUN__+47
        lda     #0
        sta     __HEAP_RUN__+48
        sta     __HEAP_RUN__+49
        lda     #12
        sta     __HEAP_RUN__+62
        lda     #10
        sta     __HEAP_RUN__+63
        lda     #11
        sta     __HEAP_RUN__+64

        lda     #>__HEAP_RUN__
        sta     mc_ir_page
        lda     #$01
        sta     mc_test_id
        jsr     mc_walk_first
        sta     mc_test_actual
        lda     #TOK_NUM
        sta     test_expected_tok
        lda     #0
        sta     test_expected_off
        lda     #0
        sta     test_expected_off+1
        jsr     expect_token

        lda     #$02
        sta     mc_test_id
        jsr     mc_walk_next
        sta     mc_test_actual
        lda     #10
        sta     test_expected_val
        lda     #3
        sta     test_expected_off
        lda     #0
        sta     test_expected_off+1
        jsr     expect_label

        lda     #$03
        sta     mc_test_id
        jsr     mc_walk_next
        sta     mc_test_actual
        lda     #TOK_0
        sta     test_expected_tok
        jsr     expect_token

        lda     #$04
        sta     mc_test_id
        jsr     mc_walk_next
        sta     mc_test_actual
        lda     #TOK_CSTRING
        sta     test_expected_tok
        lda     #4
        sta     test_expected_off
        lda     #0
        sta     test_expected_off+1
        jsr     expect_token

        lda     #$05
        sta     mc_test_id
        jsr     mc_walk_next
        sta     mc_test_actual
        lda     #11
        sta     test_expected_val
        lda     #8
        sta     test_expected_off
        lda     #0
        sta     test_expected_off+1
        jsr     expect_label

        lda     #$06
        sta     mc_test_id
        jsr     mc_walk_next
        sta     mc_test_actual
        lda     #TOK_DATA
        sta     test_expected_tok
        jsr     expect_token

        lda     #$07
        sta     mc_test_id
        jsr     mc_walk_next
        sta     mc_test_actual
        lda     #TOK_END
        sta     test_expected_tok
        lda     #13
        sta     test_expected_off
        lda     #0
        sta     test_expected_off+1
        jsr     expect_token

        lda     #$08
        sta     mc_test_id
        jsr     mc_walk_next
        sta     mc_test_actual
        jsr     expect_end

        ; Seek to a label, then to a token after stale labels.
        lda     #$09
        sta     mc_test_id
        lda     #3
        ldx     #0
        jsr     mc_walk_seek
        sta     mc_test_actual
        lda     #10
        sta     test_expected_val
        lda     #3
        sta     test_expected_off
        lda     #0
        sta     test_expected_off+1
        jsr     expect_label

        lda     #$0A
        sta     mc_test_id
        jsr     mc_walk_next
        sta     mc_test_actual
        lda     #TOK_0
        sta     test_expected_tok
        jsr     expect_token

        lda     #$0B
        sta     mc_test_id
        lda     #4
        ldx     #0
        jsr     mc_walk_seek
        sta     mc_test_actual
        lda     #TOK_CSTRING
        sta     test_expected_tok
        lda     #4
        sta     test_expected_off
        lda     #0
        sta     test_expected_off+1
        jsr     expect_token

        lda     #$0C
        sta     mc_test_id
        lda     #14
        ldx     #0
        jsr     mc_walk_seek
        sta     mc_test_actual
        jsr     expect_end

        ; Every entry point returns the item kind in A with live flags:
        ; Z=1 for END, N=1 for LABEL, and both clear for TOKEN.
        jsr     mc_walk_first
        beq     walker_fail
        bmi     walker_fail

        jsr     mc_walk_next
        beq     walker_fail
        bpl     walker_fail

        jsr     mc_walk_next
        beq     walker_fail
        bmi     walker_fail

        lda     #3
        ldx     #0
        jsr     mc_walk_seek
        beq     walker_fail
        bpl     walker_fail

        jsr     mc_walk_next
        beq     walker_fail
        bmi     walker_fail

        lda     #14
        ldx     #0
        jsr     mc_walk_seek
        bne     walker_fail
        bmi     walker_fail

        jmp     mc_test_pass

; Check the saved item, token, and offset.
expect_token:
        lda     mc_test_actual
        cmp     #IR_TOKEN
        bne     walker_fail
        lda     mc_w_tok
        cmp     test_expected_tok
        bne     walker_fail
        lda     mc_w_off
        cmp     test_expected_off
        bne     walker_fail
        lda     mc_w_off+1
        cmp     test_expected_off+1
        bne     walker_fail
        rts

; Check the saved item, label, and offset.
expect_label:
        lda     mc_test_actual
        cmp     #IR_LABEL
        bne     walker_fail
        lda     mc_w_label
        cmp     test_expected_val
        bne     walker_fail
        lda     mc_w_off
        cmp     test_expected_off
        bne     walker_fail
        lda     mc_w_off+1
        cmp     test_expected_off+1
        bne     walker_fail
        rts

expect_end:
        lda     mc_test_actual
        cmp     #IR_END
        bne     walker_fail
        lda     mc_w_off
        cmp     mc_w_ir_len
        bne     walker_fail
        lda     mc_w_off+1
        cmp     mc_w_ir_len+1
        bne     walker_fail
        rts

walker_fail:
        jmp     mc_test_fail

; vi:syntax=asm_ca65
