; Verify that every action-flagged peephole rule has an action-table entry.
;
; The action lookup intentionally has no failure path: this invariant makes
; reaching the terminator impossible for a valid rule table.

        .import         mc_rule_flags, mc_action_rules
        .importzp       mc_rule_count
        .include        "mc-unit.inc"

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init

        ldx     #0
action_rule_loop:
        cpx     #mc_rule_count
        bne     :+
        jmp     mc_test_pass
:       lda     mc_rule_flags,x
        and     #5
        cmp     #1
        bne     next_action_rule

        ldy     #0
        txa
find_action_entry:
        cmp     mc_action_rules,y
        beq     next_action_rule
        lda     mc_action_rules,y
        beq     missing_action_entry
        txa
        iny
        iny
        jmp     find_action_entry

next_action_rule:
        inx
        jmp     action_rule_loop

missing_action_entry:
        lda     #1
        jmp     mc_test_fail

; vi:syntax=asm_ca65
