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

; MC PROC argument cleanup.  Native invocation remains disabled until nested
; PROC calls are handled correctly.

        .export         mc_remove_proc_call_args
        .import         mc_apply_rule, mc_label_target_ptr
        .import         mc_m_start, mc_m_end, mc_m_new_len, mc_ret_off
        .import         mc_walk_first, mc_walk_next
        .import         mc_w_off, mc_w_ptr, mc_w_tok
        .import         mc_ir_end
        .import         mc_label_order_base, mc_label_order_count
        .importzp       label_count
        .importzp       tmp1, tmp2, tmp3
        .importzp       TOK_CALL, TOK_PUSH, TOK_POP
        .import         __HEAP_RUN__

        .include        "mc-walker.inc"
        .include        "mc-scratch.inc"

        .segment        "MCSCRATCH_PROC"
mc_proc_flags:  .res    256
mc_proc_del:    .res    256
mc_proc_count:  .res    1
mc_proc_idx:    .res    1
mc_proc_prev_off: .res  2
mc_proc_prev_ok: .res   1
mc_proc_del_off: .res   2
mc_proc_label:  .res    1
mc_proc_overflow: .res  1

.assert mc_proc_flags = MC_SCRATCH_BASE, lderror, "PROC scratch must start at $0400"
.assert mc_proc_overflow + 1 = MC_SCRATCH_BASE + MC_PROC_SIZE, lderror, "PROC scratch size mismatch"
.assert MC_PROC_SIZE <= MC_SCRATCH_SIZE, lderror, "PROC scratch exceeds overlay"

        .segment        "CODE"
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

