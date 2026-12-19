; Direct tests for the peephole span buffer limit.

        .import         mc_append_span
        .importzp       mc_m_span_start, mc_m_span_end
        .importzp       mc_sort_j
        .importzp       mc_m_new_len
        .import         mc_new_ir, __HEAP_RUN__
        .include        "mc-unit.inc"

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init
        ; mc_append_span continues into the replacement build loop; its
        ; zero-replacement sentinel makes build_done return with carry set.
        lda     #$FF
        sta     mc_sort_j

        ; Fill a 126-byte synthetic span in the IR heap.
        ldx     #0
fill_span:
        lda     #$A5
        sta     __HEAP_RUN__,x
        inx
        cpx     #126
        bne     fill_span

        lda     #0
        sta     mc_m_span_start
        sta     mc_m_span_start+1
        sta     mc_m_new_len
        lda     #126
        sta     mc_m_span_end
        lda     #0
        sta     mc_m_span_end+1
        lda     #$5A
        sta     mc_new_ir+125

        ; The old 128-byte check copied this span and then let callers write
        ; past mc_new_ir.  It must now fail before touching the buffer.
        lda     #1
        sta     mc_test_id
        jsr     mc_append_span
        bcs     span_limit_fail
        lda     mc_new_ir+125
        cmp     #$5A
        bne     span_limit_fail
        lda     mc_m_new_len
        bne     span_limit_fail

        ; A 31-byte span is the largest accepted prefix.
        lda     #31
        sta     mc_m_span_end
        lda     #2
        sta     mc_test_id
        jsr     mc_append_span
        bcc     span_limit_fail
        lda     mc_m_new_len
        cmp     #31
        bne     span_limit_fail

        jmp     mc_test_pass

span_limit_fail:
        jmp     mc_test_fail

; vi:syntax=asm_ca65
