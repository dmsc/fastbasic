; Direct test for the target count in mc_convert_labels.

        .import         mc_convert_labels
        .import         mc_laddr_start
        .importzp       mc_ir_end, mc_ref_limit
        .import         __HEAP_RUN__
        .importzp       mem_end, prog_ptr, opos, label_count, tmp1
        .include        "mc-unit.inc"

; The label-address list sits high in the heap, above the IR, so the
; converted tables are copied downwards like in the real compiler.
list = __HEAP_RUN__ + $1000

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init

        ; One entry: a target for label 0 at IR offset 4.
        lda     #0
        sta     list
        lda     #128
        sta     list+1
        lda     #>__HEAP_RUN__
        sta     list+2
        lda     #<(__HEAP_RUN__ + 4)
        sta     list+3

        lda     #<list
        sta     mc_laddr_start
        lda     #>list
        sta     mc_laddr_start+1
        lda     #<(list + 4)
        sta     mem_end
        lda     #>(list + 4)
        sta     mem_end+1
        lda     #1
        sta     label_count

        lda     #<__HEAP_RUN__
        sta     prog_ptr
        lda     #>__HEAP_RUN__
        sta     prog_ptr+1
        lda     #4
        sta     opos

        jsr     mc_convert_labels
        bcc     convert_ok
        lda     #1
        sta     mc_test_id
        jmp     mc_test_fail
convert_ok:
        ; One target and no references: 255 - 1 = 254 slots for local labels.
        lda     mc_ref_limit+1
        bne     count_fail
        lda     mc_ref_limit
        cmp     #254
        beq     count_ok
count_fail:
        lda     #2
        sta     mc_test_id
        jmp     mc_test_fail
count_ok:
        jmp     mc_test_pass

; vi:syntax=asm_ca65
