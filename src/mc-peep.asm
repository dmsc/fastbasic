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
; The native matcher walks the IR token stream and applies the generated
; peephole rule tables.  Patterns support literal tokens and the generated
; capture opcodes; guards and actions are dispatched through the tables.
; Replacements support literal tokens, REPL_W, REPL_B and REPL_RAW.
;
; The matcher restarts from the first IR item after every successful rewrite.
; That keeps label/reference relocation simple and converges to the same fixed
; point as the host engine.

        .export         mc_peep_run
        .export         mc_apply_rule, mc_apply_empty
        .exportzp       mc_m_op, mc_m_op_hi
        .export         action_append_span
        .exportzp       mc_m_span_start, mc_m_span_end
        .exportzp       mc_m_rule, mc_m_end, mc_m_new_len
        .exportzp       mc_cap_lo, mc_cap_hi
        .export         mc_cap_kind
        .export         mc_new_ir
        .export         mc_label_target_ptr, mc_label_mul3
        .export         mc_add_delta
        .exportzp       mc_m_delta
        .export         match_fail, action_shorten_byte, action_add_num, action_sub_neg, action_poke_byte_const, action_poke_num, action_for_var, action_neg
        .export         action_ushl, action_shl8, action_sub, action_put, action_and, action_or, action_xor, action_comp0
        .export         action_gt_not, action_lt_not, action_mul, action_div, action_mod, action_iochn_call, action_iochn_num, action_iochn
        .export         action_main_color_num, action_main_color, action_print_color_num, action_num_poke_dedup, action_peek, action_str_idx, action_retarget_jump, action_retarget_cjump
        .export         action_retarget_cnjump, action_num_cnjump, action_num_cjump, action_keep, action_print_char_string, guard_fail, guard_v0_v1, guard_w0_eq_256
        .export         guard_w0_eq_4, guard_w0_eq_2, guard_w0_eq_1, guard_w0_eq_0, guard_w0_1_v1_v2, guard_w1_1_v0_v2, guard_w2_1_v0_v1, guard_w0_byte
        .export         guard_w0_ne_0, guard_b1_print_color, guard_b0_print_color, guard_w0_w2_low_eq, guard_w0_gt_255, guard_can_retarget, guard_l0_eq_l1, guard_v1_zero_l0_eq_l2
        .export         guard_str0_short_color

        .importzp       mc_ir_end, mc_ir_page, mc_target_base, mc_ref_base
        .importzp       end_ptr, buf_ptr
        .importzp       mc_label_order_base
        .import         mc_label_order_count
        .import         mc_rebuild_label_order
        .importzp       mc_tables_end, mc_ref_count, mc_code_ptr, mc_final_pass
        .importzp       mc_total_bytes, mc_scan_target, mc_patch
        .importzp       mc_ref_limit
        .importzp       mc_phase_count
        .importzp       TOK_BYTE_POKE, TOK_NUM_POKE, TOK_FOR_VAR
        .importzp       TOK_VAR_ADDR, TOK_PUSH, TOK_VAR_STORE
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
        .import         mc_tok_class_get, mc_lay_label
        .import         mc_rule_buckets, mc_rule_page_start
        .import         mc_check_tok
        .importzp       label_count
        .importzp       tmp1, tmp2, tmp3, divmod_sign, move_source, move_dest
        .import         move_up, move_dwn, neg_AX

        .include        "atari.inc"
        .include        "mc-walker.inc"

; Matcher state.  mc_m_pat is an offset into the current rule block at m_ptr;
; mc_m_op is still a full pointer into the IR for operand reads.
        .segment        "MCZP": zeropage
mc_m_op:        .res    1
mc_m_op_hi:     .res    1

; The matcher operand pointer is dead once the passes finish.  Rebuild-refs
; reuses it as the patch offset; code generation later reuses it for the
; variable heap page and the USR nesting depth.
        .exportzp       mc_heap_page, mc_usr_depth
mc_ref_patch =  mc_m_op
mc_heap_page =  mc_m_op
mc_usr_depth =  mc_m_op_hi

; The label-order sort scratch is dead between DATA extraction and label
; cleanup; reuse it for peephole-only counters.
mc_m_caps =     mc_sort_i
mc_m_rep_left = mc_sort_j
; The code-generation staging pointer and pass selector are dead during the
; analysis passes; peephole reuses them for its own state.
mc_m_old_end =  mc_code_ptr
mc_phase_changed = mc_final_pass
; The label-conversion size is dead after parsing; reuse its word for the
; retarget helpers during the peephole pass.
mc_ret_label =  mc_total_bytes
mc_ret_new =    mc_total_bytes+1
; The label-conversion scan pointer is dead after parsing; reuse its word for
; the peephole phase state.
mc_main_phase = mc_scan_target
mc_phase =      mc_scan_target+1
; The label-conversion patch cursor is dead after parsing.  The span
; terminator and pending flag are phase-disjoint, so they share its low byte;
; the high byte holds the peephole group-changed flag.
mc_m_span_term =    mc_patch
mc_m_span_pending = mc_patch
mc_group_changed =  mc_patch+1

; mc_ref_count is only initialized by mc_rebuild_refs after the peephole
; passes, so it can hold the current rule bucket's end pointer here.
mc_bucket_end = mc_ref_count

; The source reader is finished before matching starts, so its parser buffer
; pointer is free to hold the current rule-block base.
m_ptr = buf_ptr
mc_m_start = end_ptr

; The parser's variable-name scratch is dead after the parse.  Reuse its seven
; contiguous bytes for the hottest pass state.
        .importzp       mc_parser_zp, mc_parser_tail, mc_parser_loop
        .importzp       mc_parser_reloc, mc_parser_laddr
mc_m_end =      mc_parser_zp
mc_m_new_len =  mc_parser_zp + 2
mc_m_tmp =      mc_parser_zp + 3
mc_m_pat =      mc_parser_zp + 4
mc_m_rule =     mc_parser_zp + 5
mc_m_flags =    mc_parser_zp + 6
mc_m_last =     mc_parser_tail
mc_state_color = mc_parser_loop
mc_state_color_pending = mc_parser_loop + 1
mc_state_ioch = mc_parser_reloc
mc_state_ioch_pending = mc_parser_reloc + 1
.assert mc_state_ioch = mc_state_color + 4, lderror, "peephole state layout"
mc_sv_next =    mc_parser_laddr

        .segment "BSS"
mc_cap_kind:    .res    8
mc_cap_len:     .res    8
; The rewrite contract rejects lengths >= 32; a 31-byte span plus the
; three-byte NUM_POKE suffix is the largest temporary replacement.
mc_new_ir:      .res    34

        .segment "MCZP_EXT": zeropage
mc_mul3_tmp:    .res    1
mc_cap_lo:      .res    8
mc_cap_hi:      .res    8

        .segment "MCZP_EXT2": zeropage
mc_m_span_start: .res   2
mc_m_span_end:  .res   2
mc_m_delta:     .res    1

        .segment "MCGEN"
;----------------------------------------------------------------------
; Run the simple-rule subset to a fixed point.
;----------------------------------------------------------------------
mc_peep_run:
        ldx     #0
phase_loop:
.ifdef MC_PEEP_PHASE_LIMIT
        cpx     #MC_PEEP_PHASE_LIMIT
.else
        cpx     #mc_phase_count
.endif
        bcs     peep_done
        stx     mc_phase
        jsr     mc_run_phase
        ; Host do-while group: mc-pre, label-target, iochn, main.
        ldx     mc_phase
        cpx     #2
        bne     :+
        lda     #0
        sta     mc_group_changed
:       lda     mc_phase_changed
        beq     :+
        inc     mc_group_changed
:       cpx     #5
        bne     :+
        lda     mc_group_changed
        beq     :+
        ldx     #1
:       inx
        bne     phase_loop
peep_done:
        rts

; Run one phase (in X) to a fixed point.
mc_run_phase:
        lda     #0
        sta     mc_phase_changed
        sta     mc_state_color
        sta     mc_state_color_pending
        sta     mc_state_ioch
        sta     mc_state_ioch_pending
        cpx     #5
        bne     :+
        lda     #$80
:
        sta     mc_main_phase
        jsr     mc_walk_first
item_loop:
        ; Labels are statement boundaries; print color and channel state are
        ; statement-local and reset by the generated tokens before any label.
        bmi     next_item
        ; Dispatch through a sixteen-token page index into the sorted bucket
        ; table.  Pages are short, so a small linear scan beats binary search.
        ldx     mc_w_tok
        txa
        lsr
        lsr
        lsr
        lsr
        tay
        lda     mc_rule_page_start+1,y
        sta     tmp2
        lda     mc_rule_page_start,y
        tay
find_rule_loop:
        cpy     tmp2
        bcs     next_item
        txa
        cmp     mc_rule_buckets,y
        beq     find_rule_hit
        bcc     next_item
        iny
        iny
        iny
        bne     find_rule_loop
find_rule_hit:
        lda     mc_rule_buckets+1,y
        sta     m_ptr
        lda     mc_rule_buckets+2,y
        sta     m_ptr+1
        lda     mc_rule_buckets+4,y
        sta     mc_bucket_end
        lda     mc_rule_buckets+5,y
        sta     mc_bucket_end+1
        lda     mc_w_next
        sta     mc_sv_next
        jmp     try_rule
next_item:
        jsr     mc_walk_next
        bne     item_loop
phase_done:
        rts
try_rule:
        lda     m_ptr
        cmp     mc_bucket_end
        lda     m_ptr+1
        sbc     mc_bucket_end+1
        bcs     next_item
        ldy     #0
        lda     (m_ptr),y
        ; Clear the main bit for accepted rules; C set means phase mismatch.
        ; mc_m_flags becomes bit7=guard, bit6=action, bits0-4=length.
        eor     mc_main_phase
        sec
        rol
        sta     mc_m_flags
        bcs     next_rule
        iny
        ; ASL exposes action in N and leaves the guard flag in carry.
        asl
        bpl     no_action
        iny
        iny
no_action:
        bcc     no_guard
        iny
        iny
no_guard:
        bit     mc_main_phase
        bmi     no_phase
        lda     (m_ptr),y
        cmp     mc_phase
        bne     next_rule
        iny
no_phase:
        sty     mc_m_pat        ; pattern offset from m_ptr
        jsr     mc_match_rule
        bcs     matched
restore_rule:
        jsr     mc_restore_walk
next_rule:
        lda     mc_m_flags
        lsr
        and     #$1F
        adc     m_ptr
        sta     m_ptr
        bcc     try_rule
        inc     m_ptr+1
        bcs     try_rule
matched:
        jsr     mc_apply_rule
        bcc     restore_rule
        inc     mc_phase_changed
seek:
        lda     mc_m_start
        ldx     mc_m_start+1
        jsr     mc_walk_seek
        bne     seek_again
        rts
seek_again:
        jmp     item_loop

;----------------------------------------------------------------------
; Rebuild the label-reference table from the IR after peephole.  Label
; operands contain label numbers, so moving, dropping or changing a label
; is just a normal token rewrite; this pass finds the final patch offsets.
; Returns carry set if the rebuilt table would exceed the parser's original
; reference capacity.
;----------------------------------------------------------------------
rebuild_ref_overflow:
        sec
        rts

mc_rebuild_refs:
.export mc_rebuild_refs
        lda     #0
        sta     mc_ref_count
        sta     mc_ref_count+1
        jsr     mc_walk_first
        jmp     rebuild_ref_loop
rebuild_ref_token:
        ldx     mc_w_tok
        jsr     mc_tok_class_get
        lda     mc_lay_label,y
        cmp     #$FF
        beq     rebuild_ref_next
        sta     tmp2

        ; capacity check
        lda     mc_ref_count
        cmp     mc_ref_limit
        lda     mc_ref_count+1
        sbc     mc_ref_limit+1
        bcs     rebuild_ref_overflow

        ; patch = mc_w_off + 1 + label operand offset
        sec
        lda     mc_w_off
        adc     tmp2
        sta     mc_ref_patch
        lda     mc_w_off+1
        adc     #0
        sta     mc_ref_patch+1

        ; label number = word at the patch offset + IR page
        clc
        lda     mc_ref_patch
        sta     tmp1
        lda     mc_ref_patch+1
        adc     mc_ir_page
        sta     tmp1+1

        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        sta     tmp2+1

        ; destination = ref_base + count * 3
        lda     mc_ref_count
        asl
        sta     tmp1
        lda     mc_ref_count+1
        rol
        sta     tmp1+1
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
; Dispatch beside the loop exits so both conditional branches stay in range.
rebuild_ref_loop:
        bmi     rebuild_ref_next
        beq     rebuild_ref_done
        jmp     rebuild_ref_token

rebuild_ref_done:
        clc
        rts

;----------------------------------------------------------------------
; Drop labels that no IR reference uses.  Target slots are not compacted;
; unused entries are marked undefined ($FE), so label numbers in the IR stay
; valid.
;----------------------------------------------------------------------
mc_remove_unused_labels:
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
        bcc     unused_ref_loop ; C=0 if tmp1/tmp+1 < $FFFF
unused_ref_done:

        ; Bit 7 marks referenced targets.  Drop the others and clear the bit.
        ldx     #0
unused_drop_loop:
        cpx     label_count
        beq     unused_drop_done
        txa
        pha
        jsr     mc_label_target_ptr
        pla
        tax
        ldy     #2
        lda     (tmp1),y
        cmp     #$FE
        beq     unused_drop_next
        bmi     unused_drop_used
        lda     #$FE
        sta     (tmp1),y
        bne     unused_drop_next
unused_drop_used:
        and     #$7F
        sta     (tmp1),y
unused_drop_next:
        inx
        bne     unused_drop_loop        ; X!=0 if label_count < $100
unused_drop_done:
        jmp     mc_rebuild_label_order
.export mc_remove_unused_labels

; A = high byte, Y = low byte; build a three-byte TOK_NUM item.
action_num_done:
        sta     mc_new_ir+2
        sty     mc_new_ir+1
        lda     #1
        sta     mc_new_ir
action_len3_done:
        lda     #3
        sta     mc_m_new_len
        sec
        rts

; TOK_NUM x TOK_PUSH TOK_NUM y TOK_ADD -> TOK_NUM (x+y)
action_add_num:
        clc
        lda     mc_cap_lo
        adc     mc_cap_lo+1
        tay
        lda     mc_cap_hi
        adc     mc_cap_hi+1
        jmp     action_num_done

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
        jmp     action_len4_done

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
        ; Every caller appends at most three bytes, and mc_apply_rule rejects
        ; a final length of 32 or more.  Reject earlier to keep the temporary
        ; replacement inside mc_new_ir.
        cmp     #32
        bcs     action_span_fail
        lda     mc_m_span_start
        sta     move_source
        lda     mc_m_span_start+1
        adc     mc_ir_page
        sta     move_source+1
        lda     #<mc_new_ir
        clc
        adc     mc_m_new_len
        sta     move_dest
        lda     #>mc_new_ir
        adc     #0
        sta     move_dest+1
        ldy     tmp1
        beq     action_span_done
        dey
action_span_copy:
        lda     (move_source),y
        sta     (move_dest),y
        dey
        bpl     action_span_copy
action_span_done:
        lda     tmp2
        sta     mc_m_new_len
        sec
        rts
action_span_fail:
        clc
        rts

; NUM x NEG -> NUM -x
action_neg:
        sec
        lda     #0
        sbc     mc_cap_lo
        tay
        lda     #0
        sbc     mc_cap_hi
        jmp     action_num_done

; NUM x USHL -> NUM 2x
action_ushl:
        clc
        lda     mc_cap_lo
        adc     mc_cap_lo
        tay
        lda     mc_cap_hi
        adc     mc_cap_hi
        jmp     action_num_done

; NUM x SHL8 -> NUM x*256
action_shl8:
        ldy     #0
        lda     mc_cap_lo
        jmp     action_num_done

; NUM x PUSH NUM y SUB -> NUM x-y
action_sub:
        sec
        lda     mc_cap_lo
        sbc     mc_cap_lo+1
        tay
        lda     mc_cap_hi
        sbc     mc_cap_hi+1
        jmp     action_num_done

; NUM x PUT -> BYTE_PUT x
action_put:
        lda     #TOK_BYTE_PUT
        sta     mc_new_ir
        jmp     action_byte_done

; NUM x PUSH NUM y BIT_AND/OR/EXOR -> NUM (x op y)
action_and:
        lda     mc_cap_lo
        and     mc_cap_lo+1
        tay
        lda     mc_cap_hi
        and     mc_cap_hi+1
        jmp     action_num_done
action_or:
        lda     mc_cap_lo
        ora     mc_cap_lo+1
        tay
        lda     mc_cap_hi
        ora     mc_cap_hi+1
        jmp     action_num_done
action_xor:
        lda     mc_cap_lo
        eor     mc_cap_lo+1
        tay
        lda     mc_cap_hi
        eor     mc_cap_hi+1
        jmp     action_num_done

; NUM x COMP_0 -> NUM (x != 0)
action_comp0:
        lda     mc_cap_lo
        ora     mc_cap_hi
        beq     :+
        lda     #1
:       tay
        lda     #0
        jmp     action_num_done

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
        jmp     action_len4_done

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

; Common result writer: A/X (low/high) -> NUM.
action_store_num:
        tay
        txa
        jmp     action_num_done

; Compiler-only arithmetic wrappers.  These enter the runtime fixups after
; their interpreter-stack reads, so constant folding does not touch stack_l/h.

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
        bpl     do_rts
        jmp     neg_AX

do_mod:
        jsr     do_divmod_setup
        ldx     tmp2+1
        bit     divmod_sign
        bvc     do_rts
        jmp     neg_AX
do_rts: rts

; NUM x PUSH NUM y MUL -> NUM x*y
action_mul:
        lda     mc_cap_lo
        sta     tmp1
        lda     mc_cap_hi
        sta     tmp1+1
        lda     mc_cap_lo+1
        ldx     mc_cap_hi+1
        sta     tmp3
        lsr     tmp1+1
        ror     tmp1
        jsr     mul_fixup
        dec     sptr                 ; mul_fixup executed NEXT_INCSP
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
        tax
        bne     action_store_num
action_div_negative_zero:
        lda     #1
        ldx     #0
        beq     action_store_num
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
        sta     tmp1
        lda     mc_m_start+1
        adc     mc_ir_page
        sta     tmp1+1
        ldy     mc_m_new_len
        beq     action_keep_done
        dey
action_keep_loop:
        lda     (tmp1),y
        sta     mc_new_ir,y
        dey
        bpl     action_keep_loop
action_keep_done:
        sec
        rts

; TOK_CALL: default channel.
action_iochn_call:
        lda     #0
        sta     mc_state_ioch
        sta     mc_state_ioch_pending
        beq     action_keep

; IOCH state is four bytes above COLOR state, so both can share an
; update tail selected by X = 0 (color) or 4 (channel).
; TOK_NUM x TOK_IOCHN: remember constant channel changes.
action_iochn_num:
        ldx     #4
        bne     mc_state_num       ; always: X != 0

; TOK_NUM x TOK_BYTE_POKE PRINT_COLOR in the main phase: drop a redundant
; constant color change, otherwise remember it.
action_main_color_num:
        ldx     #0
mc_state_num:
        lda     mc_cap_lo
        cmp     mc_state_color,x
        bne     :+
        ; fall through to shared zero-length return
action_zero_len:
        sec
        rts
:       sta     mc_state_color,x
        lda     #1
        sta     mc_state_color+1,x
        bne     action_keep

; TOK_IOCHN: an expression channel change is unknown unless it was just
; consumed with a preceding NUM.
action_iochn:
        ldx     #4
        bne     mc_state_unknown   ; always: X != 0

; TOK_BYTE_POKE PRINT_COLOR in the main phase: pending color value is
; consumed, otherwise the color becomes unknown.
action_main_color:
        ldx     #0
mc_state_unknown:
        lda     mc_state_color+1,x
        beq     :+
        lda     #0
        sta     mc_state_color+1,x
        beq     action_keep
:       lda     #$FF
        sta     mc_state_color,x
        bne     action_keep

; TOK_NUM x TOK_BYTE_POKE PRINT_COLOR in the print-char phase: remember the
; color for following short strings.
action_print_color_num:
        lda     mc_cap_lo
        sta     mc_state_color
        lda     #1
        sta     mc_state_color_pending
        bne     action_keep

;;; NUM x NUM_POKE a NUM y NUM_POKE b, with equal low bytes: drop NUM y.
action_num_poke_dedup:
        clc
        lda     mc_m_start
        sta     tmp1
        lda     mc_m_start+1
        adc     mc_ir_page
        sta     tmp1+1
        ldy     #5
:       lda     (tmp1),y
        sta     mc_new_ir,y
        dey
        bpl     :-
        lda     #TOK_NUM_POKE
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
action_len4_done:
        lda     #4
        sta     mc_m_new_len
        sec
        rts

; NUM x PEEK -> BYTE_PEEK x
action_peek:
        lda     #TOK_BYTE_PEEK
        sta     mc_new_ir
        jmp     action_byte_done

;----------------------------------------------------------------------
; Label-target support.  All IR label operands are label numbers.
;----------------------------------------------------------------------

; Code generation reuses the CODE segment as its output buffer while the
; walker still resolves label targets.  Keep this helper in MCGEN so generated
; bytes cannot overwrite it.
        .segment "MCGEN"
; A = label number; return XA = label * 3 (A low, X high), preserving Y.
mc_label_mul3:
        sta     mc_mul3_tmp
        asl
        pha
        lda     #0
        rol
        tax
        pla
        adc     mc_mul3_tmp
        bcc     :+
        inx
:       rts

; tmp1 = target table pointer for A = label number.  X is scratch; callers
; that keep a loop index in X save it around this call.
mc_label_target_ptr:
        jsr     mc_label_mul3
        clc
        adc     mc_target_base
        sta     tmp1
        txa
        adc     mc_target_base+1
        sta     tmp1+1
        rts
        .segment "MCGEN"

; Guard/action helper.  Uses label capture 0.  Returns carry set when the
; target falls through to RET or another JUMP with a different label.
; mc_ret_new is the new label number, or $FF for RET.
mc_retarget_info:
        lda     mc_cap_lo
        cmp     label_count
        bcs     retarget_no
        jsr     mc_label_target_ptr
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        sta     tmp2+1
        iny
        lda     (tmp1),y
        bne     retarget_no
        ; Convert the target offset to an absolute pointer, then bound it.
        lda     tmp2
        sta     tmp1
        lda     tmp2+1
        clc
        adc     mc_ir_page
        sta     tmp1+1
        lda     tmp1
        cmp     mc_ir_end
        lda     tmp1+1
        sbc     mc_ir_end+1
        bcs     retarget_no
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
retarget_sto:
        sta     mc_ret_new
        sec
        rts
retarget_ret:
        lda     #$FF
        bne     retarget_sto
retarget_no:
        clc
        rts

; Emit A (jump opcode) or Y (ret opcode) using mc_ret_new.
action_retarget_emit:
        sta     tmp2
        lda     mc_ret_new
        cmp     #$FF
        beq     :+
        sta     mc_new_ir+1
        lda     tmp2
        sta     mc_new_ir
        lda     #0
        sta     mc_new_ir+2
        jmp     action_len3_done
:       tya
        sta     mc_new_ir
        lda     #1
        sta     mc_m_new_len
        sec
action_ret:
        rts

action_retarget_jump:
        jsr     mc_retarget_info
        bcc     action_ret
        lda     #TOK_JUMP
        ldy     #TOK_RET
        bne     action_retarget_emit

action_retarget_cjump:
        jsr     mc_retarget_info
        bcc     action_ret
        lda     #TOK_CJUMP
        ldy     #TOK_CRET
        bne     action_retarget_emit

action_retarget_cnjump:
        jsr     mc_retarget_info
        bcc     action_ret
        lda     #TOK_CNJUMP
        ldy     #TOK_CNRET
        bne     action_retarget_emit

; NUM x CNJUMP target: nonzero -> JUMP, zero -> remove.
action_num_cnjump:
        lda     mc_cap_lo
        ora     mc_cap_hi
        bne     action_emit_jump
retarget_remove:
        jmp     action_zero_len

; NUM x CJUMP target: zero -> JUMP, nonzero -> remove.
action_num_cjump:
        lda     mc_cap_lo
        ora     mc_cap_hi
        bne     retarget_remove
action_emit_jump:
        lda     #TOK_JUMP
        sta     mc_new_ir
        lda     mc_cap_lo+1
        sta     mc_new_ir+1
        lda     #0
        sta     mc_new_ir+2
        jmp     action_len3_done

; TOK_CSTRING s TOK_PRINT_STR -> BYTE_PUT chars, when s is short and
; the print color is known.
action_print_char_string:
        clc
        lda     mc_cap_lo
        sta     tmp1
        lda     mc_cap_hi
        adc     mc_ir_page
        sta     tmp1+1
        lda     #0
        tay
        tax
        lda     (tmp1),y
        sta     tmp2
        beq     apcs_done
        iny
apcs_loop:
        lda     #TOK_BYTE_PUT
        sta     mc_new_ir,x
        inx
        lda     (tmp1),y
        eor     mc_state_color
        sta     mc_new_ir,x
        inx
        iny
        dec     tmp2
        bne     apcs_loop
        stx     mc_m_new_len
apcs_done:
        sec
action_ret_2:
        rts

; NUM x SADDR <span> POKE -> <span> BYTE_POKE x
action_poke_byte_const:
        jsr     action_append_span
        bcc     action_ret_2
        sec
        lda     #TOK_BYTE_POKE
        jmp     mc_emit_token_var

; NUM x SADDR <span> POKE -> <span> NUM_POKE x
action_poke_num:
        jsr     action_append_span
        bcc     action_ret_2
        sec
        lda     #TOK_NUM_POKE
        jsr     mc_emit_token_var
        lda     mc_cap_hi
        jmp     mc_emit_byte

; VAR_ADDR v SADDR PUSH <span> DPOKE DPOKE -> FOR_VAR v ... VAR_STORE v
action_for_var:
        lda     #TOK_FOR_VAR
        jsr     mc_emit_token_var
        lda     #TOK_VAR_ADDR
        jsr     mc_emit_token_var
        lda     #TOK_PUSH
        jsr     mc_emit_byte
        jsr     action_append_span
        bcc     :+
        sec
        lda     #TOK_VAR_STORE
        jsr     mc_emit_token_var
:       rts

; Emit A then the low byte of the current capture.  A is the token and carry
; is preserved, so callers can request a success return with SEC.
mc_emit_token_var:
        jsr     mc_emit_byte
        lda     mc_cap_lo
        jmp     mc_emit_byte

; TOK_NUM x -> TOK_BYTE x
action_shorten_byte:
        lda     #2
        sta     mc_new_ir
action_byte_done:
        lda     mc_cap_lo
        sta     mc_new_ir+1
        lda     #2
        sta     mc_m_new_len
        sec
        rts

; %v:x == %v:y
guard_v0_v1:
        lda     mc_cap_lo
        cmp     mc_cap_lo+1        ; equality leaves carry set
        bne     guard_fail
        rts

; %w:slot == constant
guard_w0_eq_0:
        lda     mc_cap_lo
        ora     mc_cap_hi
        bne     guard_fail
        sec
        rts
guard_w0_ne_0:
        lda     mc_cap_lo
        ora     mc_cap_hi
        beq     guard_fail
        sec
        rts
guard_w0_eq_1:
        ldx     #1
        bne     guard_w0_eq_x
guard_w0_eq_2:
        ldx     #2
        bne     guard_w0_eq_x
guard_w0_eq_4:
        ldx     #4
guard_w0_eq_x:
        txa
        cmp     mc_cap_lo          ; equality leaves carry set
        bne     guard_fail
        lda     mc_cap_hi
        bne     guard_fail
        rts
guard_w0_eq_256:
        lda     mc_cap_lo
        bne     guard_fail
        lda     mc_cap_hi
        cmp     #1
        beq     sec_ret
guard_fail:
        clc
        rts

; word2 == 1 and varn0 == varn1
guard_w2_1_v0_v1:
        lda     mc_cap_lo+2
        cmp     #1
        bne     guard_fail
        lda     mc_cap_hi+2
        bne     guard_fail
        jmp     guard_v0_v1

; word0 == 1 and varn1 == varn2
guard_w0_1_v1_v2:
        jsr     guard_w0_eq_1
        bcc     guard_fail
        lda     mc_cap_lo+1
        cmp     mc_cap_lo+2        ; equality leaves carry set
        bne     guard_fail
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
sec_ret:
        sec
        rts

; word0 fits in a byte (host m.word() range 0..255)
guard_w0_byte:
        lda     mc_cap_hi
        beq     sec_ret
        clc
        rts

; capture 0/1 is the PRINT_COLOR byte operand
guard_b0_print_color:
        lda     mc_cap_lo
        cmp     #PRINT_COLOR       ; equality leaves carry set
        bne     guard_fail
        rts
guard_b1_print_color:
        lda     mc_cap_lo+1
        cmp     #PRINT_COLOR
        bne     guard_fail
        rts

; low bytes of word captures 0 and 2 are equal
guard_w0_w2_low_eq:
        lda     mc_cap_lo
        cmp     mc_cap_lo+2        ; equality leaves carry set
        bne     guard_fail
        rts

; capture 0 is a positive word greater than 255
guard_w0_gt_255:
        lda     mc_cap_hi
        beq     guard_fail
        bpl     sec_ret

; label target can be retargeted
guard_can_retarget = mc_retarget_info

; label ref capture 0 == label marker capture 1; this is the same byte
; comparison and carry contract as the varn-equality guard.
guard_l0_eq_l1 = guard_v0_v1

; word capture 1 == 0 and label ref capture 0 == label marker capture 2
guard_v1_zero_l0_eq_l2:
        lda     mc_cap_lo+1
        ora     mc_cap_hi+1
        bne     guard_fail
        jmp     guard_w0_w2_low_eq

; string capture 0 is shorter than 3 and print color is known
guard_str0_short_color:
        lda     mc_cap_len
        cmp     #3
        bcs     guard_fail
        lda     mc_state_color
        cmp     #$FF
        beq     guard_fail
        sec
        rts


;----------------------------------------------------------------------
; Walker state restore.  Only the label-order index is saved separately.
;----------------------------------------------------------------------
mc_restore_walk:
        ; Both callers arrive via BCC: carry is clear for the page add below.
        ; mc_match_rule saved the item start before touching the walker.
        lda     mc_m_start
        sta     mc_w_off
        sta     mc_w_ptr
        lda     mc_m_start+1
        sta     mc_w_off+1
        adc     mc_ir_page
        sta     mc_w_ptr+1
        lda     mc_sv_next
        sta     mc_w_next
        inc     mc_w_have
        ; Reload the token byte at the restored pointer.
        ldy     #0
        lda     (mc_w_ptr),y
        sta     mc_w_tok
        rts

;----------------------------------------------------------------------
; Match one rule.  X = rule number, current walker item is IR_TOKEN.
; Returns carry set when matched and the replacement is built.
;----------------------------------------------------------------------
mc_match_rule:
        lda     mc_w_off
        sta     mc_m_start
        lda     mc_w_off+1
        sta     mc_m_start+1

        ; The dispatcher has set mc_m_pat to the pattern and the first literal
        ; is implicit in the token bucket.  Set the carry used below to form
        ; mc_m_op = mc_w_ptr + 1.
        sec
        jsr     mc_match_literal_state

match_loop:
        jsr     mc_pat_fetch
        cmp     #192
        bcc     match_literal
        eor     #192
        tax
        lda     match_tab_hi,x
        pha
        lda     match_tab_lo,x
        pha
        rts

match_tab_lo:
        .byte   <(match_end-1), <(match_c-1), <(match_b-1), <(match_b-1)
        .byte   <(match_l-1), <(match_L-1), <(match_s-1), <(match_span-1)
        .repeat 19
        .byte   <(match_compact-1)
        .endrepeat
match_tab_hi:
        .byte   >(match_end-1), >(match_c-1), >(match_b-1), >(match_b-1)
        .byte   >(match_l-1), >(match_L-1), >(match_s-1), >(match_span-1)
        .repeat 19
        .byte   >(match_compact-1)
        .endrepeat

; Record the token just consumed and reset per-literal capture state.
; Both callers arrive with carry set by a successful token comparison.
mc_match_literal_state:
        lda     mc_w_off
        sta     mc_m_last
        lda     mc_w_off+1
        sta     mc_m_last+1
        lda     #0
        sta     mc_m_caps
        lda     mc_w_ptr
        adc     #0
        sta     mc_m_op
        lda     mc_w_ptr+1
        adc     #0
        sta     mc_m_op_hi
        rts

match_literal:
        sta     mc_m_tmp
        lda     mc_m_span_pending
        beq     match_literal_walk
        lda     #0
        sta     mc_m_span_pending
        lda     mc_m_tmp
        cmp     mc_w_tok
        bne     match_not_item
        beq     match_literal_ok ; always taken
match_literal_walk:
        jsr     mc_walk_next
        ; Valid IR ends with a TOK_END token, so literal matching can fail on
        ; that token but cannot advance to IR_END here.
        bmi     match_not_item
        lda     mc_m_tmp
        cmp     mc_w_tok
        bne     match_not_item
match_literal_ok:
        jsr     mc_match_literal_state
        jmp     match_loop

match_l:
        jsr     mc_pat_slot
match_l_after_slot:
        jsr     mc_operand_word
        lda     #4
        bne     match_store_capture ; always taken: A != 0

match_w:
        jsr     mc_pat_slot
match_w_after_slot:
        jsr     mc_operand_word
        lda     #1
; A = capture kind, tmp2/tmp2+1 = low/high value.
match_store_capture:
        ldx     mc_m_tmp
        sta     mc_cap_kind,x
        lda     tmp2
        sta     mc_cap_lo,x
        lda     tmp2+1
        sta     mc_cap_hi,x
        jmp     match_loop

; Shared long-branch target for matcher item rejections.
match_not_item:
        clc
        rts

match_L:
        jsr     mc_pat_slot
        jsr     mc_walk_next
        bpl     match_not_item
        ldx     mc_m_tmp
        lda     #5
        sta     mc_cap_kind,x
        lda     mc_w_label
        sta     mc_cap_lo,x
        lda     #0
        sta     mc_cap_hi,x
        jmp     match_loop
match_s:
        jsr     mc_pat_slot
        ; The preceding literal must have been TOK_CSTRING.
        clc
        lda     mc_m_last
        sta     tmp1
        lda     mc_m_last+1
        adc     mc_ir_page
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        cmp     #TOK_CSTRING
        bne     match_not_item
        iny
        lda     (tmp1),y
        ldx     mc_m_tmp
        sta     mc_cap_len,x
        lda     #6
        sta     mc_cap_kind,x
        lda     mc_m_last
        adc     #0
        sta     mc_cap_lo,x
        lda     mc_m_last+1
        adc     #0
        sta     mc_cap_hi,x
        jmp     match_loop

; Compact capture operators share the low three table-index bits.  Every
; group starts at a multiple of eight, so the slot is X & 7.
match_compact:
        inc     mc_m_caps
        txa
        and     #7
        sta     mc_m_tmp
        cpx     #16
        bcc     match_v_after_slot
        cpx     #24
        bcc     match_w_after_slot
        bcs     match_l_after_slot

match_span:
        jsr     mc_pat_fetch
        sta     mc_m_span_term
        jsr     mc_pat_fetch
        jsr     mc_walk_next
        beq     match_not_item
        bmi     match_not_item
        lda     mc_w_off
        sta     mc_m_span_start
        lda     mc_w_off+1
        sta     mc_m_span_start+1
span_loop:
        lda     mc_w_tok
        cmp     mc_m_span_term
        beq     span_found
        ldx     #0                  ; for_span_bad_tab
        jsr     mc_check_tok
        beq     match_fail_3
span_not_put:
        jsr     mc_walk_next
        bpl     span_loop
match_fail_3:
        clc
        rts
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
        beq     match_fail_3
:
        inc     mc_m_span_pending
        inc     mc_m_caps
        jmp     match_loop

match_v:
        jsr     mc_pat_slot
match_v_after_slot:
        jsr     mc_operand_byte
        lda     #3
; A = capture kind, tmp2 = low value, high value is zero.
match_store_capture0:
        ldx     mc_m_tmp
        sta     mc_cap_kind,x
        lda     tmp2
        sta     mc_cap_lo,x
        lda     #0
        sta     mc_cap_hi,x
        jmp     match_loop

match_b:
        jsr     mc_pat_slot
        jsr     mc_operand_byte
        lda     #2
        bne     match_store_capture0 ; always taken: A != 0

match_c:
        jsr     mc_pat_slot
        jsr     mc_operand_word
        lda     tmp2+1
        bne     match_fail_3
        lda     #1
        bne     match_store_capture0 ; always taken: A != 0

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
        ; mc_m_pat now points to the replacement bytes.  Subtracting the
        ; pattern offset from the block length leaves replacement_length-1;
        ; $FF therefore means "no replacement bytes".
        lda     mc_m_flags
        lsr
        and     #$1F
        sbc     mc_m_pat
        sta     mc_m_rep_left

        ; Guards must run before actions: action handlers update the color and
        ; channel state, and a guard failure must not leave those updates.
        bit     mc_m_flags
        bpl     end_no_guard
        jsr     mc_guard_check
        bcc     match_fail
end_no_guard:
        bit     mc_m_flags
        bvc     mc_build_replacement
        ; fall through
;----------------------------------------------------------------------
; Action dispatch for the small ported subset.  Handlers build bytes into
; mc_new_ir and set mc_m_new_len.
;----------------------------------------------------------------------
mc_action_build:
        lda     #0
        sta     mc_m_new_len
        ldy     #2
        bit     mc_m_flags
        bpl     no_guard_2
        iny
        iny
no_guard_2:
        lda     (m_ptr),y
        pha
        dey
        lda     (m_ptr),y
        pha
        rts

match_fail = match_fail_3

;----------------------------------------------------------------------
; Guard dispatch.  Y=2 selects the guard address; sharing the read below
; with the action path keeps the handler jump sequence small.
;----------------------------------------------------------------------
mc_guard_check:
        ldy     #2
        bne     no_guard_2

; Fetch pattern byte and advance the pattern pointer.
mc_pat_fetch:
        ldy     mc_m_pat
        lda     (m_ptr),y
        inc     mc_m_pat
        rts

; Fetch a capture slot number into mc_m_tmp.
mc_pat_slot:
        inc     mc_m_caps
        jsr     mc_pat_fetch
        sta     mc_m_tmp
        rts

; Read a word operand at mc_m_op, advance by two.
mc_operand_word:
        ldy     #0
        lda     (mc_m_op),y
        sta     tmp2
        iny
        lda     (mc_m_op),y
        sta     tmp2+1
        clc
        lda     mc_m_op
        adc     #2
        sta     mc_m_op
        bcc     :+
        inc     mc_m_op_hi
:       rts

; Read a byte operand at mc_m_op, advance by one.
mc_operand_byte:
        ldy     #0
        lda     (mc_m_op),y
        sta     tmp2
        inc     mc_m_op
        bne     :+
        inc     mc_m_op_hi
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
        bmi     build_done     ; $FF is the zero-replacement sentinel
        jsr     mc_rep_fetch
        cmp     #192
        bcs     build_special
        jsr     mc_emit_byte
        bne     build_loop
build_special:
        cmp     #206
        beq     build_w
        cmp     #207
        beq     build_b
        cmp     #208
        beq     build_raw
        clc
        rts
build_b:
        jsr     mc_rep_slot
        ldx     mc_m_tmp
        lda     mc_cap_lo,x
        jsr     mc_emit_byte
        bne     build_loop
build_raw:
        jsr     mc_rep_slot
        ldx     mc_m_tmp
        lda     mc_cap_kind,x
        cmp     #5
        beq     build_loop
        cmp     #1
        beq     build_raw_word
        cmp     #4
        beq     build_raw_word
        lda     mc_cap_lo,x
        jsr     mc_emit_byte
        bne     build_loop
build_w:
        ; REPL_W shares the word tail below.
        jsr     mc_rep_slot
        ldx     mc_m_tmp
build_raw_word:
        lda     mc_cap_lo,x
        jsr     mc_emit_byte
        lda     mc_cap_hi,x
        jsr     mc_emit_byte
        bne     build_loop
build_done:
        sec
        rts

mc_rep_fetch:
        jsr     mc_pat_fetch
        dec     mc_m_rep_left
        rts

mc_rep_slot:
        jsr     mc_rep_fetch
        sta     mc_m_tmp
        rts

; Append A to mc_new_ir, increment mc_m_new_len.
; Returns with Z clear: replacement lengths stay below 32, so the increment
; cannot wrap to zero.  Callers may use BNE as a loop tail.
mc_emit_byte:
        ldy     mc_m_new_len
        sta     mc_new_ir,y
        inc     mc_m_new_len
        rts

;----------------------------------------------------------------------
; Apply the built replacement.  Returns carry set when the IR changed.
;----------------------------------------------------------------------
apply_noop:
        clc
        rts

; Apply a rule whose replacement is empty.
mc_apply_empty:
        lda     #0
        sta     mc_m_new_len

mc_apply_rule:
        sec
        lda     mc_m_end
        sbc     mc_m_start
        tax
        lda     mc_m_end+1
        sbc     mc_m_start+1
        bne     apply_noop
        cpx     #32
        bcs     apply_noop
        lda     mc_m_new_len
        cmp     #32
        bcs     apply_noop

        lda     mc_m_end
        sta     mc_m_old_end
        lda     mc_m_end+1
        sta     mc_m_old_end+1

        ; Carry is clear after the new-length check above.
        txa
        eor     #$FF
        sec
        adc     mc_m_new_len
        sta     mc_m_delta

        bcs     apply_grow

        ; Shrink: move the tail down by the magnitude of delta.
        ; Move [old_end, tables_end) down by -mc_m_delta bytes.
        jsr     mc_get_move_ptr
        jsr     move_up

        jmp     apply_copy

apply_grow:
        ; Reject growth that would reach or exceed the parser's memory top.
        lda     mc_tables_end
        ldx     mc_tables_end+1
        jsr     mc_add_delta
        cmp     MEMTOP
        txa
        sbc     MEMTOP+1
        bcs     apply_noop

        ; Move [old_end, tables_end) up by delta.
        jsr     mc_get_move_ptr
        jsr     move_dwn

apply_copy:
        clc
        lda     mc_m_start
        sta     move_dest
        lda     mc_m_start+1
        adc     mc_ir_page
        sta     move_dest+1

        ldy     mc_m_new_len
        beq     apply_offsets
copy_new:
        lda     mc_new_ir-1,y
        dey
        sta     (move_dest),y
        bne     copy_new

apply_offsets:
        ; Reject an identical rewrite so the fixed-point loop terminates.
        lda     mc_m_delta
        beq     apply_noop

; Shift all heap-table boundaries and the cached IR length by signed delta.
;
; The four absolute heap boundaries are contiguous words:
; mc_ir_end:          end of IR / start of targets (mc_target_base aliases it)
; mc_ref_base:        start of the reference/fixup table
; mc_label_order_base: start of the label-order byte list
; mc_tables_end:      end of all IR and metadata tables in the heap
;
; mc_w_ir_len is the walker's cached IR length and lives in zero page.
        ldy     #6
shift_state_loop:
        lda     mc_ir_end,y
        ldx     mc_ir_end+1,y
        jsr     mc_add_delta
        sta     mc_ir_end,y
        txa
        sta     mc_ir_end+1,y
        dey
        dey
        bpl     shift_state_loop

        lda     mc_w_ir_len
        ldx     mc_w_ir_len+1
        jsr     mc_add_delta
        sta     mc_w_ir_len
        stx     mc_w_ir_len+1

        sec
        rts

mc_get_move_ptr:
        ; Adjust target offsets; the reference table is rebuilt after the
        ; peephole pass from the label numbers in the IR.
        jsr     mc_adjust_targets

        ; absolute source = IR base + old_end
        clc
        lda     mc_m_old_end
        sta     move_source
        lda     mc_m_old_end+1
        adc     mc_ir_page
        sta     move_source+1
        ; dest = source + delta
        lda     move_source
        ldx     move_source+1
        jsr     mc_add_delta
        sta     move_dest
        stx     move_dest+1
        ; length = tables_end - source, returned directly in AX.
        sec
        lda     mc_tables_end
        sbc     move_source
        tay
        lda     mc_tables_end+1
        sbc     move_source+1
        tax
        tya
        rts

; Add signed delta in mc_m_delta to AX and return the result in AX.
; BIT preserves the low-byte ADC carry and loads the delta sign into N.
mc_add_delta:
        clc
        adc     mc_m_delta
        bit     mc_m_delta
        bmi     add_delta_neg
        bcc     noinc
        inx
noinc:  rts
add_delta_neg:
        bcs     noinc
        dex
move_down_done:
target_done:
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
        cmp     mc_m_old_end
        iny
        lda     (tmp1),y
        sta     tmp2+1
        sbc     mc_m_old_end+1
        bcc     target_next
        ; X is the label index; preserve it across the AX arithmetic call.
        stx     mc_m_tmp
        lda     tmp2
        ldx     tmp2+1
        jsr     mc_add_delta
        dey
        sta     (tmp1),y
        iny
        txa
        sta     (tmp1),y
        ldx     mc_m_tmp
target_next:
        clc
        lda     tmp1
        adc     #3
        sta     tmp1
        bcc     :+
        inc     tmp1+1
:       inx
        bne     target_loop

; vi:syntax=asm_ca65
