; Direct tests for DATA-marker backpatch pointer arithmetic.

        .import         mc_backpatch_data
        .importzp       prog_ptr, opos, tmp2
        .include        "mc-unit.inc"

        .segment "BSS"
test_buf:       .res    512
test_target_lo: .res    1
test_target_hi: .res    1
test_input_lo:  .res    1
test_input_hi:  .res    1

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init

        ; Saved operand $xxFD plus three reaches $xx+1:00, forcing carry
        ; through the high-byte ADC.  Seed a DATA length of eight there.
        lda     #>test_buf
        clc
        adc     #1
        sta     test_target_hi
        lda     #0
        sta     test_target_lo
        sta     prog_ptr
        lda     test_target_hi
        sta     prog_ptr+1
        lda     #10
        sta     opos
        lda     test_target_lo
        sta     tmp2
        lda     test_target_hi
        sta     tmp2+1
        ldy     #0
        lda     #8
        sta     (tmp2),y
        iny
        lda     #0
        sta     (tmp2),y
        lda     #$FD
        sta     test_input_lo
        lda     #>test_buf
        sta     test_input_hi
        lda     #$01
        sta     mc_test_id
        lda     test_input_lo
        ldx     test_input_hi
        jsr     mc_backpatch_data
        jsr     check_backpatch

        ; Saved operand $xx10 plus three does not carry.
        lda     #>test_buf
        sta     test_target_hi
        lda     #$13
        sta     test_target_lo
        sta     tmp2
        lda     test_target_hi
        sta     tmp2+1
        ldy     #0
        lda     #8
        sta     (tmp2),y
        iny
        lda     #0
        sta     (tmp2),y
        lda     #0
        sta     prog_ptr
        lda     test_target_hi
        sta     prog_ptr+1
        lda     #$1D
        sta     opos
        lda     #$10
        sta     test_input_lo
        lda     test_target_hi
        sta     test_input_hi
        lda     #$02
        sta     mc_test_id
        lda     test_input_lo
        ldx     test_input_hi
        jsr     mc_backpatch_data
        jsr     check_backpatch

        jmp     mc_test_pass

check_backpatch:
        cpx     test_input_hi
        bne     backpatch_fail
        cmp     test_input_lo
        bne     backpatch_fail
        lda     tmp2
        cmp     test_target_lo
        bne     backpatch_fail
        lda     tmp2+1
        cmp     test_target_hi
        bne     backpatch_fail
        ldy     #0
        lda     (tmp2),y
        cmp     #8
        bne     backpatch_fail
        iny
        lda     (tmp2),y
        bne     backpatch_fail
        rts

backpatch_fail:
        jmp     mc_test_fail

; vi:syntax=asm_ca65
