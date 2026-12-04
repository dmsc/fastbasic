;
; FastBasic - Fast basic interpreter for the Atari 8-bit computers
; Copyright (C) 2017-2026 Daniel Serpell
;
; This program is free software; you can redistribute it and/or modify
; it under the terms of the GNU General Public License as published by
; the Free Software Foundation, either version 2 of the License, or
; (at your option) any later version.
;
; This program is distributed in the hope that it will be useful,
; but WITHOUT ANY WARRANTY; without even the implied warranty of
; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
; GNU General Public License for more details.
;
; You should have received a copy of the GNU General Public License along
; with this program.  If not, see <http://www.gnu.org/licenses/>.
;

; MC FOR rewrite.

        .export         mc_for_rewrite, mc_for_is_store0, mc_check_tok
        .exportzp       for_saddr_set_tab_off, for_saddr_clear_tab_off
        .import         mc_apply_rule, mc_label_target_ptr, mc_cp_get_varn
        .import         mc_m_end, mc_m_new_len, mc_new_ir
        .importzp       end_ptr
mc_m_start = end_ptr
        .import         mc_walk_first, mc_walk_next, mc_walk_seek
        .importzp       mc_w_off, mc_w_ptr, mc_w_tok, mc_w_ir_len
        .import         mc_sort_label_order
        .import         mc_ir_end
        .importzp       label_count
        .importzp       tmp1, tmp2, tmp3
        .import         mc_ir_page
        .importzp       TOK_0, TOK_1, TOK_BYTE, TOK_NUM
        .importzp       TOK_PUSH, TOK_PUSH_0, TOK_PUSH_1, TOK_PUSH_BYTE
        .importzp       TOK_PUSH_NUM, TOK_PUSH_VAR_LOAD, TOK_VAR_LOAD
        .importzp       TOK_VAR_ADDR, TOK_VAR_STORE, TOK_VAR_STORE_0
        .importzp       TOK_ADD_VAR_STORE, TOK_SUB_VAR_STORE
        .importzp       TOK_INCVAR, TOK_DECVAR, TOK_CALL, TOK_USR_CALL
        .importzp       TOK_DIM, TOK_VAR_SADDR, TOK_FOR_VAR
        .importzp       TOK_POKE, TOK_DPOKE, TOK_BYTE_POKE, TOK_NUM_POKE
        .importzp       TOK_COPY_STR, TOK_INC, TOK_DEC
        .importzp       TOK_SADDR, TOK_VAR_SADDR, TOK_ADD_VAR_SADDR
.ifdef FASTBASIC_FP
        .importzp       TOK_FP_STORE
.endif
        .importzp       TOK_FOR, TOK_FOR_NEXT, TOK_FOR_EXIT
        .importzp       TOK_CNJUMP, TOK_CJUMP, TOK_JUMP
        .importzp       TOK_CMP_GT_V, TOK_CMP_LT_V, TOK_CMP_GT_W, TOK_CMP_LT_W
        .importzp       TOK_BRANCH_NV0, TOK_BRANCH_NV1
        .importzp       TOK_VAR_FOR_CMP_V, TOK_VAR_FOR_CMP_W

        .include        "mc-walker.inc"
        .include        "mc-scratch.inc"

        .segment        "MCSCRATCH_FOR"
mc_for_marker:  .res    2
mc_for_value_tok: .res  1
mc_for_prefix_len: .res 1
mc_for_init_end: .res   2
mc_for_next_off: .res   2
mc_for_exit_off: .res   2
mc_for_body_off: .res   2
mc_for_test_off: .res   2
mc_for_var:     .res    1
mc_for_limit:   .res    2
mc_for_limit_var: .res  1
mc_for_limit_is_var: .res 1
mc_for_step_val: .res   2
mc_for_step_var: .res   1
mc_for_step_is_var: .res 1
mc_for_cleanup: .res    64
mc_for_cleanup_count: .res 1
mc_for_cleanup_idx: .res 1
mc_for_body_label: .res 1
mc_for_exit_label: .res 1

.assert mc_for_marker = MC_SCRATCH_BASE, lderror, "FOR scratch must start at $0400"
.assert mc_for_exit_label + 1 = MC_SCRATCH_BASE + MC_FOR_SIZE, lderror, "FOR scratch size mismatch"
.assert MC_FOR_SIZE <= MC_SCRATCH_SIZE, lderror, "FOR scratch exceeds overlay"

        .segment        "MCGEN"
;----------------------------------------------------------------------
; Restricted FOR rewrite: constant limit, step +/-1, no EXIT/RETURN and
; no nested FOR.  Other loops stay generic.  Mirrors the host init/test/
; update/next actions for this subset.
;----------------------------------------------------------------------
; A = varn at operand 0 of the current token.
mc_for_varn0:
        ldy     #1
        lda     (mc_w_ptr),y
        rts

; A = varn at operand 1 of the current token (the destination of
; ADD_VAR_STORE/SUB_VAR_STORE).
mc_for_varn1:
        ldy     #2
        lda     (mc_w_ptr),y
        rts

; A = token; Z set when it is a direct store through varn operand 0.
; The table is ascending and terminated by $FF.  X is a byte offset from
; for_tok_tab, allowing several small sets to share one search helper.
mc_for_is_store0:
        ldx     #for_span_bad_tab_len

mc_check_tok:
        cmp     for_tok_tab,x
        beq     :+
        bcc     :+
        inx
        bne     mc_check_tok
:       rts

; Carry set if the current token can change either watched variable.  Calls
; reject whenever either is variable; direct stores compare operand zero, and
; ADD/SUB_VAR_STORE compare their destination operand.
mc_for_check_store:
        lda     mc_for_limit_is_var
        ora     mc_for_step_is_var
        beq     mfcs_no
        lda     mc_w_tok
        cmp     #TOK_CALL
        beq     mfcs_yes
        cmp     #TOK_USR_CALL
        beq     mfcs_yes
        jsr     mc_for_is_store0
        beq     mfcs_varn0
        cmp     #TOK_ADD_VAR_STORE
        beq     mfcs_varn1
        cmp     #TOK_SUB_VAR_STORE
        beq     mfcs_varn1
mfcs_no:
        clc
        rts
mfcs_yes:
        sec
        rts
mfcs_varn0:
        jsr     mc_for_varn0
        sta     tmp3
        lda     mc_for_limit_is_var
        beq     mfcs_step
        lda     tmp3
        cmp     mc_for_limit_var
        beq     mfcs_yes
mfcs_step:
        lda     mc_for_step_is_var
        beq     mfcs_no
        lda     tmp3
        cmp     mc_for_step_var
        beq     mfcs_yes
        bne     mfcs_no        ; always: the compare above did not match
mfcs_varn1:
        jsr     mc_for_varn1
        sta     tmp3
        lda     mc_for_limit_is_var
        beq     mfcs_step
        lda     tmp3
        cmp     mc_for_limit_var
        beq     mfcs_yes
        bne     mfcs_step      ; always: the compare above did not match

; Read operand-0 word into tmp2/tmp3.
mc_for_word0:
        ldy     #1
        lda     (mc_w_ptr),y
        sta     tmp2
        iny
        lda     (mc_w_ptr),y
        sta     tmp3
        rts

; A = label; carry set and mc_for_body_off = target offset.
mc_for_label_off:
        cmp     label_count
        bcs     mfl_no
        jsr     mc_label_target_ptr
        ldy     #0
        lda     (tmp1),y
        sta     mc_for_body_off
        iny
        lda     (tmp1),y
        sta     mc_for_body_off+1
        iny
        lda     (tmp1),y
        bne     mfl_no
        lda     mc_for_body_off
        cmp     mc_w_ir_len
        lda     mc_for_body_off+1
        sbc     mc_w_ir_len+1
        bcc     mfcs_yes
mfl_no:
        clc
        rts

; Set target A to offset mc_for_body_off.
mc_for_set_label:
        jsr     mc_label_target_ptr
        ldy     #0
        lda     mc_for_body_off
        sta     (tmp1),y
        iny
        lda     mc_for_body_off+1
        sta     (tmp1),y
        rts

; Build test bytes at mc_new_ir.
mc_for_build_test:
        lda     mc_for_step_is_var
        beq     for_test_const_step
        ; VAR_FOR_CMP_V/W step, loop, limit, exit
        lda     mc_for_limit_is_var
        beq     :+
        lda     #TOK_VAR_FOR_CMP_V
        bne     :++
:       lda     #TOK_VAR_FOR_CMP_W
:       sta     mc_new_ir
        lda     mc_for_step_var
        sta     mc_new_ir+1
        lda     mc_for_var
        sta     mc_new_ir+2
        lda     mc_for_limit_is_var
        beq     :+
        lda     mc_for_limit_var
        sta     mc_new_ir+3
        lda     mc_for_exit_label
        sta     mc_new_ir+4
        lda     #0
        sta     mc_new_ir+5
        lda     #6
        sta     mc_m_new_len
        rts
:       lda     mc_for_limit
        sta     mc_new_ir+3
        lda     mc_for_limit+1
        sta     mc_new_ir+4
        lda     mc_for_exit_label
        sta     mc_new_ir+5
        lda     #0
        sta     mc_new_ir+6
        lda     #7
        sta     mc_m_new_len
        rts
for_test_const_step:
        lda     #TOK_VAR_LOAD
        sta     mc_new_ir
        lda     mc_for_var
        sta     mc_new_ir+1
        lda     mc_for_step_val+1
        asl                     ; sign -> carry
        lda     #0
        rol                     ; carry -> 1/0
        tax
        lda     mc_for_limit_is_var
        beq     for_test_word
        ; CMP_xx_V limitvar
        lda     cmp_tab_v,x
        sta     mc_new_ir+2
        lda     mc_for_limit_var
        sta     mc_new_ir+3
        lda     cmp_tab_2,x
        sta     mc_new_ir+4
        lda     mc_for_exit_label
        sta     mc_new_ir+5
        lda     #0
        sta     mc_new_ir+6
        lda     #7
        sta     mc_m_new_len
        rts
for_test_word:
        lda     cmp_tab_1,x
        sta     mc_new_ir+2
        lda     mc_for_limit
        sta     mc_new_ir+3
        lda     mc_for_limit+1
        sta     mc_new_ir+4
        lda     cmp_tab_2,x
        sta     mc_new_ir+5
        lda     mc_for_exit_label
        sta     mc_new_ir+6
        lda     #0
        sta     mc_new_ir+7
        lda     #8
        sta     mc_m_new_len
        rts

cmp_tab_v: .byte TOK_CMP_GT_V, TOK_CMP_LT_V
cmp_tab_1: .byte TOK_CMP_GT_W, TOK_CMP_LT_W
cmp_tab_2: .byte TOK_BRANCH_NV1, TOK_BRANCH_NV0

; Build update+JUMP at mc_new_ir; returns length in A.
mc_for_build_next:
        lda     mc_for_step_is_var
        beq     for_next_const_step
        lda     #TOK_VAR_LOAD
        sta     mc_new_ir
        lda     mc_for_step_var
        sta     mc_new_ir+1
        lda     #TOK_ADD_VAR_STORE
        sta     mc_new_ir+2
        lda     mc_for_var
        sta     mc_new_ir+3
        sta     mc_new_ir+4
        lda     #5
        bne     for_next_jump   ; always: A != 0
for_next_const_step:
        lda     mc_for_step_val
        cmp     #1
        bne     :+
        lda     mc_for_step_val+1
        bne     :+
        lda     #TOK_INCVAR
        sta     mc_new_ir
        lda     mc_for_var
        sta     mc_new_ir+1
        lda     #2
        bne     for_next_jump   ; always: A != 0
:       lda     mc_for_step_val
        cmp     #$FF
        bne     :+
        lda     mc_for_step_val+1
        cmp     #$FF
        bne     :+
        lda     #TOK_DECVAR
        sta     mc_new_ir
        lda     mc_for_var
        sta     mc_new_ir+1
        lda     #2
        bne     for_next_jump   ; always: A != 0
:       lda     #TOK_NUM
        sta     mc_new_ir
        lda     mc_for_step_val
        sta     mc_new_ir+1
        lda     mc_for_step_val+1
        sta     mc_new_ir+2
        lda     #TOK_ADD_VAR_STORE
        sta     mc_new_ir+3
        lda     mc_for_var
        sta     mc_new_ir+4
        sta     mc_new_ir+5
        lda     #6
for_next_jump:
        tax
        lda     #TOK_JUMP
        sta     mc_new_ir,x
        inx
        lda     mc_for_body_label
        sta     mc_new_ir,x
        inx
        lda     #0
        sta     mc_new_ir,x
        inx
        txa
        rts

; Apply a range replacement.
; Remove FOR_VAR markers left on unsupported loops, matching the host
; post-pass cleanup.
for_cleanup_markers:
        jsr     mc_walk_first
for_cleanup_loop:
        beq     for_cleanup_done
        bmi     for_cleanup_next
        lda     mc_w_tok
        cmp     #TOK_FOR_VAR
        bne     for_cleanup_next
        lda     mc_w_off
        sta     mc_m_start
        adc     #1
        sta     mc_m_end
        lda     mc_w_off+1
        sta     mc_m_start+1
        adc     #0
        sta     mc_m_end+1
        lda     #0
        sta     mc_m_new_len
        jsr     mc_apply_rule
        jmp     for_cleanup_markers
for_cleanup_done:
        jmp     mc_sort_label_order
for_cleanup_next:
        jsr     mc_walk_next
        jmp     for_cleanup_loop

mc_for_rewrite:
for_scan:
        jsr     mc_walk_first
for_loop:
        beq     for_cleanup_markers
        bmi     for_next
        lda     mc_w_tok
        cmp     #TOK_FOR_VAR
        beq     for_candidate
for_next:
        jsr     mc_walk_next
        jmp     for_loop

for_skip_nested:
        lda     mc_for_marker
        adc     #1
        sta     tmp1
        lda     mc_for_marker+1
        adc     #0
        tax
        lda     tmp1
        jsr     mc_walk_seek
        jmp     for_loop

for_candidate:
        lda     #0
        sta     mc_for_cleanup_count
        lda     mc_w_off
        sta     mc_for_marker
        lda     mc_w_off+1
        sta     mc_for_marker+1
        ; VAR_ADDR v
        jsr     mc_walk_next
        beq     for_next
        bmi     for_next
        lda     mc_w_tok
        cmp     #TOK_VAR_ADDR
        bne     for_next
        jsr     mc_for_varn0
        sta     mc_for_var
        ; init value token
        jsr     mc_walk_next
        beq     for_next
        bmi     for_next
        lda     mc_w_tok
        cmp     #TOK_PUSH
        bne     for_val_regular
        ; Zero init is PUSH + VAR_STORE_0; removed with the prefix.
        lda     #0
        sta     mc_for_value_tok
        lda     #5
        sta     mc_for_prefix_len
        jsr     mc_walk_next
        beq     for_next
        bmi     for_next
        lda     mc_w_tok
        cmp     #TOK_VAR_STORE_0
        ; Plain PUSH followed by a complex init expression: the PUSH is the
        ; FOR address marker, not a value.  Keep prefix_len=5 so it is removed
        ; with the FOR_VAR/VAR_ADDR prefix, and scan the expression.
        bne     for_init_complex_ready
        jsr     mc_for_varn0
        cmp     mc_for_var
        bne     for_next
        lda     mc_w_off
        adc     #1
        sta     mc_for_init_end
        lda     mc_w_off+1
        adc     #0
        sta     mc_for_init_end+1
        jmp     for_init_done
for_val_regular:
        lda     #4
        sta     mc_for_prefix_len
        lda     mc_w_tok
        sec
        sbc     #TOK_PUSH_VAR_LOAD
        bcc     for_init_complex
        cmp     #5
        bcs     for_init_complex
        tax
        lda     for_init_value_tab,x
for_val_set:
        sta     mc_for_value_tok
        ; VAR_STORE v
        jsr     mc_walk_next
        beq     for_not_token
        bmi     for_not_token
        lda     mc_w_tok
        cmp     #TOK_VAR_STORE
        ; Fused push followed by a longer init expression: keep the value
        ; token and scan the rest of the expression for the final store.
        bne     for_init_complex_ready
        jsr     mc_for_varn0
        cmp     mc_for_var
        bne     for_init_complex_ready
        clc
        lda     mc_w_off
        adc     #2
        sta     mc_for_init_end
        lda     mc_w_off+1
        adc     #0
        sta     mc_for_init_end+1
        jmp     for_init_done

; Long-branch target for the early non-token lookaheads.
for_not_token:
        jmp     for_next

for_init_complex:
        lda     #0
        sta     mc_for_value_tok
        lda     #4
        sta     mc_for_prefix_len
for_init_complex_ready:
for_init_complex_loop:
        lda     mc_w_tok
        cmp     #TOK_VAR_STORE
        beq     for_init_store
        cmp     #TOK_VAR_STORE_0
        beq     for_init_store
        cmp     #TOK_ADD_VAR_STORE
        beq     for_init_addsub
        cmp     #TOK_SUB_VAR_STORE
        beq     for_init_addsub
        cmp     #TOK_FOR
        beq     for_not_token
        jsr     mc_walk_next
        bpl     for_init_complex_loop
        bmi     for_not_token   ; always: only LABEL reaches here
for_init_store:
        jsr     mc_for_varn0
        cmp     mc_for_var
        bne     for_init_complex_next
        lda     mc_w_off
        adc     #1
        sta     mc_for_init_end
        lda     mc_w_off+1
        adc     #0
        sta     mc_for_init_end+1
        jmp     for_init_done
for_init_addsub:
        jsr     mc_for_varn1
        cmp     mc_for_var
        bne     for_init_complex_next
        lda     mc_w_off
        adc     #2
        sta     mc_for_init_end
        lda     mc_w_off+1
        adc     #0
        sta     mc_for_init_end+1
        jmp     for_init_done
for_init_complex_next:
        jsr     mc_walk_next
        bpl     for_init_complex_loop
        bmi     for_not_token   ; always: only LABEL reaches here
for_init_done:
        ; constant or variable limit
        lda     #0
        sta     mc_for_limit_is_var
        jsr     mc_walk_next
        beq     for_not_token
        bmi     for_not_token
        lda     mc_w_tok
        cmp     #TOK_VAR_LOAD
        beq     for_lim_var
        cmp     #TOK_0
        beq     for_lim_0
        cmp     #TOK_1
        beq     for_lim_1
        cmp     #TOK_BYTE
        beq     for_lim_byte
        cmp     #TOK_NUM
        beq     for_lim_word
        jmp     for_next
for_lim_0:
        lda     #0
        sta     mc_for_limit
        sta     mc_for_limit+1
        beq     for_lim_done
for_lim_1:
        lda     #1
        sta     mc_for_limit
        lda     #0
        sta     mc_for_limit+1
        beq     for_lim_done
for_lim_byte:
        jsr     mc_for_varn0
        sta     mc_for_limit
        lda     #0
        sta     mc_for_limit+1
        beq     for_lim_done
for_lim_word:
        jsr     mc_for_word0
        lda     tmp2
        sta     mc_for_limit
        lda     tmp3
        sta     mc_for_limit+1
        jmp     for_lim_done
for_lim_var:
        jsr     mc_for_varn0
        cmp     mc_for_var
        beq     :+
        sta     mc_for_limit_var
        lda     #1
        sta     mc_for_limit_is_var
        bne     for_lim_done
:       jmp     for_next
for_lim_done:
        ; step push: constant or variable
        lda     #0
        sta     mc_for_step_is_var
        jsr     mc_walk_next
        bmi     for_not_token_late
        lda     mc_w_tok
        cmp     #TOK_PUSH
        beq     for_step_expanded
        cmp     #TOK_PUSH_1
        beq     for_step_p1
        cmp     #TOK_PUSH_BYTE
        beq     for_step_byte
        cmp     #TOK_PUSH_NUM
        beq     for_step_num
        cmp     #TOK_PUSH_VAR_LOAD
        beq     for_step_var
        jmp     for_next
for_step_expanded:
        jsr     mc_walk_next
        beq     for_not_token_late
        bmi     for_not_token_late
        lda     mc_w_tok
        cmp     #TOK_1
        beq     for_step_p1
        cmp     #TOK_BYTE
        beq     for_step_byte
        cmp     #TOK_NUM
        beq     for_step_num
        cmp     #TOK_VAR_LOAD
        beq     for_step_var
        jmp     for_next
for_step_var:
        jsr     mc_for_varn0
        cmp     mc_for_var
        beq     for_not_token_late
        sta     mc_for_step_var
        lda     #1
        sta     mc_for_step_is_var
        bne     for_step_done
for_step_p1:
        lda     #1
        sta     mc_for_step_val
        lda     #0
        sta     mc_for_step_val+1
        beq     for_step_done
for_step_byte:
        jsr     mc_for_varn0
        beq     for_not_token_late
        sta     mc_for_step_val
        lda     #0
        sta     mc_for_step_val+1
        beq     for_step_done
; The later lookaheads share a second in-range trampoline.
for_not_token_late:
        jmp     for_next
for_step_num:
        jsr     mc_for_word0
        lda     tmp2
        ora     tmp3
        beq     for_step_done
        lda     tmp2
        sta     mc_for_step_val
        lda     tmp3
        sta     mc_for_step_val+1
for_step_done:
        ; FOR
        jsr     mc_walk_next
        beq     for_not_token_late
        bmi     for_not_token_late
        lda     mc_w_tok
        cmp     #TOK_FOR
        bne     for_not_token_late
        ; CNJUMP exit label
        jsr     mc_walk_next
        beq     for_not_token_late
        bmi     for_not_token_late
        lda     mc_w_tok
        cmp     #TOK_CNJUMP
        bne     for_not_token_late
        jsr     mc_for_word0
        lda     tmp2
        sta     mc_for_exit_label
        lda     tmp3
        bne     for_not_token_late
        ; Find the matching FOR_NEXT.  Nested loops are handled inside-out:
        ; skip this outer candidate and let a later pass rewrite the inner
        ; loop first.
for_find_next:
        jsr     mc_walk_next
        bmi     for_find_next
        beq     for_not_token_late
        lda     mc_w_tok
        jsr     mc_for_check_store
        bcs     for_not_token_late
        lda     mc_w_tok
        cmp     #TOK_FOR
        bne     for_not_for
        jmp     for_skip_nested
for_not_for:
        cmp     #TOK_FOR_EXIT
        bne     for_not_exit
        lda     mc_for_cleanup_count
        cmp     #32
        bcs     for_not_token_late
        asl
        tax
        lda     mc_w_off
        sta     mc_for_cleanup,x
        lda     mc_w_off+1
        sta     mc_for_cleanup+1,x
        inc     mc_for_cleanup_count
        jmp     for_find_next
for_not_exit:
        cmp     #TOK_FOR_NEXT
        bne     for_find_next
for_have_next:
        lda     mc_w_off
        sta     mc_for_next_off
        lda     mc_w_off+1
        sta     mc_for_next_off+1
        ; CJUMP body label
        jsr     mc_walk_next
        bmi     for_next_2
        lda     mc_w_tok
        cmp     #TOK_CJUMP
        bne     for_next_2
        jsr     mc_for_word0
        lda     tmp2
        sta     mc_for_body_label
        lda     tmp3
        bne     for_next_2
        ; skip optional labels to the FOR_EXIT
for_skip_exit_labels:
        jsr     mc_walk_next
        bmi     for_skip_exit_labels
        beq     for_next_2
        lda     mc_w_tok
        cmp     #TOK_FOR_EXIT
        bne     for_next_2
        lda     mc_w_off
        sta     mc_for_exit_off
        lda     mc_w_off+1
        sta     mc_for_exit_off+1
        ; resolve body/exit offsets
        lda     mc_for_body_label
        jsr     mc_for_label_off
        bcc     for_next_2
        lda     mc_for_body_off
        sta     mc_for_test_off
        lda     mc_for_body_off+1
        sta     mc_for_test_off+1
        ; body must be after init_end and before next
        lda     mc_for_test_off
        cmp     mc_for_init_end
        lda     mc_for_test_off+1
        sbc     mc_for_init_end+1
        bcs     :+
for_next_2:
        jmp     for_next
:
        ; exit label offset
        lda     mc_for_exit_label
        jsr     mc_for_label_off
        bcc     for_next_2
        ; exit must be after next
        lda     mc_for_body_off
        cmp     mc_for_next_off
        lda     mc_for_body_off+1
        sbc     mc_for_next_off+1
        bcc     for_next_2
        ; header length = test_off - init_end, 1..31
        sec
        lda     mc_for_test_off
        sbc     mc_for_init_end
        sta     tmp2
        lda     mc_for_test_off+1
        sbc     mc_for_init_end+1
        bne     for_next_2
        lda     tmp2
        beq     for_next_2
        cmp     #32
        bcs     for_next_2

        ; --- rewrites ---
        ; 0) remove RETURN cleanup FOR_EXIT tokens
        lda     mc_for_cleanup_count
        beq     for_no_cleanup
        sta     mc_for_cleanup_idx
for_cleanup_del_loop:
        dec     mc_for_cleanup_idx
        lda     mc_for_cleanup_idx
        asl
        tax
        sec
        lda     mc_for_cleanup,x
        sta     mc_m_start
        adc     #0
        sta     mc_m_end
        lda     mc_for_cleanup+1,x
        sta     mc_m_start+1
        adc     #0
        sta     mc_m_end+1
        lda     #0
        sta     mc_m_new_len
        jsr     mc_apply_rule
        lda     mc_for_cleanup_idx
        bne     for_cleanup_del_loop
        ; adjust offsets of the final FOR_EXIT and FOR_NEXT by the
        ; number of bytes removed before them
        sec
        lda     mc_for_next_off
        sbc     mc_for_cleanup_count
        sta     mc_for_next_off
        lda     mc_for_next_off+1
        sbc     #0
        sta     mc_for_next_off+1
        sec
        lda     mc_for_exit_off
        sbc     mc_for_cleanup_count
        sta     mc_for_exit_off
        lda     mc_for_exit_off+1
        sbc     #0
        sta     mc_for_exit_off+1
for_no_cleanup:
        ; 1) remove FOR_EXIT
        lda     mc_for_exit_off
        sta     mc_m_start
        clc
        adc     #1
        sta     mc_m_end
        lda     mc_for_exit_off+1
        sta     mc_m_start+1
        adc     #0
        sta     mc_m_end+1
        lda     #0
        sta     mc_m_new_len
        jsr     mc_apply_rule
        ; 2) replace FOR_NEXT+CJUMP+label with update+JUMP
        lda     mc_for_next_off
        sta     mc_m_start
        clc
        adc     #4
        sta     mc_m_end
        lda     mc_for_next_off+1
        sta     mc_m_start+1
        adc     #0
        sta     mc_m_end+1
        jsr     mc_for_build_next
        sta     mc_m_new_len
        jsr     mc_apply_rule
        ; 3) replace header with test
        lda     mc_for_init_end
        sta     mc_m_start
        lda     mc_for_test_off
        sta     mc_m_end
        lda     mc_for_init_end+1
        sta     mc_m_start+1
        lda     mc_for_test_off+1
        sta     mc_m_end+1
        jsr     mc_for_build_test
        jsr     mc_apply_rule
        ; 3b) body label points at the test start
        lda     mc_for_init_end
        sta     mc_for_body_off
        lda     mc_for_init_end+1
        sta     mc_for_body_off+1
        lda     mc_for_body_label
        jsr     mc_for_set_label
        ; 4) convert init push to value token.  The value token is always
        ; immediately after FOR_VAR and its two-byte VAR_ADDR operand.
        lda     mc_for_value_tok
        beq     for_no_value
        lda     mc_for_marker
        clc
        adc     #4
        sta     tmp1
        lda     mc_for_marker+1
        adc     mc_ir_page
        sta     tmp1+1
        ldy     #0
        lda     mc_for_value_tok
        sta     (tmp1),y
for_no_value:
        ; 5) remove FOR_VAR/VAR_ADDR prefix
        lda     mc_for_marker
        sta     mc_m_start
        clc
        adc     mc_for_prefix_len
        sta     mc_m_end
        lda     mc_for_marker+1
        sta     mc_m_start+1
        adc     #0
        sta     mc_m_end+1
        lda     #0
        sta     mc_m_new_len
        jsr     mc_apply_rule
        jsr     mc_sort_label_order
        jmp     for_scan
.export mc_for_rewrite

.assert TOK_PUSH_VAR_LOAD + 1 = TOK_PUSH_NUM, error, "init token table order"
.assert TOK_PUSH_NUM + 1 = TOK_PUSH_BYTE, error, "init token table order"
.assert TOK_PUSH_BYTE + 1 = TOK_PUSH_0, error, "init token table order"
.assert TOK_PUSH_0 + 1 = TOK_PUSH_1, error, "init token table order"
for_init_value_tab:
        .byte TOK_VAR_LOAD, TOK_NUM, TOK_BYTE, TOK_0, TOK_1

; Sorted token sets for mc_check_tok.  Each set is $FF terminated.
for_tok_tab:
; END and POKE-family tokens are invalid inside a match span.
for_span_bad_tab:
        .byte 0, TOK_POKE, TOK_DPOKE, TOK_BYTE_POKE, TOK_NUM_POKE, $FF
for_span_bad_tab_len = * - for_span_bad_tab
for_store0_tab:
        .byte TOK_VAR_ADDR, TOK_VAR_SADDR, TOK_VAR_STORE
        .byte TOK_INCVAR, TOK_DECVAR, TOK_VAR_STORE_0, TOK_DIM, $FF
for_saddr_set_tab:
        .byte TOK_VAR_SADDR, TOK_SADDR, TOK_ADD_VAR_SADDR, $FF
for_saddr_set_tab_off = for_saddr_set_tab - for_tok_tab
for_saddr_clear_tab:
        .byte 0, TOK_POKE, TOK_DPOKE, TOK_INC, TOK_DEC
        .byte TOK_BYTE_POKE, TOK_NUM_POKE, TOK_COPY_STR
.ifdef FASTBASIC_FP
        .byte TOK_FP_STORE
.endif
        .byte $FF
for_saddr_clear_tab_off = for_saddr_clear_tab - for_tok_tab

