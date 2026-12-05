; Verify the generated MC rule table structure.
;
; Each token points to a bucket of length-prefixed rules ending in a zero
; sentinel.  Walking every bucket must visit exactly mc_rule_count rules.
; This catches broken bucket pointers, lengths and missing sentinels.

        .import         mc_rules_by_tok_lo, mc_rules_by_tok_hi
        .importzp       mc_rule_count, mc_first_limit, tmp1
        .include        "mc-unit.inc"

        .segment "BSS"
rule_count:     .res    1

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init
        lda     #0
        sta     rule_count

        ldx     #0
token_loop:
        cpx     #mc_first_limit
        bcs     done
        lda     mc_rules_by_tok_hi,x
        beq     next_token
        sta     tmp1+1
        lda     mc_rules_by_tok_lo,x
        sta     tmp1
rule_loop:
        ldy     #0
        lda     (tmp1),y
        beq     next_token
        inc     rule_count
        and     #$1F
        clc
        adc     tmp1
        sta     tmp1
        bcc     :+
        inc     tmp1+1
:       inc     tmp1
        bne     rule_loop
        inc     tmp1+1
        jmp     rule_loop
next_token:
        inx
        jmp     token_loop
done:
        lda     rule_count
        cmp     #mc_rule_count
        bne     failed
        jmp     mc_test_pass
failed:
        lda     #1
        jmp     mc_test_fail

; vi:syntax=asm_ca65
