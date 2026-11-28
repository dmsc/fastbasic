; Shared helpers for MC compiler unit tests.

.ifndef MC_UNIT_INC
MC_UNIT_INC = 1

        .import         putc
        .import         mc_report_hex8, mc_report_hex16
        .importzp       IOCHN
        .include        "atari.inc"

        .segment "BSS"
mc_test_id:     .res    1
mc_test_actual: .res    2
mc_test_expected: .res  2

        .segment "MCGEN"

mc_test_init:
        cld
        lda     #0
        sta     IOCHN
        rts

mc_test_pass:
        lda     #'P'
        jsr     putc
        lda     #$9B
        jsr     putc
        jmp     (DOSVEC)

; A = failing test ID.  Print F followed by the hexadecimal ID.
mc_test_fail:
        lda     mc_test_id
        pha
        lda     #'F'
        jsr     putc
        pla
        jsr     mc_report_hex8
        lda     #$9B
        jsr     putc
        jmp     (DOSVEC)

.endif
