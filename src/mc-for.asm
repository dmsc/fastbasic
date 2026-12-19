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

        .export         mc_for_rewrite, mc_for_is_store0, mc_check_tok, mc_for_word0
        .exportzp       for_saddr_set_tab_off, for_saddr_clear_tab_off
        .import         mc_apply_empty, mc_apply_rule, mc_label_target_ptr
        .importzp       mc_m_end, mc_m_new_len
        .import         mc_new_ir
        .importzp       mc_m_op
        .importzp       mc_scan_target, mc_patch, mc_ref_count, mc_final_pass
        .importzp       mc_code_end, mc_label_code
        .importzp       end_ptr
        .importzp       buf_ptr, bmax, parse_err, mc_parser_tail, mc_parser_loop
mc_m_start = end_ptr
        .importzp       mc_ir_end, mc_w_ir_len
        .importzp       label_count
        .importzp       tmp1,tmp3
        .importzp       mc_ir_page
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

; The FOR pass runs after peephole, so the matcher operand pointer is free.
mc_for_init_end = mc_m_op
; The label helper uses tmp3, but its high half is free here.
mc_for_var = tmp3+1
; The FOR pass runs after the peephole and label-conversion passes; reuse
; zero-page state that is dead until code generation or label cleanup.
mc_for_marker =    mc_scan_target
mc_for_next_off =  mc_patch
mc_for_test_off =  mc_ref_count
mc_for_exit_off =  mc_sort_i
mc_for_limit =     mc_code_end
mc_for_step_val =  mc_label_code
mc_for_exit_label = mc_final_pass
; Per-candidate state lives in dead parser zero page, apart from the
; cleanup offset list in MCSCRATCH_FOR.
mc_for_prefix_len = buf_ptr
mc_for_cleanup_count = buf_ptr+1
mc_for_limit_is_var = bmax
mc_for_step_is_var = parse_err
mc_for_limit_var = mc_parser_tail
mc_for_step_var = mc_parser_tail+1
mc_for_body_label = mc_parser_loop

        .segment        "MCZP_FOR": zeropage
mc_for_value_tok: .res  1

        .segment        "MCSCRATCH_FOR"
mc_for_cleanup: .res    64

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
        ldy     #2
        cmp     #TOK_ADD_VAR_STORE
        beq     mfcs_varx
        cmp     #TOK_SUB_VAR_STORE
        beq     mfcs_varx
mfcs_varn0:
        ldy     #1
mfcs_varx:
        lda     (mc_w_ptr),y
        ldx     mc_for_limit_is_var
        beq     mfcs_step
        cmp     mc_for_limit_var
        beq     mfcs_yes
mfcs_step:
        ldx     mc_for_step_is_var
        beq     mfcs_no
        cmp     mc_for_step_var
        beq     mfcs_yes
mfcs_no:
        clc
mfcs_yes:
        rts

; Read operand-0 word into XA.
mc_for_word0:
        ldy     #1
        lda     (mc_w_ptr),y
        tax
        iny
        lda     (mc_w_ptr),y
        rts

; Advance to the next token, returning A = token.  A label or the end of
; the IR abandons the current candidate and resumes the main scan.
mc_for_next_token:
        jsr     mc_walk_next
        asl                     ; IR_END=0, IR_LABEL=$80 -> Z set
        beq     mfnt_no
        lda     mc_w_tok
mfnt_ret:
        rts
mfnt_no:
        pla
        pla
        jmp     for_next

; A = label; carry set and XA = target offset.
mc_for_label_off:
        cmp     label_count
        bcs     mfl_no
        jsr     mc_label_target_ptr
        ldy     #0
        lda     (tmp1),y
        tax
        iny
        lda     (tmp1),y
        sta     tmp3
        iny
        lda     (tmp1),y
        bne     mfl_no
        cpx     mc_w_ir_len
        lda     tmp3
        sbc     mc_w_ir_len+1
        bcs     mfl_no
        lda     tmp3
        rts
mfl_no = mfnt_no

; Build test bytes at mc_new_ir.  Returns the replacement length in A and
; the byte for mc_new_ir+5 in Y; the caller stores both after the call.
mc_for_build_test:
        lda     mc_for_step_is_var
        beq     for_test_const_step
        ; VAR_FOR_CMP_V/W step, loop, limit, exit
        ldy     #TOK_VAR_FOR_CMP_V
        lda     mc_for_limit_is_var
        bne     :+
        iny
:       sty     mc_new_ir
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
        ldy     #0
        lda     #6
        rts
:       lda     mc_for_limit
        ldy     mc_for_limit+1
        jmp     for_test_x7
for_test_const_step:
        lda     #TOK_VAR_LOAD
        sta     mc_new_ir
        lda     mc_for_var
        sta     mc_new_ir+1
        lda     mc_for_step_val+1
        asl                     ; sign -> carry
        lda     #0
        rol                     ; carry -> 1/0, C=0
        tax
        adc     #TOK_BRANCH_NV0 ; NV0/NV1 (no carry)
        tay
        lda     mc_for_limit_is_var
        beq     for_test_word
        ; CMP_xx_V limitvar
        txa
        asl
        adc     #TOK_CMP_GT_V
        sta     mc_new_ir+2
        lda     mc_for_limit_var
for_test_x7:
        sta     mc_new_ir+3
        sty     mc_new_ir+4
        ldy     mc_for_exit_label
        lda     #0
        sta     mc_new_ir+6
        lda     #7
        rts
for_test_word:
        txa
        asl
        adc     #TOK_CMP_GT_W
        sta     mc_new_ir+2
        lda     mc_for_limit
        sta     mc_new_ir+3
        lda     mc_for_limit+1
        sta     mc_new_ir+4
        lda     mc_for_exit_label
        sta     mc_new_ir+6
        lda     #0
        sta     mc_new_ir+7
        lda     #8
        rts


; Build update+JUMP at mc_new_ir; returns length in A.
mc_for_build_next:
        lda     mc_for_step_is_var
        beq     for_next_const_step
        lda     #TOK_VAR_LOAD
        sta     mc_new_ir
        lda     mc_for_step_var
        sta     mc_new_ir+1
        ldx     #2
        bne     for_next_update  ; always: X != 0
for_next_const_step:
        ldy     #TOK_INCVAR
        lda     mc_for_step_val
        cmp     #1
        bne     for_next_not1
        lda     mc_for_step_val+1
        beq     for_next_incdec
for_next_not1:
        lda     mc_for_step_val
        and     mc_for_step_val+1
        cmp     #$FF
        beq     for_next_dec
        lda     #TOK_NUM
        sta     mc_new_ir
        lda     mc_for_step_val
        sta     mc_new_ir+1
        lda     mc_for_step_val+1
        sta     mc_new_ir+2
        ldx     #3
        bne     for_next_update
for_next_dec:
        iny                     ; DECVAR follows INCVAR
for_next_incdec:
        sty     mc_new_ir
        lda     mc_for_var
        sta     mc_new_ir+1
        ldx     #2
        bne     for_next_jump    ; always: X != 0
for_next_update:
        lda     #TOK_ADD_VAR_STORE
        sta     mc_new_ir,x
        inx
        lda     mc_for_var
        sta     mc_new_ir,x
        inx
        sta     mc_new_ir,x
        inx
for_next_jump:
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
        jsr     mc_apply_empty
        bcs     for_cleanup_markers ; removal of the 2-byte marker changes IR
for_cleanup_next:
        jsr     mc_walk_next
        bne     for_cleanup_loop   ; END falls through to the sort
for_cleanup_done:
        jmp     mc_sort_label_order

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

for_candidate:
        lda     #0
        sta     mc_for_cleanup_count
        sta     mc_for_limit_is_var
        sta     mc_for_step_is_var
        sta     mc_for_limit
        sta     mc_for_limit+1
        sta     mc_for_step_val
        sta     mc_for_step_val+1
        sta     mc_for_value_tok
        lda     mc_w_off
        sta     mc_for_marker
        lda     mc_w_off+1
        sta     mc_for_marker+1
        ; VAR_ADDR v
        jsr     mc_for_next_token
        cmp     #TOK_VAR_ADDR
        bne     for_next
        jsr     mc_for_varn0
        sta     mc_for_var
        ; init value token
        jsr     mc_for_next_token
        cmp     #TOK_PUSH
        bne     for_val_regular
        ; Zero init is PUSH + VAR_STORE_0; removed with the prefix.
        lda     #5
        sta     mc_for_prefix_len
        jsr     mc_for_next_token
        cmp     #TOK_VAR_STORE_0
        ; Plain PUSH followed by a complex init expression: the PUSH is the
        ; FOR address marker, not a value.  Keep prefix_len=5 so it is removed
        ; with the FOR_VAR/VAR_ADDR prefix, and scan the expression.
        bne     for_init_complex_ready
        jsr     mc_for_varn0
        cmp     mc_for_var
        bne     for_next
        lda     #1
        bne     for_init_end_add
for_val_regular:
        lda     #4
        sta     mc_for_prefix_len
        lda     mc_w_tok
        sec
        sbc     #TOK_PUSH_VAR_LOAD
        bcc     for_init_complex_ready
        cmp     #5
        bcs     for_init_complex_ready
        tax
        lda     for_init_value_tab,x
for_val_set:
        sta     mc_for_value_tok
        ; VAR_STORE v
        jsr     mc_for_next_token
        cmp     #TOK_VAR_STORE
        ; Fused push followed by a longer init expression: keep the value
        ; token and scan the rest of the expression for the final store.
        bne     for_init_complex_ready
        jsr     mc_for_varn0
        cmp     mc_for_var
        bne     for_init_complex_ready
for_init_end1:
        lda     #1
        bne     for_init_end_add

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
for_init_complex_next:
        jsr     mc_walk_next
        bpl     for_init_complex_loop
; Long-branch target for the early non-token lookaheads.
for_not_token:
        jmp     for_next
for_init_store:
        jsr     mc_for_varn0
        cmp     mc_for_var
        bne     for_init_complex_next
        beq     for_init_end1  ; always: Z set by equal compare
for_init_addsub:
        ldy     #2
        lda     (mc_w_ptr),y
        cmp     mc_for_var
        bne     for_init_complex_next
        tya
for_init_end_add:
        adc     mc_w_off
        sta     mc_for_init_end
        lda     mc_w_off+1
        adc     #0
        sta     mc_for_init_end+1
for_init_done:
        ; constant or variable limit
        jsr     mc_for_next_token
        cmp     #TOK_VAR_LOAD
        beq     for_lim_var
        cmp     #TOK_0
        beq     for_lim_done       ; limit is already zero
        cmp     #TOK_1
        beq     for_lim_1
        cmp     #TOK_BYTE
        beq     for_lim_byte
        cmp     #TOK_NUM
        beq     for_lim_word
        bne     for_not_token      ; always taken: Z clear after final cmp
for_lim_1:
        inc     mc_for_limit
        bne     for_lim_done
for_lim_var:
        jsr     mc_for_varn0
        cmp     mc_for_var
        beq     for_not_token
        sta     mc_for_limit_var
        inc     mc_for_limit_is_var
        bne     for_lim_done
for_lim_word:
        jsr     mc_for_word0
        stx     mc_for_limit
        sta     mc_for_limit+1
        jmp     for_lim_done
for_lim_byte:
        jsr     mc_for_varn0
        sta     mc_for_limit
for_lim_done:
        ; step push: constant or variable
        jsr     mc_for_next_token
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
        bne     for_not_token_late ; always taken: Z clear after final cmp
for_step_expanded:
        jsr     mc_for_next_token
        cmp     #TOK_1
        beq     for_step_p1
        cmp     #TOK_BYTE
        beq     for_step_byte
        cmp     #TOK_NUM
        beq     for_step_num
        cmp     #TOK_VAR_LOAD
        beq     for_step_var
        bne     for_not_token_late ; always taken: Z clear after final cmp
for_step_var:
        jsr     mc_for_varn0
        cmp     mc_for_var
        beq     for_not_token_late
        sta     mc_for_step_var
        inc     mc_for_step_is_var
        bne     for_step_done
for_step_p1:
        lda     #1
        bne     for_step_store_low
for_step_byte:
        jsr     mc_for_varn0
        beq     for_not_token_late
for_step_store_low:
        sta     mc_for_step_val
        bne     for_step_done
; The later lookaheads share a second in-range trampoline.
for_not_token_late:
        jmp     for_next
for_step_num:
        jsr     mc_for_word0
        stx     mc_for_step_val
        sta     mc_for_step_val+1
for_step_done:
        ; FOR
        jsr     mc_for_next_token
        cmp     #TOK_FOR
        bne     for_not_token_late
        ; CNJUMP exit label
        jsr     mc_for_next_token
        cmp     #TOK_CNJUMP
        bne     for_not_token_late
        jsr     mc_for_word0
        stx     mc_for_exit_label
        ;cmp     #0     ; Z already from the call
        bne     for_not_token_late
        ; Find the matching FOR_NEXT.  Nested loops are handled inside-out:
        ; skip this outer candidate and let a later pass rewrite the inner
        ; loop first.
for_find_next:
        jsr     mc_walk_next
        bmi     for_find_next
        beq     for_not_token_late
        lda     mc_w_tok
        cmp     #TOK_FOR
        beq     for_skip_nested
        cmp     #TOK_FOR_EXIT
        beq     for_find_exit
        cmp     #TOK_FOR_NEXT
        beq     for_have_next
        jsr     mc_for_check_store
        bcs     for_not_token_late
        bcc     for_find_next   ; carry is clear after the not-taken BCS
for_find_exit:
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
        bne     for_find_next   ; the count is at most 32
for_skip_nested:
        lda     mc_for_marker
        adc     #1
        ldx     mc_for_marker+1
        bcc     :+
        inx
:       jsr     mc_walk_seek
        jmp     for_loop

for_next_2:
        jmp     for_next

for_have_next:
        lda     mc_w_off
        sta     mc_for_next_off
        lda     mc_w_off+1
        sta     mc_for_next_off+1
        ; CJUMP body label
        jsr     mc_for_next_token
        cmp     #TOK_CJUMP
        bne     for_next_2
        jsr     mc_for_word0
        stx     mc_for_body_label
        ;cmp     #0     ; Z already from the call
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
        stx     mc_for_test_off
        sta     mc_for_test_off+1
        ; body must be after init_end and before next
        cpx     mc_for_init_end
        sbc     mc_for_init_end+1
        bcc     for_next_2
        ; exit label offset
        lda     mc_for_exit_label
        jsr     mc_for_label_off
        ; exit must be after next
        cpx     mc_for_next_off
        sbc     mc_for_next_off+1
        bcc     for_next_2
        ; header length = test_off - init_end, 1..31
        ; Carry is set after the not-taken BCC above.
        lda     mc_for_test_off
        sbc     mc_for_init_end
        beq     for_next_2
        tax
        lda     mc_for_test_off+1
        sbc     mc_for_init_end+1
        bne     for_next_2
        cpx     #32
        bcs     for_next_2

        ; --- rewrites ---
        ; 0) remove RETURN cleanup FOR_EXIT tokens
        lda     mc_for_cleanup_count
        beq     for_no_cleanup
        ; Adjust the final FOR_EXIT and FOR_NEXT offsets by the number of
        ; bytes removed before them, then reuse the count as the delete index.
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
for_cleanup_del_loop:
        dec     mc_for_cleanup_count
        lda     mc_for_cleanup_count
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
        jsr     mc_apply_empty
        lda     mc_for_cleanup_count
        bne     for_cleanup_del_loop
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
        jsr     mc_apply_empty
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
        sty     mc_new_ir+5
        sta     mc_m_new_len
        jsr     mc_apply_rule
        ; 3b) body label points at the test start
        lda     mc_for_body_label
        jsr     mc_label_target_ptr
        ldy     #0
        lda     mc_for_init_end
        sta     (tmp1),y
        iny
        lda     mc_for_init_end+1
        sta     (tmp1),y

        ; 4) convert init push to value token.  The value token is always
        ; immediately after FOR_VAR and its two-byte VAR_ADDR operand.
        lda     mc_for_value_tok
        beq     for_no_value
        lda     mc_for_marker
        sta     tmp1
        lda     mc_for_marker+1
        clc
        adc     mc_ir_page
        sta     tmp1+1
        ldy     #4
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
        jsr     mc_apply_empty
        jsr     mc_sort_label_order
        jmp     for_scan
.export mc_for_rewrite

.assert TOK_PUSH_VAR_LOAD + 1 = TOK_PUSH_NUM, error, "init token table order"
.assert TOK_PUSH_NUM + 1 = TOK_PUSH_BYTE, error, "init token table order"
.assert TOK_PUSH_BYTE + 1 = TOK_PUSH_0, error, "init token table order"
.assert TOK_PUSH_0 + 1 = TOK_PUSH_1, error, "init token table order"
.assert TOK_CMP_LT_V = TOK_CMP_GT_V + 2, error, "compare token order"
.assert TOK_DECVAR = TOK_INCVAR + 1, error, "INCVAR/DECVAR order"
.assert TOK_CMP_LT_W = TOK_CMP_GT_W + 2, error, "compare token order"
.assert TOK_BRANCH_NV1 = TOK_BRANCH_NV0 + 1, error, "compare token order"
.assert TOK_VAR_FOR_CMP_W = TOK_VAR_FOR_CMP_V + 1, error, "VAR_FOR compare order"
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
for_saddr_set_tab_off = <(for_saddr_set_tab - for_tok_tab)
for_saddr_clear_tab:
        .byte TOK_POKE, TOK_DPOKE, TOK_INC, TOK_DEC
        .byte TOK_BYTE_POKE, TOK_NUM_POKE, TOK_COPY_STR
.ifdef FASTBASIC_FP
        .byte TOK_FP_STORE
.endif
        .byte $FF
for_saddr_clear_tab_off = <(for_saddr_clear_tab - for_tok_tab)
