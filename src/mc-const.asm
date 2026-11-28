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

        .export         mc_const_prop, mc_cp_get_varn, mc_cp_flags
        .import         mc_walk_first, mc_walk_next, mc_walk_seek
        .importzp       mc_w_off, mc_w_ptr, mc_w_tok
        .import         mc_ir_end
        .import         mc_tok_label_offset
        .import         mc_tok_varn0, mc_tok_varn1, mc_tok_varn2
        .import         mc_apply_rule
        .import         mc_m_start, mc_m_end, mc_m_new_len, mc_new_ir
        .importzp       TOK_END, TOK_RET, TOK_CRET, TOK_CNRET
        .importzp       TOK_CRET_Z, TOK_CNRET_Z, TOK_FOR, TOK_FOR_NEXT
        .importzp       TOK_FOR_EXIT, TOK_VAR_LOAD, TOK_PUSH_VAR_LOAD
        .importzp       TOK_VAR_STORE, TOK_VAR_STORE_0, TOK_VAR_USED
        .importzp       TOK_FOR_VAR, TOK_0, TOK_1, TOK_BYTE, TOK_NUM, TOK_PUSH_NUM
        .importzp       var_count
        .importzp       tmp1, tmp2, tmp3
        .import         __HEAP_RUN__

        .include        "mc-walker.inc"
        .include        "mc-scratch.inc"

        .segment        "MCSCRATCH_CP"
mc_cp_flags:    .res    MC_CP_MAX_VARS
mc_cp_stores:   .res    MC_CP_MAX_VARS
mc_cp_store_lo: .res    MC_CP_MAX_VARS
mc_cp_store_hi: .res    MC_CP_MAX_VARS
mc_cp_val_lo:   .res    MC_CP_MAX_VARS
mc_cp_val_hi:   .res    MC_CP_MAX_VARS
mc_cp_read_lo:  .res    MC_CP_MAX_VARS
mc_cp_read_hi:  .res    MC_CP_MAX_VARS

.assert mc_cp_flags = MC_SCRATCH_BASE, lderror, "CP scratch must start at $0400"
.assert mc_cp_read_hi + MC_CP_MAX_VARS = MC_SCRATCH_BASE + MC_CP_SIZE, lderror, "CP scratch size mismatch"
.assert MC_CP_SIZE <= MC_SCRATCH_SIZE, lderror, "CP scratch exceeds overlay"

        .segment        "BSS"
mc_cp_prefix:   .res    2
mc_cp_prev_tok: .res    1
mc_cp_prev_off: .res    2
mc_cp_prev2_tok:.res    1
mc_cp_prev2_off:.res    2
mc_cp_store_const: .res 1
mc_cp_store_val: .res    2

        .segment        "CODE"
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
        cmp     #MC_CP_MAX_VARS + 1
        bcs     mc_cp_skip
        lda     var_count
        bne     mc_cp_run
mc_cp_skip:
        rts
mc_cp_run:
        jsr     mc_cp_clear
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

