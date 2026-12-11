; Verify the generated MC rule table structure.
;
; Each token bucket is a three-byte entry: token, rule pointer low, rule
; pointer high.  The following bucket entry (or the final sentinel) gives the
; end of the current bucket's rules.  Walking every bucket must visit exactly
; mc_rule_count rules.  This catches broken bucket pointers and lengths.

        .import         mc_rule_buckets
        .importzp       mc_rule_count, mc_rule_bucket_count, tmp1, tmp2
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
bucket_loop:
        cpx     #mc_rule_bucket_count * 3
        bcs     done
        lda     mc_rule_buckets+1,x
        sta     tmp1
        lda     mc_rule_buckets+2,x
        sta     tmp1+1
        lda     mc_rule_buckets+4,x
        sta     tmp2
        lda     mc_rule_buckets+5,x
        sta     tmp2+1
rule_loop:
        lda     tmp1
        cmp     tmp2
        lda     tmp1+1
        sbc     tmp2+1
        bcs     next_bucket
        ldy     #0
        lda     (tmp1),y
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
next_bucket:
        inx
        inx
        inx
        jmp     bucket_loop
done:
        lda     rule_count
        cmp     #mc_rule_count
        bne     failed
        jmp     mc_test_pass
failed:
        lda     #1
        jmp     mc_test_fail

; vi:syntax=asm_ca65
