; Direct test for local-label table overflow in mc_add_local_labels.

        .import         mc_add_local_labels
        .importzp       mc_ir_end
        .import         __HEAP_RUN__
        .importzp       label_count, TOK_JUMP
        .include        "mc-unit.inc"

; mc_target_base aliases mc_ir_end: the target table starts after the IR.
test_targets = __HEAP_RUN__ + 3

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init

        ; One TOK_JUMP item with an absolute target word.
        lda     #TOK_JUMP
        sta     __HEAP_RUN__
        lda     #1
        sta     __HEAP_RUN__+1
        lda     #>__HEAP_RUN__
        sta     __HEAP_RUN__+2

        ; The target table follows the IR.
        lda     #<test_targets
        sta     mc_ir_end
        lda     #>test_targets
        sta     mc_ir_end+1

        ; Fill every target entry with $FE so no existing target matches.
        lda     #$FE
        ldx     #0
fill_targets:
        sta     test_targets,x
        sta     test_targets+256,x
        sta     test_targets+512,x
        inx
        bne     fill_targets

        ; The table is full, so appending a local label must wrap label_count
        ; and return with carry set.
        lda     #255
        sta     label_count

        jsr     mc_add_local_labels
        bcs     carry_set
        lda     #1
        sta     mc_test_id
        jmp     mc_test_fail
carry_set:
        lda     label_count
        beq     overflow_ok
        lda     #2
        sta     mc_test_id
        jmp     mc_test_fail
overflow_ok:
        jmp     mc_test_pass

; vi:syntax=asm_ca65
