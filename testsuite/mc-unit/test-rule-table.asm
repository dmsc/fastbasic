; Verify the generated MC rule table structure.
;
; Buckets are stored as three parallel tables: mc_rule_bkt_tok holds the
; sorted first tokens, and mc_rule_bkt_addr_l/h hold each bucket's rule
; pointer.  The address tables have one extra sentinel entry.  A bucket's
; rules end where the next bucket starts, or at mc_rule_end for the last
; bucket.  Walking every bucket must visit exactly mc_rule_count rules.
; This catches broken bucket pointers and lengths.

        .import         mc_rule_bkt_addr_h, mc_rule_bkt_addr_l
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
        cpx     #mc_rule_bucket_count
        bcs     done
        lda     mc_rule_bkt_addr_l,x
        sta     tmp1
        lda     mc_rule_bkt_addr_h,x
        sta     tmp1+1
        lda     mc_rule_bkt_addr_l+1,x
        sta     tmp2
        lda     mc_rule_bkt_addr_h+1,x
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
