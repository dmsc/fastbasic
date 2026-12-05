; Direct tests for CSTRING item lengths that cross a 256-byte IR page.

        .import         mc_walk_first, mc_walk_next
        .import         mc_ir_end, mc_ir_page
        .import         mc_label_order_count
        .importzp       mc_w_tok, mc_w_off, mc_w_ir_len
        .importzp       TOK_CSTRING, TOK_END
        .import         __HEAP_RUN__
        .include        "mc-unit.inc"
        .include        "mc-walker.inc"

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init

        lda     #>__HEAP_RUN__
        sta     mc_ir_page
        lda     #0
        sta     mc_label_order_count

        ; Fill the maximum 255 character bytes once.  Both test items use
        ; this prefix; only their length and following END token differ.
        ldy     #0
        lda     #$AA
fill_chars:
        sta     __HEAP_RUN__+2,y
        iny
        cpy     #255
        bne     fill_chars

        ; Length 254 plus the token and length bytes occupies exactly 256.
        lda     #TOK_CSTRING
        sta     __HEAP_RUN__
        lda     #254
        sta     __HEAP_RUN__+1
        lda     #TOK_END
        sta     __HEAP_RUN__+256
        lda     #<(__HEAP_RUN__+257)
        sta     mc_ir_end
        lda     #>(__HEAP_RUN__+257)
        sta     mc_ir_end+1
        lda     #1
        sta     mc_test_id
        jsr     mc_walk_first
        jsr     check_cstring
        jsr     mc_walk_next
        lda     #0
        sta     test_expected_off
        lda     #1
        sta     test_expected_off+1
        jsr     check_end_token
        jsr     mc_walk_next
        jsr     check_walk_end

        ; Length 255 occupies 257 bytes and must retain the page carry.
        lda     #255
        sta     __HEAP_RUN__+1
        lda     #TOK_END
        sta     __HEAP_RUN__+257
        lda     #<(__HEAP_RUN__+258)
        sta     mc_ir_end
        lda     #>(__HEAP_RUN__+258)
        sta     mc_ir_end+1
        lda     #2
        sta     mc_test_id
        jsr     mc_walk_first
        jsr     check_cstring
        jsr     mc_walk_next
        lda     #1
        sta     test_expected_off
        lda     #1
        sta     test_expected_off+1
        jsr     check_end_token
        jsr     mc_walk_next
        jsr     check_walk_end

        jmp     mc_test_pass

check_cstring:
        cmp     #IR_TOKEN
        bne     walker_cstring_fail
        lda     mc_w_tok
        cmp     #TOK_CSTRING
        bne     walker_cstring_fail
        lda     mc_w_off
        bne     walker_cstring_fail
        lda     mc_w_off+1
        bne     walker_cstring_fail
        rts

check_end_token:
        cmp     #IR_TOKEN
        bne     walker_cstring_fail
        lda     mc_w_tok
        cmp     #TOK_END
        bne     walker_cstring_fail
        lda     mc_w_off
        cmp     test_expected_off
        bne     walker_cstring_fail
        lda     mc_w_off+1
        cmp     test_expected_off+1
        bne     walker_cstring_fail
        rts

check_walk_end:
        cmp     #IR_END
        bne     walker_cstring_fail
        lda     mc_w_off
        cmp     mc_w_ir_len
        bne     walker_cstring_fail
        lda     mc_w_off+1
        cmp     mc_w_ir_len+1
        bne     walker_cstring_fail
        rts

walker_cstring_fail:
        jmp     mc_test_fail

        .segment "BSS"
test_expected_off: .res 2

; vi:syntax=asm_ca65
