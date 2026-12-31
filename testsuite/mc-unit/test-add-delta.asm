; Direct tests for the signed 16-bit MC delta helper.

        .import         mc_add_delta
        .importzp       mc_m_delta
        .importzp       tmp1, tmp3
        .include        "mc-unit.inc"

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init
        lda     #<delta_vectors
        sta     tmp1
        lda     #>delta_vectors
        sta     tmp1+1
        ldy     #0
delta_loop:
        lda     (tmp1),y
        sta     mc_test_id
        iny
        lda     (tmp1),y
        sta     mc_m_delta
        iny
        lda     (tmp1),y
        sta     tmp3
        iny
        lda     (tmp1),y
        tax
        iny
        lda     (tmp1),y
        beq     delta_carry_clear
        sec
        bne     delta_carry_ready
delta_carry_clear:
        clc
delta_carry_ready:
        lda     tmp3
        jsr     mc_add_delta
        sta     mc_test_actual
        stx     mc_test_actual+1
        iny
        lda     (tmp1),y
        cmp     mc_test_actual
        bne     delta_fail
        iny
        lda     (tmp1),y
        cmp     mc_test_actual+1
        bne     delta_fail
        iny
        cpy     #(delta_vectors_end - delta_vectors)
        bne     delta_loop
        jmp     mc_test_pass
delta_fail:
        jmp     mc_test_fail

        .segment "DATA"
delta_vectors:
; id, delta, input low, input high, incoming carry, expected low, expected high
        .byte $01, $00, $34, $12, 0, $34, $12
        .byte $02, $01, $FF, $00, 0, $00, $01
        .byte $03, $01, $FF, $FF, 0, $00, $00
        .byte $04, $7F, $FF, $00, 0, $7E, $01
        .byte $05, $7F, $FF, $FF, 0, $7E, $00
        .byte $06, $FF, $00, $01, 0, $FF, $00
        .byte $07, $FF, $00, $00, 0, $FF, $FF
        .byte $08, $80, $80, $00, 0, $00, $00
        .byte $09, $80, $00, $01, 0, $80, $00
        .byte $0A, $80, $80, $FF, 0, $00, $FF
        .byte $0B, $01, $FF, $7F, 0, $00, $80
        .byte $0C, $FF, $00, $80, 0, $FF, $7F
        .byte $0D, $7F, $01, $80, 0, $80, $80
        .byte $0E, $80, $80, $80, 0, $00, $80
        .byte $0F, $00, $34, $12, 1, $34, $12
        .byte $10, $01, $FF, $00, 1, $00, $01
        .byte $11, $FF, $00, $01, 1, $FF, $00
        .byte $12, $80, $80, $00, 1, $00, $00
delta_vectors_end:

; vi:syntax=asm_ca65
