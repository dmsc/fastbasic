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

; MC constant propagation and helpers.

        .export         mc_const_prop, mc_cp_is_barrier
        .import         mc_walk_first, mc_walk_next, mc_walk_seek
        .importzp       mc_w_off, mc_w_ptr, mc_w_tok
        .import         mc_ir_end
        .import         mc_tok_class, mc_lay_label
        .import         mc_lay_varn0, mc_lay_varn1, mc_lay_varn2
        .import         mc_apply_rule
        .importzp       mc_m_op, mc_m_op_hi
        .import         mc_m_end, mc_m_new_len, mc_new_ir
        .importzp       end_ptr
mc_m_start = end_ptr
        .importzp       TOK_END, TOK_RET, TOK_CRET, TOK_CNRET
        .importzp       TOK_CRET_Z, TOK_CNRET_Z, TOK_FOR, TOK_FOR_NEXT
        .importzp       TOK_FOR_EXIT, TOK_VAR_LOAD, TOK_PUSH_VAR_LOAD
        .importzp       TOK_VAR_STORE, TOK_VAR_STORE_0, TOK_VAR_USED
        .importzp       TOK_FOR_VAR, TOK_0, TOK_1, TOK_BYTE, TOK_NUM, TOK_PUSH_NUM
        .importzp       var_count
        .importzp       tmp1, tmp2, tmp3
        .import         mc_ir_page

        .include        "mc-walker.inc"
        .include        "mc-scratch.inc"

        .segment        "MCSCRATCH_CP"
        ; bit 7: variable is not constant
        ; bit 6: last store value is constant
        ; bit 5: a read happened before any store
        ; bit 4: a store happened after a control-flow barrier
        ; bits 0-2: store count, saturated at 4
mc_cp_flags:    .res    MC_CP_MAX_VARS
mc_cp_val_lo:   .res    MC_CP_MAX_VARS
mc_cp_val_hi:   .res    MC_CP_MAX_VARS

.assert TOK_END = 0, lderror, "CP scan uses 0 as the 'no previous token' value"
.assert mc_cp_flags = MC_SCRATCH_BASE, lderror, "CP scratch must start at $0400"
.assert mc_cp_val_hi + MC_CP_MAX_VARS = MC_SCRATCH_BASE + MC_CP_SIZE, lderror, "CP scratch size mismatch"
.assert MC_CP_SIZE <= MC_SCRATCH_SIZE, lderror, "CP scratch exceeds overlay"

; The peephole matcher has not run yet, so its zero-page operand pointer is
; free during constant propagation.  The walker, barrier test, and scan
; helpers do not touch it.
mc_cp_prefix = mc_m_op
mc_cp_prev_tok = mc_m_op_hi

        .segment        "MCGEN"
;----------------------------------------------------------------------
; MC constant propagation, ported from mc_propagate_constants().
; Runs before peephole and grows reads of eligible variables into constants.
;----------------------------------------------------------------------

; A = varn; mark bad.
mc_cp_note_bad:
        jsr     mc_cp_get_varn
        bcs     :+
        lda     mc_cp_flags,x
        ora     #$80             ; bit 7: variable is not constant
        sta     mc_cp_flags,x
:       ldy     tmp3
        rts

; Read varn operand at offset A of the current token into A.
mc_cp_get_varn:
        tay
        iny
        lda     (mc_w_ptr),y
        tax
        cpx     var_count
        rts

; Handle the current VAR_STORE / VAR_STORE_0 (tmp3 = token class).
; Counts the store and, if the stored value is constant, records it.
; Not clearing bit 6 / the value on a non-constant store is fine: the
; variable is only eligible with exactly one store ($41), and the value
; tables start cleared, so zero / byte values need no extra writes.
mc_cp_store_value:
        ldy     tmp3
        lda     mc_lay_varn0,y
        jsr     mc_cp_get_varn
        bcs     cps_done
        lda     mc_cp_flags,x
        and     #$4             ; count is saturated at 4
        bne     :+
        inc     mc_cp_flags,x
:       lda     mc_w_tok
        cmp     #TOK_VAR_STORE_0
        beq     cps_zero
        lda     mc_cp_prev_tok
        cmp     #TOK_0
        beq     cps_zero
        cmp     #TOK_1
        beq     cps_one
        cmp     #TOK_BYTE
        beq     cps_byte
        cmp     #TOK_NUM
        bne     cps_done        ; not a constant
        lda     #$FD
        bne     cps_adjacent
cps_byte:
        lda     #$FE
cps_adjacent:
        ; Both entries arrive with C=1, so this adds one more than the value in A
        adc     mc_w_off
        sta     tmp1
        lda     mc_w_off+1
        adc     #$FF
        ; The IR is page aligned, so only the high byte moves.
        clc
        adc     mc_ir_page
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        sta     mc_cp_val_lo,x
        lda     mc_cp_prev_tok
        cmp     #TOK_BYTE
        beq     cps_zero
        iny
        lda     (tmp1),y
        sta     mc_cp_val_hi,x
cps_zero:
        lda     mc_cp_flags,x
        ora     #$40             ; bit 6: constant store
        sta     mc_cp_flags,x
cps_done:
        rts
cps_one:
        lda     #1
        sta     mc_cp_val_lo,x
        bne     cps_zero

; Carry set when the current token is a control-flow barrier.
mc_cp_is_barrier:
        ; Returns X = token, Y = token class (except for END).
        ldx     mc_w_tok
        beq     cpb_yes             ; END
        ldy     mc_tok_class,x
        cpx     #TOK_RET
        bcc     cpb_label
        cpx     #TOK_FOR_EXIT + 1
        bcc     cpb_yes             ; RET through FOR_EXIT
        cpx     #TOK_CNRET_Z
        beq     cpb_yes
        cpx     #TOK_CRET_Z
        bne     cpb_label
cpb_yes:
        sec
        rts
cpb_label:
        lda     mc_lay_label,y
        eor     #$FF
        cmp     #1              ; C = (label != $FF)
        rts

; A = current token, varn offset in A?  Note: use mc_w_tok.
mc_const_prop:
        lda     var_count
        cmp     #MC_CP_MAX_VARS + 1
        bcc     mc_cp_run
        rts

mc_cp_run:
; Clear the fixed CP table before each run.  The loop clears exactly
; MC_CP_MAX_VARS entries of each array.
mc_cp_clear:
        lda     #0
        ldy     #MC_CP_MAX_VARS
cp_clear_loop:
        dey
        sta     mc_cp_flags,y
        sta     mc_cp_val_lo,y
        sta     mc_cp_val_hi,y
        bne     cp_clear_loop


        ; A = 0 here: prefix flag 0 = still in the prefix; prev token 0 = END
        ; (none), which never matches a constant token.
        sta     mc_cp_prefix
        sta     mc_cp_prev_tok

        jsr     mc_walk_first
        jmp     cp_scan_loop
cp_scan_token:
        jsr     mc_cp_is_barrier        ; returns X = token, Y = class
        bcc     :+
        stx     mc_cp_prefix    ; non-zero: we no longer are in the prefix
:       lda     mc_lay_varn0,y
        cmp     #$FF
        beq     cp_scan_advance

        sty     tmp3
        ; Plain reads.
        cpx     #TOK_VAR_LOAD
        beq     cp_scan_read
        cpx     #TOK_PUSH_VAR_LOAD
        beq     cp_scan_read
        ; Stores.
        cpx     #TOK_VAR_STORE
        beq     cp_scan_store
        cpx     #TOK_VAR_STORE_0
        beq     cp_scan_store
        ; Ignored tokens.
        cpx     #TOK_VAR_USED
        beq     cp_scan_advance
        cpx     #TOK_FOR_VAR
        beq     cp_scan_advance
        ; Anything else with varn operands marks them bad (A = varn0 offset).
        jsr     mc_cp_note_bad
        ldx     mc_lay_varn1,y
        inx
        beq     cp_scan_advance
        jsr     mc_cp_note_bad
        ldx     mc_lay_varn2,y
        inx
        beq     cp_scan_advance
        jsr     mc_cp_note_bad
        jmp     cp_scan_advance
cp_scan_read:
; A = varn0 offset; note a plain read at the current item.
        jsr     mc_cp_get_varn
        bcs     cp_scan_advance
        lda     mc_cp_prefix
        bne     cp_scan_advance
        ; A read before any store makes the variable ineligible: the single
        ; allowed store must come first.  Reads after a store are fine.
        lda     mc_cp_flags,x
        and     #$07
        bne     cp_scan_advance
        lda     mc_cp_flags,x
        ora     #$20
        sta     mc_cp_flags,x
        bne     cp_scan_advance
cp_scan_store:
        jsr     mc_cp_store_value
cp_scan_advance:
        ; The store/read helpers leave X as a variable number, so reload the
        ; token before shifting previous-token tracking.
        ldx     mc_w_tok
cp_scan_set_prev:
        stx     mc_cp_prev_tok
cp_scan_next:
        jsr     mc_walk_next
; Dispatch beside the loop exits so both conditional branches stay in range.
cp_scan_loop:
        beq     cp_scan_done
        bpl     cp_scan_token
cp_scan_label:
        ldx     #0
        beq     cp_scan_set_prev
cp_scan_done:

        ; Rewrite eligible plain reads into constants.
        jsr     mc_walk_first
cp_rewrite_loop:
        beq     cp_rewrite_done
        bmi     cp_rewrite_next
        ldx     mc_w_tok
        cpx     #TOK_VAR_LOAD
        beq     cp_rewrite_read
        cpx     #TOK_PUSH_VAR_LOAD
        bne     cp_rewrite_next
cp_rewrite_read:
        ldy     mc_tok_class,x
        lda     mc_lay_varn0,y
        jsr     mc_cp_get_varn  ; X = variable
        bcs     cp_rewrite_next
        lda     mc_cp_flags,x
        cmp     #$41            ; not bad, constant, one linear store, no early read
        bne     cp_rewrite_next
        lda     mc_w_tok
        cmp     #TOK_PUSH_VAR_LOAD
        lda     #TOK_NUM
        bcc     :+
        lda     #TOK_PUSH_NUM
:       sta     mc_new_ir
        lda     mc_cp_val_lo,x
        sta     mc_new_ir+1
        lda     mc_cp_val_hi,x
        sta     mc_new_ir+2
        lda     #3
        sta     mc_m_new_len
        lda     mc_w_off
        sta     mc_m_start
        clc
        adc     #2
        sta     mc_m_end
        lda     mc_w_off+1
        sta     mc_m_start+1
        adc     #0
        sta     mc_m_end+1
        jsr     mc_apply_rule
        bcc     cp_rewrite_next
        lda     mc_m_start
        adc     #2
        tay
        lda     mc_m_start+1
        adc     #0
        tax
        tya
        jsr     mc_walk_seek
        jmp     cp_rewrite_loop
cp_rewrite_next:
        jsr     mc_walk_next
        bne     cp_rewrite_loop ; END falls through to cp_rewrite_done
cp_rewrite_done:
        rts
