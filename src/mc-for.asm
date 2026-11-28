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

        .export         mc_for_rewrite
        .import         mc_apply_rule, mc_label_target_ptr, mc_cp_get_varn
        .import         mc_m_start, mc_m_end, mc_m_new_len, mc_new_ir
        .import         mc_walk_first, mc_walk_next, mc_walk_seek
        .importzp       mc_w_off, mc_w_ptr, mc_w_tok
        .import         mc_sort_label_order
        .import         mc_ir_end
        .importzp       label_count
        .import         mc_tok_varn0, mc_tok_varn1
        .importzp       tmp1, tmp2, tmp3
        .import         __HEAP_RUN__
        .importzp       TOK_0, TOK_1, TOK_BYTE, TOK_NUM
        .importzp       TOK_PUSH, TOK_PUSH_0, TOK_PUSH_1, TOK_PUSH_BYTE
        .importzp       TOK_PUSH_NUM, TOK_PUSH_VAR_LOAD, TOK_VAR_LOAD
        .importzp       TOK_VAR_ADDR, TOK_VAR_STORE, TOK_VAR_STORE_0
        .importzp       TOK_ADD_VAR_STORE, TOK_SUB_VAR_STORE
        .importzp       TOK_INCVAR, TOK_DECVAR, TOK_CALL, TOK_USR_CALL
        .importzp       TOK_DIM, TOK_VAR_SADDR, TOK_FOR_VAR
        .importzp       TOK_FOR, TOK_FOR_NEXT, TOK_FOR_EXIT
        .importzp       TOK_CNJUMP, TOK_CJUMP, TOK_JUMP
        .importzp       TOK_CMP_GT_V, TOK_CMP_LT_V, TOK_CMP_GT_W, TOK_CMP_LT_W
        .importzp       TOK_BRANCH_NV0, TOK_BRANCH_NV1
        .importzp       TOK_VAR_FOR_CMP_V, TOK_VAR_FOR_CMP_W

        .include        "mc-walker.inc"
        .include        "mc-scratch.inc"

        .segment        "MCSCRATCH_FOR"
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

.assert mc_for_marker = MC_SCRATCH_BASE, lderror, "FOR scratch must start at $0400"
.assert mc_for_exit_label + 1 = MC_SCRATCH_BASE + MC_FOR_SIZE, lderror, "FOR scratch size mismatch"
.assert MC_FOR_SIZE <= MC_SCRATCH_SIZE, lderror, "FOR scratch exceeds overlay"

        .segment        "CODE"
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
        cmp     #TOK_DIM
        beq     mfcls_check
        cmp     #TOK_VAR_ADDR
        beq     mfcls_check
        cmp     #TOK_VAR_SADDR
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
        cmp     #TOK_DIM
        beq     mfcss_check
        cmp     #TOK_VAR_ADDR
        beq     mfcss_check
        cmp     #TOK_VAR_SADDR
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
        asl                     ; sign -> carry
        lda     #0
        rol                     ; carry -> 1/0
        tax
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
        bpl     for_step_done
        lda     #$FF
        sta     mc_for_step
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

