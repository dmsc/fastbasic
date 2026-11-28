; FastBasic - Fast basic interpreter for the Atari 8-bit computers
; Copyright (C) 2017-2026 Daniel Serpell
;
; This program is free software; you can redistribute it and/or modify
; it under the terms of the GNU General Public License as published by
; the Free Software Foundation; either version 2 of the License, or
; (at your option) any later version.
;
; This program is distributed in the hope that it will be useful,
; but WITHOUT ANY WARRANTY; without even the implied warranty of
; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
; GNU General Public License for more details.
;
; You should have received a copy of the GNU General Public License along
; with this program; if not, write to the Free Software Foundation, Inc.,
; 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
;

; mc-peep.asm: 6502 MC peephole matcher
; -------------------------------------
;
; Phase 2 subset: token literals and MATCH_W/W_ANY, MATCH_B/B_ANY, MATCH_V,
; MATCH_L.  Rules with guards or actions are skipped.  Replacement supports
; literal tokens, REPL_W, REPL_B and REPL_RAW.
;
; The matcher restarts from the first IR item after every successful rewrite.
; That is slower than the host engine but keeps the label/reference relocation
; simple and converges to the same fixed point for the simple subset.

        .export         mc_peep_run
        .export         mc_m_rule, mc_cap_lo, mc_cap_hi, mc_cap_kind

        .import         mc_walk_first, mc_walk_next, mc_walk_seek
        .import         mc_w_off, mc_w_ptr, mc_w_tok, mc_w_have
        .import         mc_w_next, mc_w_label, mc_w_ir_len
        .import         mc_ir_end, mc_target_base, mc_ref_base
        .import         mc_label_order_base, mc_label_order_count
        .import         mc_rebuild_label_order, mc_sort_label_order
        .import         mc_tables_end, mc_ref_count, mc_ref_limit
        .import         mc_rule_count, mc_rule_first, mc_rule_flags
        .import         mc_phase_count, mc_phase_start, mc_phase_end
        .import         mc_label_order_base, mc_label_order_count
        .import         mc_rule_slots, mc_rule_pat_len, mc_rule_rep_len
        .import         mc_rule_guard_id, mc_rule_action_id
        .importzp       TOK_BYTE_POKE, TOK_NUM_POKE, TOK_FOR_VAR
        .importzp       TOK_VAR_ADDR, TOK_PUSH, TOK_VAR_STORE
        .importzp       TOK_POKE, TOK_DPOKE, TOK_PUT, TOK_END
        .importzp       TOK_BYTE_PUT, TOK_BIT_OR, TOK_COMP_0
        .importzp       TOK_LT, TOK_GT, TOK_BIT_AND, TOK_BIT_EXOR
        .importzp       TOK_BYTE_PEEK, TOK_STR_IDX
        .importzp       TOK_JUMP, TOK_RET, TOK_CJUMP, TOK_CRET
        .importzp       TOK_CNJUMP, TOK_CNRET
        .importzp       TOK_CRET_Z, TOK_CNRET_Z, TOK_FOR, TOK_FOR_NEXT
        .importzp       TOK_FOR_EXIT, TOK_PUSH_0, TOK_PUSH_1
        .importzp       TOK_PUSH_BYTE, TOK_PUSH_NUM
        .importzp       TOK_CMP_GT_W, TOK_CMP_LT_W, TOK_BRANCH_NV0
        .importzp       TOK_BRANCH_NV1, TOK_INCVAR, TOK_DECVAR
        .importzp       TOK_ADD_VAR_STORE, TOK_DIM
        .importzp       TOK_CMP_GT_V, TOK_CMP_LT_V, TOK_SUB_VAR_STORE
        .importzp       TOK_VAR_FOR_CMP_V, TOK_VAR_FOR_CMP_W
        .importzp       TOK_NUM, TOK_BYTE, TOK_0, TOK_1, TOK_PUSH_NUM
        .importzp       TOK_VAR_LOAD, TOK_PUSH_VAR_LOAD, TOK_VAR_STORE_0
        .importzp       TOK_VAR_USED
        .importzp       TOK_PUSH_SADDR, TOK_POP_SADDR, TOK_SADDR
        .importzp       TOK_VAR_SADDR, TOK_ADD_VAR_SADDR
        .importzp       TOK_INC, TOK_DEC, TOK_COPY_STR
        .importzp       TOK_CALL, TOK_POP, TOK_CSTRING
        .importzp       TOK_USR_CALL
        .import         mul_fixup, divmod_fixup
        .importzp       sptr
        .importzp       PRINT_COLOR
        .import         mc_tok_label_offset
        .import         mc_tok_varn0, mc_tok_varn1, mc_tok_varn2
        .import         mc_rule_pat_lo, mc_rule_pat_hi
        .import         mc_rule_rep_lo, mc_rule_rep_hi
        .import         mc_first_start, mc_first_rules
        .importzp       label_count, var_count
        .importzp       tmp1, tmp2, tmp3, divmod_sign, move_source, move_dest
        .import         move_dwn, neg_AX
        .import         __HEAP_RUN__

        .include        "mc-walker.inc"

        .segment "BSS"
mc_m_rule:      .res    1
mc_m_start:     .res    2
mc_m_end:       .res    2
mc_m_last:      .res    2
mc_m_caps:      .res    1
mc_m_span_start: .res   2
mc_m_span_end:  .res    2
mc_m_span_term: .res    1
mc_m_span_pending: .res 1
mc_m_old_end:   .res    2
mc_m_delta:     .res    1
mc_m_new_len:   .res    1
mc_m_old_len:   .res    1
mc_m_pat:       .res    2
mc_m_rep:       .res    2
mc_m_op:        .res    2
mc_m_pat_left:  .res    1
mc_m_rep_left:  .res    1
mc_m_tmp:       .res    1
mc_ref_patch:   .res    2
mc_ret_label:   .res    1
mc_ret_new:     .res    1
mc_ret_off:     .res    2
mc_state_color: .res    1
mc_state_color_pending: .res 1
mc_state_ioch:  .res    1
mc_state_ioch_pending: .res 1
mc_sv_off:      .res    2
mc_sv_ptr:      .res    2
mc_sv_tok:      .res    1
mc_sv_have:     .res    1
mc_sv_next:     .res    1
mc_sv_label:    .res    1
mc_sv_ir_len:   .res    2
mc_cap_kind:    .res    8
mc_cap_lo:      .res    8
mc_cap_hi:      .res    8
mc_cap_len:     .res    8
mc_new_ir:      .res    128
mc_phase:       .res    1
mc_rule_start:  .res    1
mc_rule_end:    .res    1
mc_cand_idx:    .res    1
mc_cand_end:    .res    1
mc_phase_changed: .res  1
mc_group_changed: .res  1
mc_actions_ok:  .res    1
mc_cp_flags:    .res    256
mc_cp_stores:   .res    256
mc_cp_store_lo: .res    256
mc_cp_store_hi: .res    256
mc_cp_val_lo:   .res    256
mc_cp_val_hi:   .res    256
mc_cp_read_lo:  .res    256
mc_cp_read_hi:  .res    256
mc_cp_prefix:   .res    2
mc_cp_prev_tok: .res    1
mc_cp_prev_off: .res    2
mc_cp_prev2_tok:.res    1
mc_cp_prev2_off:.res    2
mc_cp_store_const: .res 1
mc_cp_store_val: .res 2
mc_saddr_sp:    .res    1
mc_saddr_live:  .res    128
mc_saddr_del:   .res    256
mc_saddr_count: .res    1
mc_saddr_idx:   .res    1
mc_saddr_overflow: .res 1
mc_saddr_live_state: .res 1
mc_proc_count:  .res    1
mc_proc_idx:    .res    1
mc_proc_prev_off: .res  2
mc_proc_prev_ok: .res   1
mc_proc_del_off: .res   2
mc_proc_label:  .res    1
mc_proc_overflow: .res  1
; These passes do not overlap in time, so reuse the const-propagation
; and SADDR buffers.
mc_proc_flags = mc_cp_flags
mc_proc_del = mc_saddr_del
mc_for_marker:  .res    2
mc_for_value_off: .res  2
mc_for_value_tok: .res  1
mc_for_has_value: .res  1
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
mc_for_step:    .res    1
mc_for_step_val: .res   2
mc_for_step_var: .res   1
mc_for_step_is_var: .res 1
mc_for_check_var: .res  1
mc_for_cleanup: .res    64
mc_for_cleanup_count: .res 1
mc_for_cleanup_overflow: .res 1
mc_for_cleanup_idx: .res 1
mc_for_body_label: .res 1
mc_for_exit_label: .res 1

        .code
;----------------------------------------------------------------------
; Run the simple-rule subset to a fixed point.
;----------------------------------------------------------------------
mc_peep_run:
        ; The byte-wise rewrite path is quadratic for large IRs; use the
        ; action subset only for programs that fit comfortably below the
        ; threshold until the gap-buffer rewrite lands.
        sec
        lda     mc_ir_end
        sbc     #<__HEAP_RUN__
        sta     tmp1
        lda     mc_ir_end+1
        sbc     #>__HEAP_RUN__
        sta     tmp1+1
        lda     #0
        sta     mc_actions_ok
        lda     tmp1
        cmp     #<2048
        lda     tmp1+1
        sbc     #>2048
        bcs     :+
        lda     #1
        sta     mc_actions_ok
:       lda     #0
        sta     mc_phase
phase_loop:
        lda     mc_phase
        cmp     mc_phase_count
        bcs     peep_done
.ifdef MC_PEEP_PHASE_LIMIT
        cmp     #MC_PEEP_PHASE_LIMIT
        bcs     peep_done
.endif
        jsr     mc_run_phase
        ; Host do-while group: mc-pre, label-target, iochn, main.
        lda     mc_phase
        cmp     #2
        bne     :+
        lda     #0
        sta     mc_group_changed
:       lda     mc_phase_changed
        beq     :+
        lda     #1
        sta     mc_group_changed
:       lda     mc_phase
        cmp     #5
        bne     :+
        lda     mc_group_changed
        beq     :+
        lda     #2
        sta     mc_phase
        jmp     phase_loop
:       inc     mc_phase
        jmp     phase_loop
peep_done:
        rts

; Run one phase range to a fixed point.
mc_run_phase:
        lda     #0
        sta     mc_phase_changed
        lda     mc_phase
        asl
        tay
        lda     mc_phase_start,y
        sta     mc_rule_start
        lda     mc_phase_end,y
        sta     mc_rule_end
        lda     #0
        sta     mc_state_color
        sta     mc_state_color_pending
        sta     mc_state_ioch
        sta     mc_state_ioch_pending
        jsr     mc_walk_first
item_loop:
        cmp     #IR_END
        bne     :+
        jmp     phase_done
:       cmp     #IR_LABEL
        beq     reset_state
        cmp     #IR_TOKEN
        bne     next_item
        jsr     mc_save_walk
        ldx     mc_w_tok
        lda     mc_first_start,x
        sta     mc_cand_idx
        lda     mc_first_start+1,x
        sta     mc_cand_end
try_rule:
        lda     mc_cand_idx
        cmp     mc_cand_end
        bcs     no_match
        tay
        lda     mc_first_rules,y
        sta     mc_m_rule
        cmp     mc_rule_start
        bcc     next_rule
        cmp     mc_rule_end
        bcs     no_match
        tax
        jsr     mc_restore_walk
        lda     mc_rule_flags,x
        and     #$04            ; unsupported capture
        bne     next_rule
        stx     mc_m_rule
        jsr     mc_match_rule
        bcc     next_rule
        jmp     matched
no_match:
        jsr     mc_restore_walk
next_item:
        jsr     mc_walk_next
        jmp     item_loop
reset_state:
        lda     #0
        sta     mc_state_color
        sta     mc_state_color_pending
        sta     mc_state_ioch
        sta     mc_state_ioch_pending
        jmp     next_item

matched:
        jsr     mc_apply_rule
        bcc     :+
        lda     #1
        sta     mc_phase_changed
        jmp     seek
:
next_rule:
        jsr     mc_restore_walk
        inc     mc_cand_idx
        jmp     try_rule
seek:
        lda     mc_m_start
        ldx     mc_m_start+1
        jsr     mc_walk_seek
        jmp     item_loop
phase_done:
        rts

;----------------------------------------------------------------------
; Restricted FOR rewrite: constant limit, step +/-1, no EXIT/RETURN and
; no nested FOR.  Other loops stay generic.  Mirrors the host init/test/
; update/next actions for this subset.
;----------------------------------------------------------------------
; A = varn at operand 0 of the current token.
mc_for_varn0:
        clc
        lda     mc_w_ptr
        adc     #1
        sta     tmp1
        lda     mc_w_ptr+1
        adc     #0
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        rts

; A = varn at operand 1 of the current token (the destination of
; ADD_VAR_STORE/SUB_VAR_STORE).
mc_for_varn1:
        clc
        lda     mc_w_ptr
        adc     #2
        sta     tmp1
        lda     mc_w_ptr+1
        adc     #0
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        rts

; Carry set if the current token stores to the variable limit being
; rewritten; such loops must stay generic because the limit is captured at
; FOR entry by the runtime.
mc_for_check_limit_store:
        lda     mc_w_tok
        cmp     #TOK_CALL
        beq     mfcls_call
        cmp     #TOK_USR_CALL
        beq     mfcls_call
        lda     mc_for_limit_is_var
        beq     mfcls_no
        lda     mc_w_tok
        cmp     #TOK_VAR_STORE
        beq     mfcls_check
        cmp     #TOK_VAR_STORE_0
        beq     mfcls_check
        cmp     #TOK_INCVAR
        beq     mfcls_check
        cmp     #TOK_DECVAR
        beq     mfcls_check
        cmp     #TOK_ADD_VAR_STORE
        beq     mfcls_check_dest
        cmp     #TOK_SUB_VAR_STORE
        beq     mfcls_check_dest
        jmp     mfcls_no
mfcls_call:
        ; A call can modify a variable limit/step through the callee.
        lda     mc_for_limit_is_var
        ora     mc_for_step_is_var
        beq     mfcls_no
        sec
        rts
mfcls_no:
        clc
        rts
mfcls_check:
        jsr     mc_for_varn0
        cmp     mc_for_limit_var
        bne     mfcls_no
        sec
        rts
mfcls_check_dest:
        clc
        lda     mc_w_ptr
        adc     #2
        sta     tmp1
        lda     mc_w_ptr+1
        adc     #0
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        cmp     mc_for_limit_var
        bne     mfcls_no
        sec
        rts

; Carry set if the current token can change the variable step.
mc_for_check_step_store:
        lda     mc_for_step_is_var
        beq     mfcss_no
        lda     mc_w_tok
        cmp     #TOK_CALL
        beq     mfcss_yes
        cmp     #TOK_USR_CALL
        beq     mfcss_yes
        cmp     #TOK_VAR_STORE
        beq     mfcss_check
        cmp     #TOK_VAR_STORE_0
        beq     mfcss_check
        cmp     #TOK_INCVAR
        beq     mfcss_check
        cmp     #TOK_DECVAR
        beq     mfcss_check
        cmp     #TOK_ADD_VAR_STORE
        beq     mfcss_check_dest
        cmp     #TOK_SUB_VAR_STORE
        beq     mfcss_check_dest
mfcss_no:
        clc
        rts
mfcss_yes:
        sec
        rts
mfcss_check:
        jsr     mc_for_varn0
        cmp     mc_for_step_var
        bne     mfcss_no
        sec
        rts
mfcss_check_dest:
        clc
        lda     mc_w_ptr
        adc     #2
        sta     tmp1
        lda     mc_w_ptr+1
        adc     #0
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        cmp     mc_for_step_var
        bne     mfcss_no
        sec
        rts

; Read operand-0 word into tmp2/tmp3.
mc_for_word0:
        clc
        lda     mc_w_ptr
        adc     #1
        sta     tmp1
        lda     mc_w_ptr+1
        adc     #0
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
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
        sec
        lda     mc_ir_end
        sbc     #<__HEAP_RUN__
        sta     tmp2
        lda     mc_ir_end+1
        sbc     #>__HEAP_RUN__
        sta     tmp2+1
        lda     mc_for_body_off
        cmp     tmp2
        lda     mc_for_body_off+1
        sbc     tmp2+1
        bcs     mfl_no
        sec
        rts
mfl_no:
        clc
        rts

; Set target A to offset mc_for_body_off.
mc_for_set_label:
        cmp     label_count
        bcs     mfs_done
        jsr     mc_label_target_ptr
        ldy     #0
        lda     mc_for_body_off
        sta     (tmp1),y
        iny
        lda     mc_for_body_off+1
        sta     (tmp1),y
mfs_done:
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
        lda     mc_for_limit_is_var
        beq     for_test_word
        ; CMP_xx_V limitvar
        lda     mc_for_step
        bmi     :+
        lda     #TOK_CMP_GT_V
        bne     :++
:       lda     #TOK_CMP_LT_V
:       sta     mc_new_ir+2
        lda     mc_for_limit_var
        sta     mc_new_ir+3
        lda     mc_for_step
        bmi     :+
        lda     #TOK_BRANCH_NV1
        bne     :++
:       lda     #TOK_BRANCH_NV0
:       sta     mc_new_ir+4
        lda     mc_for_exit_label
        sta     mc_new_ir+5
        lda     #0
        sta     mc_new_ir+6
        lda     #7
        sta     mc_m_new_len
        rts
for_test_word:
        lda     mc_for_step
        bmi     :+
        lda     #TOK_CMP_GT_W
        bne     :++
:       lda     #TOK_CMP_LT_W
:       sta     mc_new_ir+2
        lda     mc_for_limit
        sta     mc_new_ir+3
        lda     mc_for_limit+1
        sta     mc_new_ir+4
        lda     mc_for_step
        bmi     :+
        lda     #TOK_BRANCH_NV1
        bne     :++
:       lda     #TOK_BRANCH_NV0
:       sta     mc_new_ir+5
        lda     mc_for_exit_label
        sta     mc_new_ir+6
        lda     #0
        sta     mc_new_ir+7
        lda     #8
        sta     mc_m_new_len
        rts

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
        jmp     for_next_jump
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
        jmp     for_next_jump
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
        jmp     for_next_jump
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
        sta     tmp2
        ldx     tmp2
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
        cmp     #IR_END
        bne     :+
        jsr     mc_sort_label_order
        rts
:       cmp     #IR_TOKEN
        bne     for_cleanup_next
        lda     mc_w_tok
        cmp     #TOK_FOR_VAR
        bne     for_cleanup_next
        lda     mc_w_off
        sta     mc_m_start
        clc
        adc     #2
        sta     mc_m_end
        lda     mc_w_off+1
        sta     mc_m_start+1
        adc     #0
        sta     mc_m_end+1
        lda     #0
        sta     mc_m_new_len
        jsr     mc_for_apply
        jmp     for_cleanup_markers
for_cleanup_next:
        jsr     mc_walk_next
        jmp     for_cleanup_loop

; Apply a range replacement.  mc_m_start/end and mc_new_ir/new_len set.
mc_for_apply:
        jsr     mc_apply_rule
        rts

;;; Carry set when the current body token may write the limit variable.
mc_for_check_write:
        lda     mc_w_tok
        cmp     #TOK_CALL
        bne     :+
        sec
        rts
:
        ldx     mc_w_tok
        lda     mc_tok_varn0,x
        cmp     #$FF
        beq     for_wcheck_v1
        jsr     mc_cp_get_varn
        cmp     mc_for_check_var
        bne     for_wcheck_v1
        lda     mc_w_tok
        cmp     #TOK_VAR_STORE
        beq     for_wcheck_yes
        cmp     #TOK_VAR_STORE_0
        beq     for_wcheck_yes
        cmp     #TOK_INCVAR
        beq     for_wcheck_yes
        cmp     #TOK_DECVAR
        beq     for_wcheck_yes
        cmp     #TOK_DIM
        beq     for_wcheck_yes
        cmp     #TOK_VAR_ADDR
        beq     for_wcheck_yes
        cmp     #TOK_VAR_SADDR
        beq     for_wcheck_yes
for_wcheck_v1:
        lda     mc_w_tok
        cmp     #TOK_ADD_VAR_STORE
        beq     :+
        cmp     #TOK_SUB_VAR_STORE
        bne     for_wcheck_no
:       ldx     mc_w_tok
        lda     mc_tok_varn1,x
        cmp     #$FF
        beq     for_wcheck_no
        jsr     mc_cp_get_varn
        cmp     mc_for_check_var
        beq     for_wcheck_yes
for_wcheck_no:
        clc
        rts
for_wcheck_yes:
        sec
        rts

mc_for_rewrite:
for_scan:
        jsr     mc_walk_first
for_loop:
        cmp     #IR_END
        bne     :+
        jmp     for_cleanup_markers
:       cmp     #IR_TOKEN
        beq     :+
        jmp     for_next
:       lda     mc_w_tok
        cmp     #TOK_FOR_VAR
        beq     for_candidate
for_next:
        jsr     mc_walk_next
        jmp     for_loop

for_skip_nested:
        clc
        lda     mc_for_marker
        adc     #2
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
        sta     mc_for_cleanup_overflow
        lda     mc_w_off
        sta     mc_for_marker
        lda     mc_w_off+1
        sta     mc_for_marker+1
        ; VAR_ADDR v
        jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     :+
        jmp     for_next
:
        lda     mc_w_tok
        cmp     #TOK_VAR_ADDR
        beq     :+
        jmp     for_next
:
        jsr     mc_for_varn0
        sta     mc_for_var
        ; init value token
        jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     :+
        jmp     for_next
:
        lda     mc_w_off
        sta     mc_for_value_off
        lda     mc_w_off+1
        sta     mc_for_value_off+1
        lda     mc_w_tok
        cmp     #TOK_PUSH
        bne     for_val_regular
        ; Zero init is PUSH + VAR_STORE_0; removed with the prefix.
        lda     #0
        sta     mc_for_has_value
        lda     #5
        sta     mc_for_prefix_len
        jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     :+
        jmp     for_next
:       lda     mc_w_tok
        cmp     #TOK_VAR_STORE_0
        beq     :+
        ; Plain PUSH followed by a complex init expression: the PUSH is the
        ; FOR address marker, not a value.  Keep prefix_len=5 so it is removed
        ; with the FOR_VAR/VAR_ADDR prefix, and scan the expression.
        jmp     for_init_complex_ready
:       jsr     mc_for_varn0
        cmp     mc_for_var
        beq     :+
        jmp     for_next
:       clc
        lda     mc_w_off
        adc     #2
        sta     mc_for_init_end
        lda     mc_w_off+1
        adc     #0
        sta     mc_for_init_end+1
        jmp     for_init_done
for_val_regular:
        lda     #1
        sta     mc_for_has_value
        lda     #4
        sta     mc_for_prefix_len
        lda     mc_w_tok
        cmp     #TOK_PUSH_0
        beq     for_val_0
        cmp     #TOK_PUSH_1
        beq     for_val_1
        cmp     #TOK_PUSH_BYTE
        beq     for_val_byte
        cmp     #TOK_PUSH_NUM
        beq     for_val_num
        cmp     #TOK_PUSH_VAR_LOAD
        beq     for_val_var
        ; A more complex init expression, e.g. FOR K=I+Prime: scan for the
        ; final store to the loop variable and keep the expression intact.
        jmp     for_init_complex
for_val_0:
        lda     #TOK_0
        jmp     for_val_set
for_val_1:
        lda     #TOK_1
        jmp     for_val_set
for_val_byte:
        lda     #TOK_BYTE
        jmp     for_val_set
for_val_num:
        lda     #TOK_NUM
        jmp     for_val_set
for_val_var:
        lda     #TOK_VAR_LOAD
for_val_set:
        sta     mc_for_value_tok
        ; VAR_STORE v
        jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     :+
        jmp     for_next
:
        lda     mc_w_tok
        cmp     #TOK_VAR_STORE
        beq     :+
        ; Fused push followed by a longer init expression: keep the value
        ; token and scan the rest of the expression for the final store.
        jmp     for_init_complex_ready
:
        jsr     mc_for_varn0
        cmp     mc_for_var
        beq     :+
        jmp     for_init_complex_ready
:
        clc
        lda     mc_w_off
        adc     #2
        sta     mc_for_init_end
        lda     mc_w_off+1
        adc     #0
        sta     mc_for_init_end+1
        jmp     for_init_done

for_init_complex:
        lda     #0
        sta     mc_for_has_value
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
        bne     :+
        jmp     for_next
:       jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     for_init_complex_loop
        jmp     for_next
for_init_store:
        jsr     mc_for_varn0
        cmp     mc_for_var
        bne     for_init_complex_next
        clc
        lda     mc_w_off
        adc     #2
        sta     mc_for_init_end
        lda     mc_w_off+1
        adc     #0
        sta     mc_for_init_end+1
        jmp     for_init_done
for_init_addsub:
        jsr     mc_for_varn1
        cmp     mc_for_var
        bne     for_init_complex_next
        clc
        lda     mc_w_off
        adc     #3
        sta     mc_for_init_end
        lda     mc_w_off+1
        adc     #0
        sta     mc_for_init_end+1
        jmp     for_init_done
for_init_complex_next:
        jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     for_init_complex_loop
        jmp     for_next
for_init_done:
        ; constant or variable limit
        lda     #0
        sta     mc_for_limit_is_var
        jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     :+
        jmp     for_next
:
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
        jmp     for_lim_done
for_lim_1:
        lda     #1
        sta     mc_for_limit
        lda     #0
        sta     mc_for_limit+1
        jmp     for_lim_done
for_lim_byte:
        jsr     mc_for_word0
        lda     tmp2
        sta     mc_for_limit
        lda     #0
        sta     mc_for_limit+1
        jmp     for_lim_done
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
        jmp     for_lim_done
:       jmp     for_next
for_lim_done:
        ; step push: constant or variable
        lda     #0
        sta     mc_for_step_is_var
        jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     :+
        jmp     for_next
:
        lda     mc_w_tok
        cmp     #TOK_PUSH_1
        beq     for_step_p1
        cmp     #TOK_PUSH_BYTE
        beq     for_step_byte
        cmp     #TOK_PUSH_NUM
        beq     for_step_num
        cmp     #TOK_PUSH_VAR_LOAD
        beq     for_step_var
        jmp     for_next
for_step_var:
        jsr     mc_for_varn0
        cmp     mc_for_var
        beq     :+
        sta     mc_for_step_var
        lda     #1
        sta     mc_for_step_is_var
        jmp     for_step_done
:       jmp     for_next
for_step_p1:
        lda     #1
        sta     mc_for_step_val
        lda     #0
        sta     mc_for_step_val+1
        lda     #1
        sta     mc_for_step
        jmp     for_step_done
for_step_byte:
        jsr     mc_for_word0
        lda     tmp2
        beq     :+
        sta     mc_for_step_val
        lda     #0
        sta     mc_for_step_val+1
        lda     #1
        sta     mc_for_step
        jmp     for_step_done
:       jmp     for_next
for_step_num:
        jsr     mc_for_word0
        lda     tmp2
        ora     tmp3
        beq     :+
        lda     tmp2
        sta     mc_for_step_val
        lda     tmp3
        sta     mc_for_step_val+1
        lda     #1
        sta     mc_for_step
        bit     tmp3
        bpl     :+
        lda     #$FF
        sta     mc_for_step
        jmp     for_step_done
:       jmp     for_next
for_step_done:
        ; FOR
        jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     :+
        jmp     for_next
:
        lda     mc_w_tok
        cmp     #TOK_FOR
        beq     :+
        jmp     for_next
:
        ; CNJUMP exit label
        jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     :+
        jmp     for_next
:
        lda     mc_w_tok
        cmp     #TOK_CNJUMP
        beq     :+
        jmp     for_next
:
        jsr     mc_for_word0
        lda     tmp2
        sta     mc_for_exit_label
        lda     tmp3
        beq     :+
        jmp     for_next
:
        ; Find the matching FOR_NEXT.  Nested loops are handled inside-out:
        ; skip this outer candidate and let a later pass rewrite the inner
        ; loop first.
for_find_next:
        jsr     mc_walk_next
        cmp     #IR_END
        bne     :+
        jmp     for_next
:
        cmp     #IR_TOKEN
        bne     for_find_next
        lda     mc_w_tok
        jsr     mc_for_check_limit_store
        bcc     :+
        jmp     for_next
:       lda     mc_w_tok
        jsr     mc_for_check_step_store
        bcc     :+
        jmp     for_next
:       lda     mc_w_tok
        cmp     #TOK_FOR
        bne     for_not_for
        jmp     for_skip_nested
for_not_for:
        cmp     #TOK_FOR_EXIT
        bne     for_not_exit
        lda     mc_for_cleanup_overflow
        bne     for_find_next
        lda     mc_for_cleanup_count
        cmp     #32
        bcs     for_cleanup_full
        asl
        sta     tmp1
        lda     #0
        sta     tmp1+1
        rol     tmp1+1
        clc
        lda     #<mc_for_cleanup
        adc     tmp1
        sta     tmp1
        lda     #>mc_for_cleanup
        adc     tmp1+1
        sta     tmp1+1
        ldy     #0
        lda     mc_w_off
        sta     (tmp1),y
        iny
        lda     mc_w_off+1
        sta     (tmp1),y
        inc     mc_for_cleanup_count
        jmp     for_find_next
for_cleanup_full:
        lda     #1
        sta     mc_for_cleanup_overflow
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
        cmp     #IR_TOKEN
        beq     :+
        jmp     for_next
:
        lda     mc_w_tok
        cmp     #TOK_CJUMP
        beq     :+
        jmp     for_next
:
        jsr     mc_for_word0
        lda     tmp2
        sta     mc_for_body_label
        lda     tmp3
        beq     :+
        jmp     for_next
:
        ; skip optional labels to the FOR_EXIT
for_skip_exit_labels:
        jsr     mc_walk_next
        cmp     #IR_LABEL
        beq     for_skip_exit_labels
        cmp     #IR_TOKEN
        beq     :+
        jmp     for_next
:
        lda     mc_w_tok
        cmp     #TOK_FOR_EXIT
        beq     :+
        jmp     for_next
:
        lda     mc_w_off
        sta     mc_for_exit_off
        lda     mc_w_off+1
        sta     mc_for_exit_off+1
        ; resolve body/exit offsets
        lda     mc_for_body_label
        jsr     mc_for_label_off
        bcs     :+
        jmp     for_next
:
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
        jmp     for_next
:
        ; exit label offset
        lda     mc_for_exit_label
        jsr     mc_for_label_off
        bcs     :+
        jmp     for_next
:
        ; exit must be after next
        lda     mc_for_body_off
        cmp     mc_for_next_off
        lda     mc_for_body_off+1
        sbc     mc_for_next_off+1
        bcs     :+
        jmp     for_next
:
        ; header length = test_off - init_end, 1..31
        sec
        lda     mc_for_test_off
        sbc     mc_for_init_end
        sta     tmp2
        lda     mc_for_test_off+1
        sbc     mc_for_init_end+1
        beq     :+
        jmp     for_next
:
        lda     tmp2
        bne     :+
        jmp     for_next
:
        cmp     #32
        bcc     :+
        jmp     for_next
:

        lda     mc_for_cleanup_overflow
        beq     :+
        jmp     for_next
:
        ; --- rewrites ---
        ; 0) remove RETURN cleanup FOR_EXIT tokens
        lda     mc_for_cleanup_count
        beq     for_no_cleanup
        sta     mc_for_cleanup_idx
for_cleanup_del_loop:
        dec     mc_for_cleanup_idx
        lda     mc_for_cleanup_idx
        asl
        sta     tmp1
        lda     #0
        sta     tmp1+1
        rol     tmp1+1
        clc
        lda     #<mc_for_cleanup
        adc     tmp1
        sta     tmp1
        lda     #>mc_for_cleanup
        adc     tmp1+1
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        sta     mc_m_start
        sta     mc_m_end
        iny
        lda     (tmp1),y
        sta     mc_m_start+1
        sta     mc_m_end+1
        inc     mc_m_end
        bne     :+
        inc     mc_m_end+1
:       lda     #0
        sta     mc_m_new_len
        jsr     mc_for_apply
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
        jsr     mc_for_apply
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
        jsr     mc_for_apply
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
        jsr     mc_for_apply
        ; 3b) body label points at the test start
        lda     mc_for_init_end
        sta     mc_for_body_off
        lda     mc_for_init_end+1
        sta     mc_for_body_off+1
        lda     mc_for_body_label
        jsr     mc_for_set_label
        ; 4) convert init push to value token
        lda     mc_for_has_value
        beq     for_no_value
        lda     mc_for_value_off
        clc
        adc     #<__HEAP_RUN__
        sta     tmp1
        lda     mc_for_value_off+1
        adc     #>__HEAP_RUN__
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
        jsr     mc_for_apply
        jsr     mc_sort_label_order
        jmp     for_scan
.export mc_for_rewrite

;----------------------------------------------------------------------
; Remove redundant PUSH_SADDR/POP_SADDR pairs.  Mirrors the host
; remove_saddr_saves() linear pass.  Up to 128 deletions; larger programs
; keep all saves and are handled in a later pass.
;----------------------------------------------------------------------
; Append the current item offset to the deletion list.
mc_saddr_add_del:
        lda     mc_saddr_overflow
        bne     :+
        lda     mc_saddr_count
        cmp     #128
        bcs     mc_saddr_set_overflow
        asl
        sta     tmp1
        lda     #0
        sta     tmp1+1
        rol     tmp1+1
        clc
        lda     #<mc_saddr_del
        adc     tmp1
        sta     tmp1
        lda     #>mc_saddr_del
        adc     tmp1+1
        sta     tmp1+1
        ldy     #0
        lda     mc_w_off
        sta     (tmp1),y
        iny
        lda     mc_w_off+1
        sta     (tmp1),y
        inc     mc_saddr_count
:       rts
mc_saddr_set_overflow:
        lda     #1
        sta     mc_saddr_overflow
        rts

mc_remove_saddr_saves:
        lda     #0
        sta     mc_saddr_sp
        sta     mc_saddr_count
        sta     mc_saddr_overflow
        sta     mc_saddr_live_state
        jsr     mc_walk_first
saddr_loop:
        cmp     #IR_END
        bne     :+
        jmp     saddr_done
:       cmp     #IR_LABEL
        bne     :+
        lda     #0
        sta     mc_saddr_live_state
        jmp     saddr_next
:       cmp     #IR_TOKEN
        beq     :+
        jmp     saddr_next
:
        ; live=false tokens
        lda     mc_w_tok
        cmp     #TOK_POKE
        beq     saddr_clear
        cmp     #TOK_DPOKE
        beq     saddr_clear
        cmp     #TOK_NUM_POKE
        beq     saddr_clear
        cmp     #TOK_BYTE_POKE
        beq     saddr_clear
        cmp     #TOK_COPY_STR
        beq     saddr_clear
        cmp     #TOK_INC
        beq     saddr_clear
        cmp     #TOK_DEC
        beq     saddr_clear
        cmp     #TOK_END
        beq     saddr_clear
        ; live=true tokens
        cmp     #TOK_SADDR
        beq     saddr_set
        cmp     #TOK_VAR_SADDR
        beq     saddr_set
        cmp     #TOK_ADD_VAR_SADDR
        beq     saddr_set
        cmp     #TOK_PUSH_SADDR
        beq     saddr_push
        cmp     #TOK_POP_SADDR
        beq     saddr_pop
        jmp     saddr_next
saddr_clear:
        lda     #0
        sta     mc_saddr_live_state
        jmp     saddr_next
saddr_set:
        lda     #1
        sta     mc_saddr_live_state
        jmp     saddr_next
saddr_push:
        lda     mc_saddr_overflow
        bne     saddr_push_keep
        lda     mc_saddr_sp
        cmp     #128
        bcs     saddr_push_overflow
        tax
        lda     mc_saddr_live_state
        sta     mc_saddr_live,x
        inc     mc_saddr_sp
        bne     :+
saddr_push_overflow:
        lda     #1
        sta     mc_saddr_overflow
        jmp     saddr_push_keep
:       lda     mc_saddr_live_state
        bne     saddr_push_keep
        jsr     mc_saddr_add_del
saddr_push_keep:
        lda     #0
        sta     mc_saddr_live_state
        jmp     saddr_next
saddr_pop:
        lda     mc_saddr_overflow
        bne     saddr_next
        lda     mc_saddr_sp
        beq     saddr_pop_empty
        dec     mc_saddr_sp
        tax
        lda     mc_saddr_live,x
        sta     mc_saddr_live_state
        bne     saddr_next
        jsr     mc_saddr_add_del
        jmp     saddr_next
saddr_pop_empty:
        lda     #0
        sta     mc_saddr_live_state
saddr_next:
        jsr     mc_walk_next
        jmp     saddr_loop
saddr_done:
        lda     mc_saddr_overflow
        ora     mc_saddr_count
        beq     saddr_return
        lda     mc_saddr_overflow
        bne     saddr_return
        lda     mc_saddr_count
        sta     mc_saddr_idx
saddr_del_loop:
        dec     mc_saddr_idx
        lda     mc_saddr_idx
        asl
        sta     tmp1
        lda     #0
        sta     tmp1+1
        rol     tmp1+1
        clc
        lda     #<mc_saddr_del
        adc     tmp1
        sta     tmp1
        lda     #>mc_saddr_del
        adc     tmp1+1
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        sta     mc_m_start
        sta     mc_m_end
        iny
        lda     (tmp1),y
        sta     mc_m_start+1
        sta     mc_m_end+1
        inc     mc_m_end
        bne     :+
        inc     mc_m_end+1
:       lda     #0
        sta     mc_m_new_len
        jsr     mc_apply_rule
        lda     mc_saddr_idx
        bne     saddr_del_loop
saddr_return:
        rts
.export mc_remove_saddr_saves

;----------------------------------------------------------------------
; Remove one argument PUSH before each CALL and the matching first POP
; after the PROC label.  This needs no parameter table: the callee is
; recognized by a POP at its target.
;----------------------------------------------------------------------
; Read the CALL target label into tmp2; carry set on error.
mc_proc_read_target:
        clc
        lda     mc_w_ptr
        adc     #1
        sta     tmp1
        lda     mc_w_ptr+1
        adc     #0
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        sta     tmp2+1
        bne     :+
        lda     tmp2
        cmp     label_count
        bcs     :+
        clc
        rts
:       sec
        rts

; Set flags bit4 if label A is a code target whose first token is POP.
; Returns carry set when valid and mc_ret_off = target offset.
mc_proc_check_pop:
        cmp     label_count
        bcs     mpp_no
        jsr     mc_label_target_ptr
        ldy     #0
        lda     (tmp1),y
        sta     mc_ret_off
        iny
        lda     (tmp1),y
        sta     mc_ret_off+1
        iny
        lda     (tmp1),y
        bne     mpp_no
        sec
        lda     mc_ir_end
        sbc     #<__HEAP_RUN__
        sta     tmp2
        lda     mc_ir_end+1
        sbc     #>__HEAP_RUN__
        sta     tmp2+1
        lda     mc_ret_off
        cmp     tmp2
        lda     mc_ret_off+1
        sbc     tmp2+1
        bcs     mpp_no
        clc
        lda     mc_ret_off
        adc     #<__HEAP_RUN__
        sta     tmp1
        lda     mc_ret_off+1
        adc     #>__HEAP_RUN__
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        cmp     #TOK_POP
        bne     mpp_no
        sec
        rts
mpp_no:
        clc
        rts

; Append mc_proc_del_off to the deletion list, ignoring duplicates.
mc_proc_add_del:
        ldx     #0
        cpx     mc_proc_count
        beq     mpd_add
        lda     #<mc_proc_del
        sta     tmp1
        lda     #>mc_proc_del
        sta     tmp1+1
mpd_dup_loop:
        ldy     #0
        lda     (tmp1),y
        cmp     mc_proc_del_off
        bne     mpd_dup_next
        iny
        lda     (tmp1),y
        cmp     mc_proc_del_off+1
        beq     mpd_dup_done
mpd_dup_next:
        clc
        lda     tmp1
        adc     #2
        sta     tmp1
        lda     tmp1+1
        adc     #0
        sta     tmp1+1
        inx
        cpx     mc_proc_count
        bne     mpd_dup_loop
mpd_add:
        lda     mc_proc_count
        cmp     #128
        bcc     :+
        lda     #1
        sta     mc_proc_overflow
        rts
:
        asl
        sta     tmp1
        lda     #0
        sta     tmp1+1
        rol     tmp1+1
        clc
        lda     #<mc_proc_del
        adc     tmp1
        sta     tmp1
        lda     #>mc_proc_del
        adc     tmp1+1
        sta     tmp1+1
        ldy     #0
        lda     mc_proc_del_off
        sta     (tmp1),y
        iny
        lda     mc_proc_del_off+1
        sta     (tmp1),y
        inc     mc_proc_count
        rts
mpd_dup_done:
        rts

; Delete all listed items from the end.
mc_proc_delete_list:
        lda     mc_proc_count
        beq     mpd_done
        sta     mc_proc_idx
mpd_loop:
        dec     mc_proc_idx
        lda     mc_proc_idx
        asl
        sta     tmp1
        lda     #0
        sta     tmp1+1
        rol     tmp1+1
        clc
        lda     #<mc_proc_del
        adc     tmp1
        sta     tmp1
        lda     #>mc_proc_del
        adc     tmp1+1
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        sta     mc_m_start
        sta     mc_m_end
        iny
        lda     (tmp1),y
        sta     mc_m_start+1
        sta     mc_m_end+1
        inc     mc_m_end
        bne     :+
        inc     mc_m_end+1
:       lda     #0
        sta     mc_m_new_len
        jsr     mc_apply_rule
        lda     mc_proc_idx
        bne     mpd_loop
mpd_done:
        rts

mc_remove_proc_call_args:
        ; Clear the per-label call flags.
        ldx     #0
mpc_clear:
        cpx     label_count
        beq     mpc_cleared
        lda     #0
        sta     mc_proc_flags,x
        inx
        jmp     mpc_clear
mpc_cleared:
        lda     #0
        sta     mc_proc_prev_ok
        sta     mc_proc_overflow
        jsr     mc_walk_first
mpc_pass1:
        cmp     #IR_END
        bne     :+
        jmp     mpc_pass1_done
:       cmp     #IR_LABEL
        bne     :+
        lda     #0
        sta     mc_proc_prev_ok
        jmp     mpc_pass1_next
:       cmp     #IR_TOKEN
        beq     :+
        jmp     mpc_pass1_next
:
        lda     mc_w_tok
        cmp     #TOK_CALL
        bne     mpc_pass1_after
        jsr     mc_proc_read_target
        bcs     mpc_pass1_after
        ldx     tmp2
        lda     mc_proc_flags,x
        ora     #$01
        sta     mc_proc_flags,x
        lda     mc_proc_prev_ok
        beq     mpc_pass1_bad
        lda     mc_proc_flags,x
        ora     #$04
        sta     mc_proc_flags,x
        jmp     mpc_pass1_after
mpc_pass1_bad:
        lda     mc_proc_flags,x
        ora     #$02
        sta     mc_proc_flags,x
mpc_pass1_after:
        lda     mc_w_tok
        cmp     #TOK_PUSH
        beq     :+
        lda     #0
:       sta     mc_proc_prev_ok
        lda     mc_w_off
        sta     mc_proc_prev_off
        lda     mc_w_off+1
        sta     mc_proc_prev_off+1
mpc_pass1_next:
        jsr     mc_walk_next
        jmp     mpc_pass1
mpc_pass1_done:

        ; Schedule PUSH removals for calls that are all well formed.
        lda     #0
        sta     mc_proc_count
        sta     mc_proc_prev_ok
        jsr     mc_walk_first
mpc_pass2:
        cmp     #IR_END
        bne     :+
        jmp     mpc_pass2_done
:       cmp     #IR_LABEL
        bne     :+
        lda     #0
        sta     mc_proc_prev_ok
        jmp     mpc_pass2_next
:       cmp     #IR_TOKEN
        beq     :+
        jmp     mpc_pass2_next
:
        lda     mc_w_tok
        cmp     #TOK_CALL
        bne     mpc_pass2_after
        lda     mc_proc_prev_ok
        beq     mpc_pass2_after
        jsr     mc_proc_read_target
        bcs     mpc_pass2_after
        lda     tmp2
        sta     mc_proc_label
        ldx     tmp2
        lda     mc_proc_flags,x
        and     #$03
        cmp     #$01
        bne     mpc_pass2_after
        lda     mc_proc_flags,x
        and     #$04
        beq     mpc_pass2_after
        ; Check the callee prologue once.
        lda     mc_proc_flags,x
        and     #$10
        bne     mpc_pass2_have_pop
        lda     mc_proc_label
        jsr     mc_proc_check_pop
        bcc     mpc_pass2_bad
        ldx     mc_proc_label
        lda     mc_proc_flags,x
        ora     #$10
        sta     mc_proc_flags,x
mpc_pass2_have_pop:
        lda     mc_proc_prev_off
        sta     mc_proc_del_off
        lda     mc_proc_prev_off+1
        sta     mc_proc_del_off+1
        jsr     mc_proc_add_del
        jmp     mpc_pass2_after
mpc_pass2_bad:
        ldx     mc_proc_label
        lda     mc_proc_flags,x
        ora     #$02
        sta     mc_proc_flags,x
mpc_pass2_after:
        lda     mc_w_tok
        cmp     #TOK_PUSH
        beq     :+
        lda     #0
:       sta     mc_proc_prev_ok
        lda     mc_w_off
        sta     mc_proc_prev_off
        lda     mc_w_off+1
        sta     mc_proc_prev_off+1
mpc_pass2_next:
        jsr     mc_walk_next
        jmp     mpc_pass2
mpc_pass2_done:
        lda     mc_proc_overflow
        bne     mpc_abort
        jsr     mc_proc_delete_list

        ; Now collect the matching POPs; target offsets are up to date.
        lda     #0
        sta     mc_proc_count
        ldy     #0
mpc_pop_loop:
        cpy     mc_label_order_count
        beq     mpc_pop_done
        sty     tmp3
        lda     mc_label_order_base
        sta     tmp1
        lda     mc_label_order_base+1
        sta     tmp1+1
        lda     (tmp1),y
        tax
        lda     mc_proc_flags,x
        and     #$10
        beq     mpc_pop_next
        txa
        jsr     mc_proc_check_pop
        bcc     mpc_pop_next
        lda     mc_ret_off
        sta     mc_proc_del_off
        lda     mc_ret_off+1
        sta     mc_proc_del_off+1
        jsr     mc_proc_add_del
mpc_pop_next:
        ldy     tmp3
        iny
        jmp     mpc_pop_loop
mpc_pop_done:
        jsr     mc_proc_delete_list
mpc_abort:
        rts
.export mc_remove_proc_call_args

;----------------------------------------------------------------------
; MC constant propagation, ported from mc_propagate_constants().
; Runs before peephole and grows reads of eligible variables into constants.
;----------------------------------------------------------------------
mc_cp_clear:
        ldx     #0
        lda     #0
cp_clear_loop:
        cpx     var_count
        beq     cp_clear_done
        sta     mc_cp_flags,x
        sta     mc_cp_stores,x
        sta     mc_cp_store_lo,x
        sta     mc_cp_store_hi,x
        sta     mc_cp_val_lo,x
        sta     mc_cp_val_hi,x
        lda     #$FF
        sta     mc_cp_read_lo,x
        sta     mc_cp_read_hi,x
        lda     #0
        inx
        jmp     cp_clear_loop
cp_clear_done:
        rts

; A = varn; mark bad.
mc_cp_note_bad:
        cmp     var_count
        bcs     :+
        tax
        lda     mc_cp_flags,x
        ora     #$01
        sta     mc_cp_flags,x
:       rts

; A = varn; note a plain read at the current item.
mc_cp_note_read:
        cmp     var_count
        bcs     cpr_done
        tax
        lda     mc_w_off
        cmp     mc_cp_prefix
        lda     mc_w_off+1
        sbc     mc_cp_prefix+1
        bcs     cpr_done
        lda     mc_cp_read_lo,x
        cmp     #$FF
        bne     cpr_cmp
        lda     mc_cp_read_hi,x
        cmp     #$FF
        beq     cpr_set
cpr_cmp:
        lda     mc_w_off
        cmp     mc_cp_read_lo,x
        lda     mc_w_off+1
        sbc     mc_cp_read_hi,x
        bcs     cpr_done
cpr_set:
        lda     mc_w_off
        sta     mc_cp_read_lo,x
        lda     mc_w_off+1
        sta     mc_cp_read_hi,x
cpr_done:
        rts

; A = varn; store mc_cp_store_const/value at the current item.
mc_cp_note_store:
        cmp     var_count
        bcs     cps_done
        tax
        inc     mc_cp_stores,x
        bne     :+
        dec     mc_cp_stores,x
:       lda     mc_w_off
        sta     mc_cp_store_lo,x
        lda     mc_w_off+1
        sta     mc_cp_store_hi,x
        lda     mc_cp_store_const
        beq     cps_unknown
        lda     mc_cp_flags,x
        ora     #$02
        sta     mc_cp_flags,x
        lda     mc_cp_store_val
        sta     mc_cp_val_lo,x
        lda     mc_cp_store_val+1
        sta     mc_cp_val_hi,x
        rts
cps_unknown:
        lda     mc_cp_flags,x
        and     #$FD
        sta     mc_cp_flags,x
        lda     #0
        sta     mc_cp_val_lo,x
        sta     mc_cp_val_hi,x
cps_done:
        rts

; Read varn operand at offset A of the current token into A.
mc_cp_get_varn:
        sta     tmp2
        lda     #0
        sta     tmp2+1
        clc
        lda     mc_w_ptr
        adc     tmp2
        sta     tmp1
        lda     mc_w_ptr+1
        adc     tmp2+1
        sta     tmp1+1
        inc     tmp1
        bne     :+
        inc     tmp1+1
:       ldy     #0
        lda     (tmp1),y
        rts

; Determine whether the current VAR_STORE has a constant value.
; Returns carry set with mc_cp_store_val set.
mc_cp_store_value:
        lda     #0
        sta     mc_cp_store_const
        sta     mc_cp_store_val
        sta     mc_cp_store_val+1
        lda     mc_w_tok
        cmp     #TOK_VAR_STORE_0
        beq     cpv_zero
        lda     mc_cp_prev_tok
        cmp     #TOK_0
        beq     cpv_zero
        cmp     #TOK_1
        beq     cpv_one
        lda     mc_cp_prev_tok
        cmp     #TOK_BYTE
        beq     cpv_byte
        cmp     #TOK_NUM
        beq     cpv_word
cpv_no:
        clc
        rts
cpv_zero:
        lda     #1
        sta     mc_cp_store_const
        sec
        rts
cpv_one:
        lda     #1
        sta     mc_cp_store_const
        sta     mc_cp_store_val
        sec
        rts
cpv_byte:
        ; require prev_off + 2 == current item offset
        clc
        lda     mc_cp_prev_off
        adc     #2
        sta     tmp2
        lda     mc_cp_prev_off+1
        adc     #0
        sta     tmp2+1
        lda     tmp2
        cmp     mc_w_off
        bne     cpv_no
        lda     tmp2+1
        cmp     mc_w_off+1
        bne     cpv_no
        clc
        lda     mc_cp_prev_off
        adc     #<__HEAP_RUN__
        sta     tmp1
        lda     mc_cp_prev_off+1
        adc     #>__HEAP_RUN__
        sta     tmp1+1
        ldy     #1
        lda     (tmp1),y
        sta     mc_cp_store_val
        lda     #1
        sta     mc_cp_store_const
        sec
        rts
cpv_word:
        ; require prev_off + 3 == current item offset
        clc
        lda     mc_cp_prev_off
        adc     #3
        sta     tmp2
        lda     mc_cp_prev_off+1
        adc     #0
        sta     tmp2+1
        lda     tmp2
        cmp     mc_w_off
        bne     cpv_no
        lda     tmp2+1
        cmp     mc_w_off+1
        bne     cpv_no
        clc
        lda     mc_cp_prev_off
        adc     #<__HEAP_RUN__
        sta     tmp1
        lda     mc_cp_prev_off+1
        adc     #>__HEAP_RUN__
        sta     tmp1+1
        ldy     #1
        lda     (tmp1),y
        sta     mc_cp_store_val
        iny
        lda     (tmp1),y
        sta     mc_cp_store_val+1
        lda     #1
        sta     mc_cp_store_const
        sec
        rts

; Carry set when the current token is a control-flow barrier.
mc_cp_is_barrier:
        lda     mc_w_tok
        cmp     #TOK_END
        beq     cpb_yes
        cmp     #TOK_RET
        beq     cpb_yes
        cmp     #TOK_CRET
        beq     cpb_yes
        cmp     #TOK_CNRET
        beq     cpb_yes
        cmp     #TOK_CRET_Z
        beq     cpb_yes
        cmp     #TOK_CNRET_Z
        beq     cpb_yes
        cmp     #TOK_FOR
        beq     cpb_yes
        cmp     #TOK_FOR_NEXT
        beq     cpb_yes
        cmp     #TOK_FOR_EXIT
        beq     cpb_yes
        ldx     mc_w_tok
        lda     mc_tok_label_offset,x
        cmp     #$FF
        bne     cpb_yes
        clc
        rts
cpb_yes:
        sec
        rts

; A = varn; carry set when the variable can be replaced by its constant.
mc_cp_eligible:
        cmp     var_count
        bcs     cpe_no
        tax
        lda     mc_cp_flags,x
        and     #$03
        cmp     #$02
        bne     cpe_no
        lda     mc_cp_stores,x
        cmp     #1
        bne     cpe_no
        lda     mc_cp_store_lo,x
        cmp     mc_cp_prefix
        lda     mc_cp_store_hi,x
        sbc     mc_cp_prefix+1
        bcs     cpe_no
        lda     mc_cp_read_lo,x
        cmp     #$FF
        bne     :+
        lda     mc_cp_read_hi,x
        cmp     #$FF
        beq     cpe_yes
:       lda     mc_cp_read_lo,x
        cmp     mc_cp_store_lo,x
        lda     mc_cp_read_hi,x
        sbc     mc_cp_store_hi,x
        bcc     cpe_no
cpe_yes:
        lda     mc_cp_val_lo,x
        sta     tmp2
        lda     mc_cp_val_hi,x
        sta     tmp3
        sec
        rts
cpe_no:
        clc
        rts

; A = current token, varn offset in A?  Note: use mc_w_tok.
mc_const_prop:
        lda     var_count
        bne     :+
        rts
:       jsr     mc_cp_clear
        sec
        lda     mc_ir_end
        sbc     #<__HEAP_RUN__
        sta     mc_cp_prefix
        lda     mc_ir_end+1
        sbc     #>__HEAP_RUN__
        sta     mc_cp_prefix+1
        lda     #$FF
        sta     mc_cp_prev_tok
        sta     mc_cp_prev2_tok

        jsr     mc_walk_first
cp_scan_loop:
        cmp     #IR_END
        bne     :+
        jmp     cp_scan_done
:       cmp     #IR_LABEL
        beq     cp_scan_label
        cmp     #IR_TOKEN
        beq     cp_scan_token
        jmp     cp_scan_next
cp_scan_label:
        lda     #$FF
        sta     mc_cp_prev_tok
        sta     mc_cp_prev2_tok
        jmp     cp_scan_next
cp_scan_token:
        jsr     mc_cp_is_barrier
        bcc     :+
        lda     mc_w_off
        cmp     mc_cp_prefix
        lda     mc_w_off+1
        sbc     mc_cp_prefix+1
        bcs     :+
        lda     mc_w_off
        sta     mc_cp_prefix
        lda     mc_w_off+1
        sta     mc_cp_prefix+1
:
        ldx     mc_w_tok
        lda     mc_tok_varn0,x
        cmp     #$FF
        beq     cp_scan_advance

        ; Plain reads.
        lda     mc_w_tok
        cmp     #TOK_VAR_LOAD
        beq     cp_scan_read
        cmp     #TOK_PUSH_VAR_LOAD
        beq     cp_scan_read
        ; Stores.
        cmp     #TOK_VAR_STORE
        beq     cp_scan_store
        cmp     #TOK_VAR_STORE_0
        beq     cp_scan_store
        ; Ignored tokens.
        cmp     #TOK_VAR_USED
        beq     cp_scan_advance
        cmp     #TOK_FOR_VAR
        beq     cp_scan_advance
        ; Anything else with varn operands marks them bad.
        ldx     mc_w_tok
        lda     mc_tok_varn0,x
        cmp     #$FF
        beq     cp_scan_advance
        jsr     mc_cp_get_varn
        jsr     mc_cp_note_bad
        ldx     mc_w_tok
        lda     mc_tok_varn1,x
        cmp     #$FF
        beq     cp_scan_advance
        jsr     mc_cp_get_varn
        jsr     mc_cp_note_bad
        ldx     mc_w_tok
        lda     mc_tok_varn2,x
        cmp     #$FF
        beq     cp_scan_advance
        jsr     mc_cp_get_varn
        jsr     mc_cp_note_bad
        jmp     cp_scan_advance
cp_scan_read:
        ldx     mc_w_tok
        lda     mc_tok_varn0,x
        jsr     mc_cp_get_varn
        jsr     mc_cp_note_read
        jmp     cp_scan_advance
cp_scan_store:
        jsr     mc_cp_store_value
        ldx     mc_w_tok
        lda     mc_tok_varn0,x
        jsr     mc_cp_get_varn
        jsr     mc_cp_note_store
cp_scan_advance:
        ; shift previous-token tracking
        lda     mc_cp_prev_tok
        sta     mc_cp_prev2_tok
        lda     mc_cp_prev_off
        sta     mc_cp_prev2_off
        lda     mc_cp_prev_off+1
        sta     mc_cp_prev2_off+1
        lda     mc_w_tok
        sta     mc_cp_prev_tok
        lda     mc_w_off
        sta     mc_cp_prev_off
        lda     mc_w_off+1
        sta     mc_cp_prev_off+1
cp_scan_next:
        jsr     mc_walk_next
        jmp     cp_scan_loop
cp_scan_done:

        ; Rewrite eligible plain reads into constants.
        jsr     mc_walk_first
cp_rewrite_loop:
        cmp     #IR_END
        beq     cp_rewrite_done
        cmp     #IR_TOKEN
        bne     cp_rewrite_next
        lda     mc_w_tok
        cmp     #TOK_VAR_LOAD
        beq     cp_rewrite_read
        cmp     #TOK_PUSH_VAR_LOAD
        bne     cp_rewrite_next
cp_rewrite_read:
        lda     mc_w_tok
        ldx     mc_w_tok
        lda     mc_tok_varn0,x
        jsr     mc_cp_get_varn
        jsr     mc_cp_eligible
        bcc     cp_rewrite_next
        ldx     mc_w_tok
        lda     mc_tok_varn0,x
        lda     mc_w_tok
        cmp     #TOK_PUSH_VAR_LOAD
        beq     :+
        lda     #TOK_NUM
        bne     :++
:       lda     #TOK_PUSH_NUM
:       sta     mc_new_ir
        lda     tmp2
        sta     mc_new_ir+1
        lda     tmp3
        sta     mc_new_ir+2
        lda     #3
        sta     mc_m_new_len
        lda     mc_w_off
        sta     mc_m_start
        lda     mc_w_off+1
        sta     mc_m_start+1
        clc
        lda     mc_w_off
        adc     #2
        sta     mc_m_end
        lda     mc_w_off+1
        adc     #0
        sta     mc_m_end+1
        jsr     mc_apply_rule
        bcc     cp_rewrite_next
        clc
        lda     mc_m_start
        adc     #3
        tax
        lda     mc_m_start+1
        adc     #0
        jsr     mc_walk_seek
        jmp     cp_rewrite_loop
cp_rewrite_next:
        jsr     mc_walk_next
        jmp     cp_rewrite_loop
cp_rewrite_done:
        rts
.export mc_const_prop

;----------------------------------------------------------------------
; Rebuild the label-reference table from the IR after peephole.  Label
; operands contain label numbers, so moving, dropping or changing a label
; is just a normal token rewrite; this pass finds the final patch offsets.
; Returns carry set if the rebuilt table would exceed the parser's original
; reference capacity.
;----------------------------------------------------------------------
mc_rebuild_refs:
        lda     #0
        sta     mc_ref_count
        sta     mc_ref_count+1
        jsr     mc_walk_first
rebuild_ref_loop:
        cmp     #IR_END
        bne     :+
        jmp     rebuild_ref_done
:       cmp     #IR_TOKEN
        beq     :+
        jmp     rebuild_ref_next
:       ldx     mc_w_tok
        lda     mc_tok_label_offset,x
        cmp     #$FF
        bne     :+
        jmp     rebuild_ref_next
:

        ; capacity check
        lda     mc_ref_count
        cmp     mc_ref_limit
        lda     mc_ref_count+1
        sbc     mc_ref_limit+1
        bcc     :+
        jmp     rebuild_ref_overflow
:

        ; patch = mc_w_off + 1 + label operand offset
        lda     mc_tok_label_offset,x
        sta     tmp2
        lda     #0
        sta     tmp2+1
        clc
        lda     mc_w_off
        adc     tmp2
        sta     mc_ref_patch
        lda     mc_w_off+1
        adc     tmp2+1
        sta     mc_ref_patch+1
        inc     mc_ref_patch
        bne     :+
        inc     mc_ref_patch+1
:

        ; label number = word at mc_w_ptr + 1 + offset
        clc
        lda     mc_w_ptr
        adc     tmp2
        sta     tmp1
        lda     mc_w_ptr+1
        adc     tmp2+1
        sta     tmp1+1
        inc     tmp1
        bne     :+
        inc     tmp1+1
:
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        sta     tmp2+1

        ; destination = ref_base + count * 3
        lda     mc_ref_count
        sta     tmp1
        lda     mc_ref_count+1
        sta     tmp1+1
        asl     tmp1
        rol     tmp1+1
        clc
        lda     tmp1
        adc     mc_ref_count
        sta     tmp1
        lda     tmp1+1
        adc     mc_ref_count+1
        sta     tmp1+1
        clc
        lda     mc_ref_base
        adc     tmp1
        sta     tmp3
        lda     mc_ref_base+1
        adc     tmp1+1
        sta     tmp3+1

        ldy     #0
        lda     mc_ref_patch
        sta     (tmp3),y
        iny
        lda     mc_ref_patch+1
        sta     (tmp3),y
        iny
        lda     tmp2
        sta     (tmp3),y
        inc     mc_ref_count
        bne     rebuild_ref_next
        inc     mc_ref_count+1
rebuild_ref_next:
        jsr     mc_walk_next
        jmp     rebuild_ref_loop
rebuild_ref_done:
        clc
        rts
rebuild_ref_overflow:
        sec
        rts
.export mc_rebuild_refs

;----------------------------------------------------------------------
; Drop code labels that no IR reference uses.  Target slots are not
; compacted; unused entries are marked undefined ($FE), so label numbers in
; the IR stay valid.
;----------------------------------------------------------------------
mc_remove_unused_labels:
        ; Clear the used bit in every target kind.
        ldx     #0
unused_clear_loop:
        cpx     label_count
        beq     unused_clear_done
        txa
        jsr     mc_label_target_ptr
        ldy     #2
        lda     (tmp1),y
        and     #$7F
        sta     (tmp1),y
        inx
        jmp     unused_clear_loop
unused_clear_done:

        ; Mark targets referenced by the rebuilt reference table.
        lda     mc_ref_base
        sta     tmp1
        lda     mc_ref_base+1
        sta     tmp1+1
        lda     mc_ref_count
        sta     tmp2
        lda     mc_ref_count+1
        sta     tmp2+1
unused_ref_loop:
        lda     tmp2
        ora     tmp2+1
        beq     unused_ref_done
        ldy     #2
        lda     tmp1
        sta     move_source
        lda     tmp1+1
        sta     move_source+1
        lda     (tmp1),y
        jsr     mc_label_target_ptr
        ldy     #2
        lda     (tmp1),y
        ora     #$80
        sta     (tmp1),y
        clc
        lda     move_source
        adc     #3
        sta     tmp1
        lda     move_source+1
        adc     #0
        sta     tmp1+1
        lda     tmp2
        bne     :+
        dec     tmp2+1
:       dec     tmp2
        jmp     unused_ref_loop
unused_ref_done:

        ; Remove unreferenced code labels; clear the used bit on the rest.
        ldx     #0
unused_drop_loop:
        cpx     label_count
        beq     unused_drop_done
        txa
        jsr     mc_label_target_ptr
        ldy     #2
        lda     (tmp1),y
        cmp     #$80
        bcc     :+
        and     #$7F
        sta     (tmp1),y
        jmp     unused_drop_next
:       cmp     #0
        bne     unused_drop_next
        lda     #$FE
        sta     (tmp1),y
unused_drop_next:
        inx
        jmp     unused_drop_loop
unused_drop_done:
        jsr     mc_rebuild_label_order
        rts
.export mc_remove_unused_labels

;----------------------------------------------------------------------
; Action dispatch for the small ported subset.  Handlers build bytes into
; mc_new_ir and set mc_m_new_len.
;----------------------------------------------------------------------
mc_action_build:
        lda     #0
        sta     mc_m_new_len
        ldy     #0
action_lookup:
        lda     mc_action_rules,y
        beq     action_fail
        cmp     mc_m_rule
        beq     action_found
        iny
        iny
        jmp     action_lookup
action_found:
        iny
        lda     mc_action_rules,y
        asl
        tay
        lda     mc_action_handlers,y
        sta     tmp1
        lda     mc_action_handlers+1,y
        sta     tmp1+1
        jmp     (tmp1)

action_fail:
        clc
        rts

; TOK_BYTE x -> TOK_NUM x
action_expand_byte:
        lda     #1
        sta     mc_new_ir
        lda     mc_cap_lo
        sta     mc_new_ir+1
        lda     #0
        sta     mc_new_ir+2
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; TOK_1 -> TOK_NUM 1
action_expand_1:
        lda     #1
        sta     mc_new_ir
        sta     mc_new_ir+1
        lda     #0
        sta     mc_new_ir+2
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; TOK_0 -> TOK_NUM 0
action_expand_0:
        lda     #1
        sta     mc_new_ir
        lda     #0
        sta     mc_new_ir+1
        sta     mc_new_ir+2
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; TOK_NUM x TOK_PUSH TOK_NUM y TOK_ADD -> TOK_NUM (x+y)
action_add_num:
        clc
        lda     mc_cap_lo
        adc     mc_cap_lo+1
        sta     mc_new_ir+1
        lda     mc_cap_hi
        adc     mc_cap_hi+1
        sta     mc_new_ir+2
        lda     #1
        sta     mc_new_ir
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; TOK_NUM x TOK_SUB -> TOK_NUM (65536-x) TOK_ADD
action_sub_neg:
        sec
        lda     #0
        sbc     mc_cap_lo
        sta     mc_new_ir+1
        lda     #0
        sbc     mc_cap_hi
        sta     mc_new_ir+2
        lda     #1
        sta     mc_new_ir
        lda     #22
        sta     mc_new_ir+3
        lda     #4
        sta     mc_m_new_len
        sec
        rts

; Append the captured %e span to mc_new_ir.
action_append_span:
        sec
        lda     mc_m_span_end
        sbc     mc_m_span_start
        sta     tmp1
        lda     mc_m_span_end+1
        sbc     mc_m_span_start+1
        sta     tmp1+1
        clc
        lda     mc_m_new_len
        adc     tmp1
        sta     tmp2
        lda     #0
        adc     tmp1+1
        bne     action_span_fail
        lda     tmp2
        cmp     #128
        bcs     action_span_fail
        lda     mc_m_span_start
        clc
        adc     #<__HEAP_RUN__
        sta     move_source
        lda     mc_m_span_start+1
        adc     #>__HEAP_RUN__
        sta     move_source+1
        lda     #<mc_new_ir
        clc
        adc     mc_m_new_len
        sta     move_dest
        lda     #>mc_new_ir
        adc     #0
        sta     move_dest+1
        ldy     #0
action_span_copy:
        cpy     tmp1
        beq     action_span_done_low
        lda     (move_source),y
        sta     (move_dest),y
        iny
        bne     action_span_copy
        inc     move_source+1
        inc     move_dest+1
        jmp     action_span_copy
action_span_done_low:
        lda     tmp1+1
        beq     action_span_done
        ; Long spans are not used by the ported rules; fail if high != 0.
action_span_fail:
        clc
        rts
action_span_done:
        lda     tmp2
        sta     mc_m_new_len
        sec
        rts

; NUM x NEG -> NUM -x
action_neg:
        sec
        lda     #0
        sbc     mc_cap_lo
        sta     mc_new_ir+1
        lda     #0
        sbc     mc_cap_hi
        sta     mc_new_ir+2
        lda     #1
        sta     mc_new_ir
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; NUM x USHL -> NUM 2x
action_ushl:
        clc
        lda     mc_cap_lo
        adc     mc_cap_lo
        sta     mc_new_ir+1
        lda     mc_cap_hi
        adc     mc_cap_hi
        sta     mc_new_ir+2
        lda     #1
        sta     mc_new_ir
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; NUM x SHL8 -> NUM x*256
action_shl8:
        lda     #1
        sta     mc_new_ir
        lda     #0
        sta     mc_new_ir+1
        lda     mc_cap_lo
        sta     mc_new_ir+2
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; NUM x PUSH NUM y SUB -> NUM x-y
action_sub:
        sec
        lda     mc_cap_lo
        sbc     mc_cap_lo+1
        sta     mc_new_ir+1
        lda     mc_cap_hi
        sbc     mc_cap_hi+1
        sta     mc_new_ir+2
        lda     #1
        sta     mc_new_ir
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; NUM x PUT -> BYTE_PUT x
action_put:
        lda     #TOK_BYTE_PUT
        sta     mc_new_ir
        lda     mc_cap_lo
        sta     mc_new_ir+1
        lda     #2
        sta     mc_m_new_len
        sec
        rts

; NUM x PUSH NUM y BIT_AND/OR/EXOR -> NUM (x op y)
action_and:
        lda     mc_cap_lo
        and     mc_cap_lo+1
        sta     mc_new_ir+1
        lda     mc_cap_hi
        and     mc_cap_hi+1
        sta     mc_new_ir+2
        jmp     action_bit_done
action_or:
        lda     mc_cap_lo
        ora     mc_cap_lo+1
        sta     mc_new_ir+1
        lda     mc_cap_hi
        ora     mc_cap_hi+1
        sta     mc_new_ir+2
        jmp     action_bit_done
action_xor:
        lda     mc_cap_lo
        eor     mc_cap_lo+1
        sta     mc_new_ir+1
        lda     mc_cap_hi
        eor     mc_cap_hi+1
        sta     mc_new_ir+2
action_bit_done:
        lda     #1
        sta     mc_new_ir
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; NUM x COMP_0 -> NUM (x != 0)
action_comp0:
        lda     mc_cap_lo
        ora     mc_cap_hi
        beq     :+
        lda     #1
        bne     :++
:       lda     #0
:       sta     mc_new_ir+1
        lda     #0
        sta     mc_new_ir+2
        lda     #1
        sta     mc_new_ir
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; NUM x GT L_NOT -> NUM (x+1) LT (with 32637 overflow special case)
action_gt_not:
        lda     mc_cap_lo
        cmp     #<32637
        bne     :+
        lda     mc_cap_hi
        cmp     #>32637
        beq     action_overflow_bool
:       clc
        lda     mc_cap_lo
        adc     #1
        sta     mc_new_ir+1
        lda     mc_cap_hi
        adc     #0
        sta     mc_new_ir+2
        lda     #TOK_LT
        sta     mc_new_ir+3
        jmp     action_num_cmp

; NUM x LT L_NOT -> NUM (x-1) GT (with -32768 overflow special case)
action_lt_not:
        lda     mc_cap_lo
        cmp     #$00
        bne     :+
        lda     mc_cap_hi
        cmp     #$80
        beq     action_overflow_bool
:       sec
        lda     mc_cap_lo
        sbc     #1
        sta     mc_new_ir+1
        lda     mc_cap_hi
        sbc     #0
        sta     mc_new_ir+2
        lda     #TOK_GT
        sta     mc_new_ir+3
action_num_cmp:
        lda     #1
        sta     mc_new_ir
        lda     #4
        sta     mc_m_new_len
        sec
        rts

action_overflow_bool:
        lda     #1
        sta     mc_new_ir
        sta     mc_new_ir+1
        lda     #0
        sta     mc_new_ir+2
        lda     #TOK_BIT_OR
        sta     mc_new_ir+3
        lda     #TOK_COMP_0
        sta     mc_new_ir+4
        lda     #5
        sta     mc_m_new_len
        sec
        rts

; Common result writer: A/X -> NUM.
action_store_num:
        sta     mc_new_ir+1
        stx     mc_new_ir+2
        lda     #1
        sta     mc_new_ir
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; Compiler-only arithmetic wrappers.  These enter the runtime fixups after
; their interpreter-stack reads, so constant folding does not touch stack_l/h.

; tmp1/tmp1+1 = capture 0 (x), A/X = capture 1 (y).
do_mul:
        sta     tmp3
        lsr     tmp1+1
        ror     tmp1
        jsr     mul_fixup
        dec     sptr                 ; mul_fixup executed NEXT_INCSP
        rts

; A/X = capture 0 (dividend), tmp1/tmp1+1 = capture 1 (divisor).
do_divmod_setup:
        sta     tmp2
        stx     tmp2+1
        lda     tmp1
        ldx     tmp1+1
        ldy     #0
        cpx     #$80
        bcc     do_divmod_divisor_pos
        ldy     #$80
        jsr     neg_AX
do_divmod_divisor_pos:
        sta     tmp1
        stx     tmp1+1
        sty     divmod_sign
        lda     tmp2
        ldx     tmp2+1
        jmp     divmod_fixup

do_div:
        jsr     do_divmod_setup
        lda     tmp3
        ldx     tmp3+1
        bit     divmod_sign
        bpl     do_div_pos
        jsr     neg_AX
do_div_pos:
        rts

do_mod:
        jsr     do_divmod_setup
        ldx     tmp2+1
        bit     divmod_sign
        bvc     do_mod_pos
        jsr     neg_AX
do_mod_pos:
        rts

; NUM x PUSH NUM y MUL -> NUM x*y
action_mul:
        lda     mc_cap_lo
        sta     tmp1
        lda     mc_cap_hi
        sta     tmp1+1
        lda     mc_cap_lo+1
        ldx     mc_cap_hi+1
        jsr     do_mul
        jmp     action_store_num

; NUM x PUSH NUM y DIV -> NUM x/y
action_div:
        lda     mc_cap_lo+1
        ora     mc_cap_hi+1
        bne     action_div_nonzero
        ; host behavior for x/0: 1 when x < 0, -1 otherwise
        lda     mc_cap_hi
        bmi     action_div_negative_zero
        lda     #$FF
        ldx     #$FF
        jmp     action_store_num
action_div_negative_zero:
        lda     #1
        ldx     #0
        jmp     action_store_num
action_div_nonzero:
        lda     mc_cap_lo+1
        sta     tmp1
        lda     mc_cap_hi+1
        sta     tmp1+1
        lda     mc_cap_lo
        ldx     mc_cap_hi
        jsr     do_div
        jmp     action_store_num

; NUM x PUSH NUM y MOD -> NUM x%y
action_mod:
        lda     mc_cap_lo+1
        ora     mc_cap_hi+1
        bne     action_mod_nonzero
        lda     mc_cap_lo
        ldx     mc_cap_hi
        jmp     action_store_num
action_mod_nonzero:
        lda     mc_cap_lo+1
        sta     tmp1
        lda     mc_cap_hi+1
        sta     tmp1+1
        lda     mc_cap_lo
        ldx     mc_cap_hi
        jsr     do_mod
        jmp     action_store_num

;;; Side-effect helpers.

; Copy the matched range unchanged; used by state-tracking actions.
action_keep:
        sec
        lda     mc_m_end
        sbc     mc_m_start
        sta     mc_m_new_len
        clc
        lda     mc_m_start
        adc     #<__HEAP_RUN__
        sta     tmp1
        lda     mc_m_start+1
        adc     #>__HEAP_RUN__
        sta     tmp1+1
        ldy     #0
action_keep_loop:
        cpy     mc_m_new_len
        beq     action_keep_done
        lda     (tmp1),y
        sta     mc_new_ir,y
        iny
        bne     action_keep_loop
action_keep_done:
        sec
        rts

; TOK_CALL: default channel.
action_iochn_call:
        lda     #0
        sta     mc_state_ioch
        sta     mc_state_ioch_pending
        jmp     action_keep

; TOK_NUM x TOK_IOCHN: remember constant channel changes.
action_iochn_num:
        lda     mc_cap_lo
        cmp     mc_state_ioch
        bne     :+
        lda     #0
        sta     mc_m_new_len
        sec
        rts
:       sta     mc_state_ioch
        lda     #1
        sta     mc_state_ioch_pending
        jmp     action_keep

; TOK_IOCHN: an expression channel change is unknown unless it was just
; consumed with a preceding NUM.
action_iochn:
        lda     mc_state_ioch_pending
        beq     :+
        lda     #0
        sta     mc_state_ioch_pending
        jmp     action_keep
:       lda     #$FF
        sta     mc_state_ioch
        jmp     action_keep

; TOK_NUM x TOK_BYTE_POKE PRINT_COLOR in the main phase: drop a redundant
; constant color change, otherwise remember it.
action_main_color_num:
        lda     mc_cap_lo
        cmp     mc_state_color
        bne     :+
        lda     #0
        sta     mc_m_new_len
        sec
        rts
:       sta     mc_state_color
        lda     #1
        sta     mc_state_color_pending
        jmp     action_keep

; TOK_BYTE_POKE PRINT_COLOR in the main phase: pending color value is
; consumed, otherwise the color becomes unknown.
action_main_color:
        lda     mc_state_color_pending
        beq     :+
        lda     #0
        sta     mc_state_color_pending
        jmp     action_keep
:       lda     #$FF
        sta     mc_state_color
        jmp     action_keep

; TOK_NUM x TOK_BYTE_POKE PRINT_COLOR in the print-char phase: remember the
; color for following short strings.
action_print_color_num:
        lda     mc_cap_lo
        sta     mc_state_color
        lda     #1
        sta     mc_state_color_pending
        jmp     action_keep

; TOK_BYTE_POKE PRINT_COLOR in the print-char phase.
action_print_color:
        lda     mc_state_color_pending
        beq     :+
        lda     #0
        sta     mc_state_color_pending
        jmp     action_keep
:       lda     #$FF
        sta     mc_state_color
        jmp     action_keep

;;; NUM x NUM_POKE a NUM y NUM_POKE b, with equal low bytes: drop NUM y.
action_num_poke_dedup:
        clc
        lda     mc_m_start
        adc     #<__HEAP_RUN__
        sta     tmp1
        lda     mc_m_start+1
        adc     #>__HEAP_RUN__
        sta     tmp1+1
        ldy     #0
:       cpy     #6
        beq     :+
        lda     (tmp1),y
        sta     mc_new_ir,y
        iny
        bne     :-
:       lda     #TOK_NUM_POKE
        sta     mc_new_ir+6
        ldy     #10
        lda     (tmp1),y
        sta     mc_new_ir+7
        iny
        lda     (tmp1),y
        sta     mc_new_ir+8
        lda     #9
        sta     mc_m_new_len
        sec
        rts

; NUM x STR_IDX, with x > 255 -> NUM 255 STR_IDX
action_str_idx:
        lda     #1
        sta     mc_new_ir
        lda     #$FF
        sta     mc_new_ir+1
        lda     #0
        sta     mc_new_ir+2
        lda     #TOK_STR_IDX
        sta     mc_new_ir+3
        lda     #4
        sta     mc_m_new_len
        sec
        rts

; NUM x PEEK -> BYTE_PEEK x
action_peek:
        lda     #TOK_BYTE_PEEK
        sta     mc_new_ir
        lda     mc_cap_lo
        sta     mc_new_ir+1
        lda     #2
        sta     mc_m_new_len
        sec
        rts

;----------------------------------------------------------------------
; Label-target support.  All IR label operands are label numbers.
;----------------------------------------------------------------------

; tmp1 = target table pointer for A = label number.
mc_label_target_ptr:
        sta     mc_ret_label
        lda     #0
        sta     tmp1+1
        lda     mc_ret_label
        asl
        rol     tmp1+1
        clc
        adc     mc_ret_label
        sta     tmp1
        lda     tmp1+1
        adc     #0
        sta     tmp1+1
        clc
        lda     mc_target_base
        adc     tmp1
        sta     tmp1
        lda     mc_target_base+1
        adc     tmp1+1
        sta     tmp1+1
        rts

; Guard/action helper.  Uses label capture 0.  Returns carry set when the
; target falls through to RET or another JUMP with a different label.
; mc_ret_new is the new label number, or $FF for RET.
mc_retarget_info:
        lda     mc_cap_lo
        sta     mc_ret_label
        cmp     label_count
        bcc     :+
        jmp     retarget_no
:       jsr     mc_label_target_ptr
        ldy     #0
        lda     (tmp1),y
        sta     mc_ret_off
        iny
        lda     (tmp1),y
        sta     mc_ret_off+1
        iny
        lda     (tmp1),y
        beq     :+
        jmp     retarget_no
:
        ; offset must be inside the IR
        sec
        lda     mc_ir_end
        sbc     #<__HEAP_RUN__
        sta     tmp2
        lda     mc_ir_end+1
        sbc     #>__HEAP_RUN__
        sta     tmp2+1
        lda     mc_ret_off
        cmp     tmp2
        lda     mc_ret_off+1
        sbc     tmp2+1
        bcc     :+
        jmp     retarget_no
:
        clc
        lda     mc_ret_off
        adc     #<__HEAP_RUN__
        sta     tmp1
        lda     mc_ret_off+1
        adc     #>__HEAP_RUN__
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        cmp     #TOK_RET
        beq     retarget_ret
        cmp     #TOK_JUMP
        bne     retarget_no
        iny
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        bne     retarget_no
        lda     tmp2
        cmp     mc_ret_label
        beq     retarget_no
        sta     mc_ret_new
        sec
        rts
retarget_ret:
        lda     #$FF
        sta     mc_ret_new
        sec
        rts
retarget_no:
        clc
        rts

; Emit A (jump opcode) or Y (ret opcode) using mc_ret_new.
action_retarget_emit:
        sta     tmp2
        lda     mc_ret_new
        cmp     #$FF
        beq     :+
        lda     tmp2
        sta     mc_new_ir
        lda     mc_ret_new
        sta     mc_new_ir+1
        lda     #0
        sta     mc_new_ir+2
        lda     #3
        sta     mc_m_new_len
        sec
        rts
:       tya
        sta     mc_new_ir
        lda     #1
        sta     mc_m_new_len
        sec
        rts

action_retarget_jump:
        jsr     mc_retarget_info
        bcs     :+
        jmp     action_fail
:       lda     #TOK_JUMP
        ldy     #TOK_RET
        jmp     action_retarget_emit

action_retarget_cjump:
        jsr     mc_retarget_info
        bcs     :+
        jmp     action_fail
:       lda     #TOK_CJUMP
        ldy     #TOK_CRET
        jmp     action_retarget_emit

action_retarget_cnjump:
        jsr     mc_retarget_info
        bcs     :+
        jmp     action_fail
:       lda     #TOK_CNJUMP
        ldy     #TOK_CNRET
        jmp     action_retarget_emit

; NUM x CNJUMP target: nonzero -> JUMP, zero -> remove.
action_num_cnjump:
        lda     mc_cap_lo
        ora     mc_cap_hi
        beq     retarget_remove
        lda     #TOK_JUMP
        sta     mc_new_ir
        lda     mc_cap_lo+1
        sta     mc_new_ir+1
        lda     #0
        sta     mc_new_ir+2
        lda     #3
        sta     mc_m_new_len
        sec
        rts
retarget_remove:
        lda     #0
        sta     mc_m_new_len
        sec
        rts

; NUM x CJUMP target: zero -> JUMP, nonzero -> remove.
action_num_cjump:
        lda     mc_cap_lo
        ora     mc_cap_hi
        bne     retarget_remove
        lda     #TOK_JUMP
        sta     mc_new_ir
        lda     mc_cap_lo+1
        sta     mc_new_ir+1
        lda     #0
        sta     mc_new_ir+2
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; TOK_CSTRING s TOK_PRINT_STR -> BYTE_PUT chars, when s is short and
; the print color is known.
action_print_char_string:
        clc
        lda     mc_cap_lo
        adc     #<__HEAP_RUN__
        sta     tmp1
        lda     mc_cap_hi
        adc     #>__HEAP_RUN__
        sta     tmp1+1
        lda     #0
        sta     mc_m_new_len
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        beq     apcs_done
        iny
apcs_loop:
        lda     (tmp1),y
        eor     mc_state_color
        ldx     mc_m_new_len
        pha
        lda     #TOK_BYTE_PUT
        sta     mc_new_ir,x
        inx
        pla
        sta     mc_new_ir,x
        inx
        stx     mc_m_new_len
        iny
        dec     tmp2
        bne     apcs_loop
apcs_done:
        sec
        rts

; NUM x SADDR <span> POKE -> <span> BYTE_POKE x
action_poke_byte_const:
        jsr     action_append_span
        bcs     :+
        jmp     action_fail
:
        lda     #TOK_BYTE_POKE
        jsr     mc_emit_byte
        lda     mc_cap_lo
        jsr     mc_emit_byte
        sec
        rts

; BYTE x SADDR <span> POKE -> <span> BYTE_POKE x
action_poke_byte:
        jsr     action_append_span
        bcs     :+
        jmp     action_fail
:
        lda     #TOK_BYTE_POKE
        jsr     mc_emit_byte
        lda     mc_cap_lo
        jsr     mc_emit_byte
        sec
        rts

; NUM x SADDR <span> POKE -> <span> NUM_POKE x
action_poke_num:
        jsr     action_append_span
        bcs     :+
        jmp     action_fail
:
        lda     #TOK_NUM_POKE
        jsr     mc_emit_byte
        lda     mc_cap_lo
        jsr     mc_emit_byte
        lda     mc_cap_hi
        jsr     mc_emit_byte
        sec
        rts

; VAR_ADDR v SADDR PUSH <span> DPOKE DPOKE -> FOR_VAR v ... VAR_STORE v
action_for_var:
        lda     #TOK_FOR_VAR
        jsr     mc_emit_byte
        lda     mc_cap_lo
        jsr     mc_emit_byte
        lda     #TOK_VAR_ADDR
        jsr     mc_emit_byte
        lda     mc_cap_lo
        jsr     mc_emit_byte
        lda     #TOK_PUSH
        jsr     mc_emit_byte
        jsr     action_append_span
        bcs     :+
        jmp     action_fail
:
        lda     #TOK_VAR_STORE
        jsr     mc_emit_byte
        lda     mc_cap_lo
        jsr     mc_emit_byte
        sec
        rts

; TOK_NUM x -> TOK_BYTE x
action_shorten_byte:
        lda     #2
        sta     mc_new_ir
        lda     mc_cap_lo
        sta     mc_new_ir+1
        lda     #2
        sta     mc_m_new_len
        sec
        rts

mc_action_rules:
        .byte 4, 1
        .byte 5, 2
        .byte 6, 3
        .byte 8, 35
        .byte 9, 36
        .byte 10, 37
        .byte 11, 25
        .byte 12, 26
        .byte 13, 27
        .byte 148, 4
        .byte 27, 5
        .byte 142, 6
        .byte 14, 11
        .byte 15, 12
        .byte 16, 13
        .byte 28, 14
        .byte 33, 15
        .byte 46, 16
        .byte 47, 17
        .byte 35, 32
        .byte 36, 28
        .byte 37, 29
        .byte 38, 33
        .byte 43, 22
        .byte 44, 23
        .byte 45, 24
        .byte 48, 18
        .byte 73, 19
        .byte 74, 38
        .byte 75, 39
        .byte 98, 20
        .byte 99, 34
        .byte 100, 21
        .byte 40, 7
        .byte 41, 8
        .byte 42, 9
        .byte 109, 10
        .byte 133, 40
        .byte 134, 40
        .byte 143, 30
        .byte 144, 31
        .byte 145, 41
        .byte 0

mc_action_handlers:
        .word action_fail, action_expand_byte, action_expand_1
        .word action_expand_0, action_shorten_byte, action_add_num
        .word action_sub_neg, action_poke_byte_const, action_poke_byte
        .word action_poke_num, action_for_var, action_neg
        .word action_ushl, action_shl8, action_sub, action_put
        .word action_and, action_or, action_xor, action_comp0
        .word action_gt_not, action_lt_not, action_mul
        .word action_div, action_mod, action_iochn_call
        .word action_iochn_num, action_iochn, action_main_color_num
        .word action_main_color, action_print_color_num, action_print_color
        .word action_num_poke_dedup, action_peek, action_str_idx
        .word action_retarget_jump, action_retarget_cjump
        .word action_retarget_cnjump, action_num_cnjump, action_num_cjump
        .word action_keep, action_print_char_string

;----------------------------------------------------------------------
; Guard dispatch.  The table maps global rule index -> handler ID; handlers
; for guards not yet ported simply return fail.
;----------------------------------------------------------------------
mc_guard_check:
        ldy     #0
guard_lookup:
        lda     mc_guard_rules,y
        beq     guard_fail
        cmp     mc_m_rule
        beq     guard_found
        iny
        iny
        jmp     guard_lookup
guard_found:
        iny
        lda     mc_guard_rules,y
        asl
        tay
        lda     mc_guard_handlers,y
        sta     tmp1
        lda     mc_guard_handlers+1,y
        sta     tmp1+1
        jmp     (tmp1)

guard_fail:
        clc
        rts
guard_pass:
        sec
        rts

; %v:x == %v:y
guard_v0_v1:
        lda     mc_cap_lo
        cmp     mc_cap_lo+1
        bne     guard_fail
        sec
        rts

; %w:slot == constant
guard_w0_eq_0:
        lda     mc_cap_lo
        ora     mc_cap_hi
        beq     guard_pass
        bne     guard_fail
guard_w0_ne_0:
        lda     mc_cap_lo
        ora     mc_cap_hi
        bne     guard_pass
        beq     guard_fail
guard_w0_eq_1:
        lda     mc_cap_lo
        cmp     #1
        bne     guard_fail
        lda     mc_cap_hi
        bne     guard_fail
        sec
        rts
guard_w0_eq_2:
        lda     mc_cap_lo
        cmp     #2
        bne     guard_fail
        lda     mc_cap_hi
        bne     guard_fail
        sec
        rts
guard_w0_eq_4:
        lda     mc_cap_lo
        cmp     #4
        bne     guard_fail
        lda     mc_cap_hi
        bne     guard_fail
        sec
        rts
guard_w0_eq_256:
        lda     mc_cap_lo
        bne     guard_fail
        lda     mc_cap_hi
        cmp     #1
        bne     guard_fail
        sec
        rts

; word0 == 1 and varn1 == varn2
guard_w0_1_v1_v2:
        jsr     guard_w0_eq_1
        bcc     guard_fail
        lda     mc_cap_lo+1
        cmp     mc_cap_lo+2
        bne     guard_fail
        sec
        rts

; word1 == 1 and varn0 == varn2
guard_w1_1_v0_v2:
        lda     mc_cap_lo+1
        cmp     #1
        bne     guard_fail
        lda     mc_cap_hi+1
        bne     guard_fail
        lda     mc_cap_lo
        cmp     mc_cap_lo+2
        bne     guard_fail
        sec
        rts

; word2 == 1 and varn0 == varn1
guard_w2_1_v0_v1:
        lda     mc_cap_lo+2
        cmp     #1
        bne     :+
        lda     mc_cap_hi+2
        beq     :++
:       jmp     guard_fail
:       lda     mc_cap_lo
        cmp     mc_cap_lo+1
        beq     :+
        jmp     guard_fail
:
        sec
        rts

; word0 fits in a byte (host m.word() range 0..255)
guard_w0_byte:
        lda     mc_cap_hi
        beq     :+
        jmp     guard_fail
:       sec
        rts

; capture 0/1 is the PRINT_COLOR byte operand
guard_b0_print_color:
        lda     mc_cap_lo
        cmp     #PRINT_COLOR
        beq     :+
        jmp     guard_fail
:       sec
        rts
guard_b1_print_color:
        lda     mc_cap_lo+1
        cmp     #PRINT_COLOR
        beq     :+
        jmp     guard_fail
:       sec
        rts

; low bytes of word captures 0 and 2 are equal
guard_w0_w2_low_eq:
        lda     mc_cap_lo
        cmp     mc_cap_lo+2
        beq     :+
        jmp     guard_fail
:       sec
        rts

; capture 0 is a positive word greater than 255
guard_w0_gt_255:
        lda     mc_cap_hi
        beq     :+
        bmi     :+
        sec
        rts
:       jmp     guard_fail

; label target can be retargeted
guard_can_retarget:
        jsr     mc_retarget_info
        bcc     :+
        sec
        rts
:       jmp     guard_fail

; label ref capture 0 == label marker capture 1
guard_l0_eq_l1:
        lda     mc_cap_lo
        cmp     mc_cap_lo+1
        beq     :+
        jmp     guard_fail
:       sec
        rts

; word capture 1 == 0 and label ref capture 0 == label marker capture 2
guard_v1_zero_l0_eq_l2:
        lda     mc_cap_lo+1
        ora     mc_cap_hi+1
        beq     :+
        jmp     guard_fail
:       lda     mc_cap_lo
        cmp     mc_cap_lo+2
        beq     :+
        jmp     guard_fail
:       sec
        rts

; string capture 0 is shorter than 3 and print color is known
guard_str0_short_color:
        lda     mc_cap_len
        cmp     #3
        bcs     :+
        lda     mc_state_color
        cmp     #$FF
        beq     :+
        sec
        rts
:       jmp     guard_fail

mc_guard_rules:
        .byte 7, 1
        .byte 17, 2
        .byte 18, 3
        .byte 19, 4
        .byte 20, 5
        .byte 21, 5
        .byte 22, 6
        .byte 23, 6
        .byte 24, 6
        .byte 25, 6
        .byte 26, 6
        .byte 29, 6
        .byte 51, 1
        .byte 52, 1
        .byte 53, 1
        .byte 54, 7
        .byte 55, 8
        .byte 88, 9
        .byte 89, 9
        .byte 119, 10
        .byte 120, 10
        .byte 146, 6
        .byte 147, 5
        .byte 148, 10
        .byte 142, 11
        .byte 36, 12
        .byte 37, 13
        .byte 143, 12
        .byte 144, 13
        .byte 145, 19
        .byte 8, 16
        .byte 9, 16
        .byte 10, 16
        .byte 133, 17
        .byte 134, 18
        .byte 35, 14
        .byte 99, 15
        .byte 0

mc_guard_handlers:
        .word guard_fail, guard_v0_v1, guard_w0_eq_256
        .word guard_w0_eq_4, guard_w0_eq_2, guard_w0_eq_1
        .word guard_w0_eq_0, guard_w0_1_v1_v2, guard_w1_1_v0_v2
        .word guard_w2_1_v0_v1, guard_w0_byte, guard_w0_ne_0
        .word guard_b1_print_color, guard_b0_print_color
        .word guard_w0_w2_low_eq, guard_w0_gt_255
        .word guard_can_retarget, guard_l0_eq_l1
        .word guard_v1_zero_l0_eq_l2
        .word guard_str0_short_color

;----------------------------------------------------------------------
; Walker state save/restore.
;----------------------------------------------------------------------
mc_save_walk:
        lda     mc_w_off
        sta     mc_sv_off
        lda     mc_w_off+1
        sta     mc_sv_off+1
        lda     mc_w_ptr
        sta     mc_sv_ptr
        lda     mc_w_ptr+1
        sta     mc_sv_ptr+1
        lda     mc_w_tok
        sta     mc_sv_tok
        lda     mc_w_have
        sta     mc_sv_have
        lda     mc_w_next
        sta     mc_sv_next
        lda     mc_w_label
        sta     mc_sv_label
        lda     mc_w_ir_len
        sta     mc_sv_ir_len
        lda     mc_w_ir_len+1
        sta     mc_sv_ir_len+1
        rts

mc_restore_walk:
        lda     mc_sv_off
        sta     mc_w_off
        lda     mc_sv_off+1
        sta     mc_w_off+1
        lda     mc_sv_ptr
        sta     mc_w_ptr
        lda     mc_sv_ptr+1
        sta     mc_w_ptr+1
        lda     mc_sv_tok
        sta     mc_w_tok
        lda     mc_sv_have
        sta     mc_w_have
        lda     mc_sv_next
        sta     mc_w_next
        lda     mc_sv_label
        sta     mc_w_label
        lda     mc_sv_ir_len
        sta     mc_w_ir_len
        lda     mc_sv_ir_len+1
        sta     mc_w_ir_len+1
        rts

;----------------------------------------------------------------------
; Match one rule.  X = rule number, current walker item is IR_TOKEN.
; Returns carry set when matched and the replacement is built.
;----------------------------------------------------------------------
mc_match_rule:
        stx     mc_m_tmp
        lda     mc_w_off
        sta     mc_m_start
        lda     mc_w_off+1
        sta     mc_m_start+1

        ldx     mc_m_tmp
        lda     mc_rule_pat_lo,x
        sta     mc_m_pat
        lda     mc_rule_pat_hi,x
        sta     mc_m_pat+1
        lda     mc_rule_rep_lo,x
        sta     mc_m_rep
        lda     mc_rule_rep_hi,x
        sta     mc_m_rep+1
        lda     mc_rule_pat_len,x
        sta     mc_m_pat_left
        lda     mc_rule_rep_len,x
        sta     mc_m_rep_left

        ; First literal token must match the current item.
        jsr     mc_pat_fetch
        cmp     mc_w_tok
        beq     :+
        jmp     match_fail
:
        lda     mc_w_off
        sta     mc_m_last
        lda     mc_w_off+1
        sta     mc_m_last+1
        lda     #0
        sta     mc_m_caps
        clc
        lda     mc_w_ptr
        adc     #1
        sta     mc_m_op
        lda     mc_w_ptr+1
        adc     #0
        sta     mc_m_op+1

match_loop:
        lda     mc_m_pat_left
        bne     :+
        jmp     match_fail
:       jsr     mc_pat_fetch
        cmp     #192
        bne     :+
        jmp     match_end
:       cmp     #193
        bne     :+
        jmp     match_w
:       cmp     #194
        bne     :+
        jmp     match_w
:
        cmp     #196
        bne     :+
        jmp     match_b
:       cmp     #197
        bne     :+
        jmp     match_b
:
        cmp     #195
        bne     :+
        jmp     match_c
:       cmp     #198
        bne     :+
        jmp     match_v
:       cmp     #199
        bne     :+
        jmp     match_l
:       cmp     #200
        bne     :+
        jmp     match_L
:       cmp     #201
        bne     :+
        jmp     match_s
:       cmp     #203
        bne     :+
        jmp     match_span
:       cmp     #192
        bcc     match_literal
        jmp     match_fail

match_literal:
        sta     mc_m_tmp
        lda     mc_m_span_pending
        beq     :+
        lda     #0
        sta     mc_m_span_pending
        lda     mc_m_tmp
        cmp     mc_w_tok
        beq     :++
        jmp     match_fail
:       jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     :+
        jmp     match_fail
:       lda     mc_m_tmp
        cmp     mc_w_tok
        beq     :+
        jmp     match_fail
:
        lda     mc_w_off
        sta     mc_m_last
        lda     mc_w_off+1
        sta     mc_m_last+1
        lda     #0
        sta     mc_m_caps
        clc
        lda     mc_w_ptr
        adc     #1
        sta     mc_m_op
        lda     mc_w_ptr+1
        adc     #0
        sta     mc_m_op+1
        jmp     match_loop

match_w:
        lda     #1
        sta     mc_m_caps
        jsr     mc_pat_slot
        jsr     mc_operand_word
        ldx     mc_m_tmp
        lda     #1
        sta     mc_cap_kind,x
        lda     tmp2
        sta     mc_cap_lo,x
        lda     tmp2+1
        sta     mc_cap_hi,x
        jmp     match_loop

match_b:
        lda     #1
        sta     mc_m_caps
        jsr     mc_pat_slot
        jsr     mc_operand_byte
        ldx     mc_m_tmp
        lda     #2
        sta     mc_cap_kind,x
        lda     tmp2
        sta     mc_cap_lo,x
        lda     #0
        sta     mc_cap_hi,x
        jmp     match_loop

match_c:
        lda     #1
        sta     mc_m_caps
        jsr     mc_pat_slot
        jsr     mc_operand_word
        lda     tmp2+1
        beq     :+
        jmp     match_fail
:       ldx     mc_m_tmp
        lda     #1
        sta     mc_cap_kind,x
        lda     tmp2
        sta     mc_cap_lo,x
        lda     #0
        sta     mc_cap_hi,x
        jmp     match_loop

match_L:
        lda     #1
        sta     mc_m_caps
        jsr     mc_pat_slot
        jsr     mc_walk_next
        cmp     #IR_LABEL
        beq     :+
        jmp     match_fail
:       ldx     mc_m_tmp
        lda     #5
        sta     mc_cap_kind,x
        lda     mc_w_label
        sta     mc_cap_lo,x
        lda     #0
        sta     mc_cap_hi,x
        jmp     match_loop
match_s:
        lda     #1
        sta     mc_m_caps
        jsr     mc_pat_slot
        ; The preceding literal must have been TOK_CSTRING.
        clc
        lda     mc_m_last
        adc     #<__HEAP_RUN__
        sta     tmp1
        lda     mc_m_last+1
        adc     #>__HEAP_RUN__
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        cmp     #TOK_CSTRING
        beq     :+
        jmp     match_fail
:       inc     tmp1
        bne     :+
        inc     tmp1+1
:
        ldy     #0
        lda     (tmp1),y
        ldx     mc_m_tmp
        sta     mc_cap_len,x
        lda     #6
        sta     mc_cap_kind,x
        clc
        lda     mc_m_last
        adc     #1
        sta     mc_cap_lo,x
        lda     mc_m_last+1
        adc     #0
        sta     mc_cap_hi,x
        jmp     match_loop

match_span:
        jsr     mc_pat_fetch
        sta     mc_m_span_term
        jsr     mc_pat_fetch
        jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     :+
        jmp     match_fail
:       lda     mc_w_off
        sta     mc_m_span_start
        lda     mc_w_off+1
        sta     mc_m_span_start+1
span_loop:
        lda     mc_w_tok
        cmp     mc_m_span_term
        beq     span_found
        lda     mc_w_tok
        cmp     #TOK_POKE
        bne     :+
        jmp     match_fail
:
        cmp     #TOK_DPOKE
        bne     :+
        jmp     match_fail
:       cmp     #TOK_BYTE_POKE
        bne     :+
        jmp     match_fail
:       cmp     #TOK_NUM_POKE
        bne     :+
        jmp     match_fail
:       cmp     #TOK_PUT
        bne     :+
        jmp     match_fail
:       cmp     #TOK_END
        bne     :+
        jmp     match_fail
:
        jsr     mc_walk_next
        cmp     #IR_TOKEN
        beq     span_loop
        jmp     match_fail
span_found:
        lda     mc_w_off
        sta     mc_m_span_end
        lda     mc_w_off+1
        sta     mc_m_span_end+1
        lda     mc_m_span_start
        cmp     mc_m_span_end
        bne     :+
        lda     mc_m_span_start+1
        cmp     mc_m_span_end+1
        bne     :+
        jmp     match_fail
:
        lda     #1
        sta     mc_m_span_pending
        lda     #1
        sta     mc_m_caps
        jmp     match_loop

match_v:
        lda     #1
        sta     mc_m_caps
        jsr     mc_pat_slot
        jsr     mc_operand_byte
        ldx     mc_m_tmp
        lda     #3
        sta     mc_cap_kind,x
        lda     tmp2
        sta     mc_cap_lo,x
        lda     #0
        sta     mc_cap_hi,x
        jmp     match_loop

match_l:
        lda     #1
        sta     mc_m_caps
        jsr     mc_pat_slot
        jsr     mc_operand_word
        ldx     mc_m_tmp
        lda     #4
        sta     mc_cap_kind,x
        lda     tmp2
        sta     mc_cap_lo,x
        lda     tmp2+1
        sta     mc_cap_hi,x
        jmp     match_loop

match_end:
        lda     mc_m_caps
        beq     end_token_only
        jsr     mc_walk_next
        lda     mc_w_off
        sta     mc_m_end
        lda     mc_w_off+1
        sta     mc_m_end+1
        jmp     end_range
end_token_only:
        clc
        lda     mc_m_last
        adc     #1
        sta     mc_m_end
        lda     mc_m_last+1
        adc     #0
        sta     mc_m_end+1
end_range:
        ; Guards must run before actions: action handlers update the color and
        ; channel state, and a guard failure must not leave those updates.
        ldx     mc_m_rule
        lda     mc_rule_guard_id,x
        beq     :+
        jsr     mc_guard_check
        bcc     match_fail
:
        ldx     mc_m_rule
        lda     mc_rule_action_id,x
        beq     :+
        lda     mc_actions_ok
        beq     match_fail
        jsr     mc_action_build
        bcs     match_ok
        jmp     match_fail
:       jsr     mc_build_replacement
        bcs     match_ok
match_fail:
        clc
        rts
match_ok:
        sec
        rts

; Fetch pattern byte and advance the pattern pointer.
mc_pat_fetch:
        lda     mc_m_pat
        sta     tmp1
        lda     mc_m_pat+1
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        inc     mc_m_pat
        bne     :+
        inc     mc_m_pat+1
:       dec     mc_m_pat_left
        rts

; Fetch a capture slot number into mc_m_tmp.
mc_pat_slot:
        jsr     mc_pat_fetch
        sta     mc_m_tmp
        rts

; Read a word operand at mc_m_op, advance by two.
mc_operand_word:
        lda     mc_m_op
        sta     tmp1
        lda     mc_m_op+1
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        sta     tmp2+1
        clc
        lda     mc_m_op
        adc     #2
        sta     mc_m_op
        bcc     :+
        inc     mc_m_op+1
:       rts

; Read a byte operand at mc_m_op, advance by one.
mc_operand_byte:
        lda     mc_m_op
        sta     tmp1
        lda     mc_m_op+1
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        clc
        lda     mc_m_op
        adc     #1
        sta     mc_m_op
        bcc     :+
        inc     mc_m_op+1
:       rts

;----------------------------------------------------------------------
; Build the replacement bytes into mc_new_ir.
; Returns carry set when built, clear for unsupported opcodes.
;----------------------------------------------------------------------
mc_build_replacement:
        lda     #0
        sta     mc_m_new_len
build_loop:
        lda     mc_m_rep_left
        beq     build_done
        jsr     mc_rep_fetch
        cmp     #192
        bcs     build_special
        jsr     mc_emit_byte
        jmp     build_loop
build_special:
        cmp     #206
        beq     build_w
        cmp     #207
        beq     build_b
        cmp     #208
        beq     build_raw
        clc
        rts
build_w:
        jsr     mc_rep_slot
        ldx     mc_m_tmp
        lda     mc_cap_lo,x
        jsr     mc_emit_byte
        lda     mc_cap_hi,x
        jsr     mc_emit_byte
        jmp     build_loop
build_b:
        jsr     mc_rep_slot
        ldx     mc_m_tmp
        lda     mc_cap_lo,x
        jsr     mc_emit_byte
        jmp     build_loop
build_raw:
        jsr     mc_rep_slot
        ldx     mc_m_tmp
        lda     mc_cap_kind,x
        cmp     #5
        beq     build_raw_label
        cmp     #1
        beq     build_raw_word
        cmp     #4
        beq     build_raw_word
        lda     mc_cap_lo,x
        jsr     mc_emit_byte
        jmp     build_loop
build_raw_label:
        jmp     build_loop
build_raw_word:
        lda     mc_cap_lo,x
        jsr     mc_emit_byte
        lda     mc_cap_hi,x
        jsr     mc_emit_byte
        jmp     build_loop
build_done:
        sec
        rts

mc_rep_fetch:
        lda     mc_m_rep
        sta     tmp1
        lda     mc_m_rep+1
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        inc     mc_m_rep
        bne     :+
        inc     mc_m_rep+1
:       dec     mc_m_rep_left
        rts

mc_rep_slot:
        jsr     mc_rep_fetch
        sta     mc_m_tmp
        rts

; Append A to mc_new_ir, increment mc_m_new_len.
mc_emit_byte:
        ldy     mc_m_new_len
        sta     mc_new_ir,y
        inc     mc_m_new_len
        rts

;----------------------------------------------------------------------
; Apply the built replacement.  Returns carry set when the IR changed.
;----------------------------------------------------------------------
mc_apply_rule:
        sec
        lda     mc_m_end
        sbc     mc_m_start
        sta     mc_m_old_len
        lda     mc_m_end+1
        sbc     mc_m_start+1
        bne     apply_noop
        lda     mc_m_old_len
        cmp     #32
        bcs     apply_noop
        lda     mc_m_new_len
        cmp     #32
        bcs     apply_noop

        jsr     mc_calc_old_end

        sec
        lda     mc_m_new_len
        sbc     mc_m_old_len
        sta     mc_m_delta
        beq     apply_same_len
        bcs     apply_grow

        ; Adjust target offsets; the reference table is rebuilt after the
        ; peephole pass from the label numbers in the IR.
        jsr     mc_adjust_targets
        ; Shrink: move the tail down by the magnitude of delta.
        lda     mc_m_delta
        eor     #$FF
        clc
        adc     #1
        sta     tmp3
        jsr     mc_move_tail_down
        jmp     apply_copy

apply_grow:
        jsr     mc_adjust_targets
        jsr     mc_move_tail_up
        jmp     apply_copy

apply_same_len:
        ; Reject an identical rewrite so the fixed-point loop terminates.
        clc
        lda     mc_m_start
        adc     #<__HEAP_RUN__
        sta     tmp2
        lda     mc_m_start+1
        adc     #>__HEAP_RUN__
        sta     tmp2+1
        lda     #0
        sta     mc_m_tmp
apply_cmp_loop:
        lda     mc_m_tmp
        cmp     mc_m_new_len
        beq     apply_noop
        ldy     mc_m_tmp
        lda     (tmp2),y
        cmp     mc_new_ir,y
        bne     apply_copy
        inc     mc_m_tmp
        jmp     apply_cmp_loop

apply_noop:
        clc
        rts

apply_copy:
        clc
        lda     mc_m_start
        adc     #<__HEAP_RUN__
        sta     move_dest
        lda     mc_m_start+1
        adc     #>__HEAP_RUN__
        sta     move_dest+1
        ldy     #0
copy_new:
        cpy     mc_m_new_len
        beq     apply_offsets
        lda     mc_new_ir,y
        sta     (move_dest),y
        iny
        bne     copy_new
        inc     move_dest+1
        jmp     copy_new

apply_offsets:
        jsr     mc_shift_state
        sec
        rts

; Compute mc_m_old_end = mc_m_start + mc_m_old_len.
mc_calc_old_end:
        clc
        lda     mc_m_start
        adc     mc_m_old_len
        sta     mc_m_old_end
        lda     mc_m_start+1
        adc     #0
        sta     mc_m_old_end+1
        rts

; Move [old_end, tables_end) up by delta.
mc_move_tail_up:
        jsr     mc_calc_old_end
        ; absolute source = __HEAP_RUN__ + old_end
        clc
        lda     mc_m_old_end
        adc     #<__HEAP_RUN__
        sta     move_source
        sta     tmp3
        lda     mc_m_old_end+1
        adc     #>__HEAP_RUN__
        sta     move_source+1
        sta     tmp3+1
        ; dest = source + delta
        clc
        lda     tmp3
        adc     mc_m_delta
        sta     move_dest
        lda     tmp3+1
        adc     #0
        sta     move_dest+1
        ; length = tables_end - source
        sec
        lda     mc_tables_end
        sbc     move_source
        sta     tmp1
        lda     mc_tables_end+1
        sbc     move_source+1
        sta     tmp2
        lda     tmp1
        ldx     tmp2
        jsr     move_dwn
        rts

; Move [old_end, tables_end) down by tmp3 bytes.
mc_move_tail_down:
        jsr     mc_calc_old_end
        clc
        lda     mc_m_old_end
        adc     #<__HEAP_RUN__
        sta     move_source
        sta     tmp1
        lda     mc_m_old_end+1
        adc     #>__HEAP_RUN__
        sta     move_source+1
        sta     tmp1+1
        sec
        lda     tmp1
        sbc     tmp3
        sta     move_dest
        lda     tmp1+1
        sbc     #0
        sta     move_dest+1
        sec
        lda     mc_tables_end
        sbc     move_source
        sta     tmp1
        lda     mc_tables_end+1
        sbc     move_source+1
        sta     tmp2
        ldy     #0
move_down_loop:
        lda     tmp1
        ora     tmp2
        beq     move_down_done
        lda     (move_source),y
        sta     (move_dest),y
        iny
        bne     :+
        inc     move_source+1
        inc     move_dest+1
:       lda     tmp1
        bne     :+
        dec     tmp2
:       dec     tmp1
        jmp     move_down_loop
move_down_done:
        rts

; Add signed delta in mc_m_delta to tmp2.
mc_add_delta:
        lda     mc_m_delta
        bmi     add_delta_neg
        clc
        lda     tmp2
        adc     mc_m_delta
        sta     tmp2
        lda     tmp2+1
        adc     #0
        sta     tmp2+1
        rts
add_delta_neg:
        eor     #$FF
        clc
        adc     #1
        sta     mc_m_pat_left
        sec
        lda     tmp2
        sbc     mc_m_pat_left
        sta     tmp2
        lda     tmp2+1
        sbc     #0
        sta     tmp2+1
        rts

; Shift target offsets at or after old_end.
mc_adjust_targets:
        lda     mc_target_base
        sta     tmp1
        lda     mc_target_base+1
        sta     tmp1+1
        ldx     #0
target_loop:
        cpx     label_count
        beq     target_done
        ldy     #2
        lda     (tmp1),y
        cmp     #$FE
        beq     target_next
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        sta     tmp2+1
        lda     tmp2
        cmp     mc_m_old_end
        lda     tmp2+1
        sbc     mc_m_old_end+1
        bcc     target_next
        jsr     mc_add_delta
        ldy     #0
        lda     tmp2
        sta     (tmp1),y
        iny
        lda     tmp2+1
        sta     (tmp1),y
target_next:
        clc
        lda     tmp1
        adc     #3
        sta     tmp1
        bcc     :+
        inc     tmp1+1
:       inx
        jmp     target_loop
target_done:
        rts

; Shift all table pointers and lengths by signed delta.
mc_shift_state:
        lda     mc_ir_end
        sta     tmp2
        lda     mc_ir_end+1
        sta     tmp2+1
        jsr     mc_add_delta
        lda     tmp2
        sta     mc_ir_end
        lda     tmp2+1
        sta     mc_ir_end+1

        lda     mc_target_base
        sta     tmp2
        lda     mc_target_base+1
        sta     tmp2+1
        jsr     mc_add_delta
        lda     tmp2
        sta     mc_target_base
        lda     tmp2+1
        sta     mc_target_base+1

        lda     mc_ref_base
        sta     tmp2
        lda     mc_ref_base+1
        sta     tmp2+1
        jsr     mc_add_delta
        lda     tmp2
        sta     mc_ref_base
        lda     tmp2+1
        sta     mc_ref_base+1

        lda     mc_label_order_base
        sta     tmp2
        lda     mc_label_order_base+1
        sta     tmp2+1
        jsr     mc_add_delta
        lda     tmp2
        sta     mc_label_order_base
        lda     tmp2+1
        sta     mc_label_order_base+1

        lda     mc_tables_end
        sta     tmp2
        lda     mc_tables_end+1
        sta     tmp2+1
        jsr     mc_add_delta
        lda     tmp2
        sta     mc_tables_end
        lda     tmp2+1
        sta     mc_tables_end+1

        lda     mc_w_ir_len
        sta     tmp2
        lda     mc_w_ir_len+1
        sta     tmp2+1
        jsr     mc_add_delta
        lda     tmp2
        sta     mc_w_ir_len
        lda     tmp2+1
        sta     mc_w_ir_len+1
        rts

; vi:syntax=asm_ca65
