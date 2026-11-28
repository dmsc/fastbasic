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

; MC SADDR save removal.

        .export         mc_remove_saddr_saves, mc_saddr_del
        .import         mc_apply_rule
        .import         mc_m_start, mc_m_end, mc_m_new_len
        .import         mc_walk_first, mc_walk_next
        .importzp       mc_w_off, mc_w_tok
        .importzp       TOK_POKE, TOK_DPOKE, TOK_NUM_POKE, TOK_BYTE_POKE
.ifdef FASTBASIC_FP
        .importzp       TOK_FP_STORE
.endif
        .importzp       TOK_COPY_STR, TOK_INC, TOK_DEC, TOK_END
        .importzp       TOK_SADDR, TOK_VAR_SADDR, TOK_ADD_VAR_SADDR
        .importzp       TOK_PUSH_SADDR, TOK_POP_SADDR
        .importzp       tmp1

        .include        "mc-walker.inc"
        .include        "mc-scratch.inc"

        .segment        "MCSCRATCH_SADDR"
        ; Keep the deletion list at the cassette-buffer base; the live stack
        ; and counters follow in the upper user area.
mc_saddr_del:   .res    256
mc_saddr_live:  .res    128
mc_saddr_sp:    .res    1
mc_saddr_count: .res    1
mc_saddr_idx:   .res    1
mc_saddr_overflow: .res 1
mc_saddr_live_state: .res 1

.assert mc_saddr_del = MC_SCRATCH_BASE, lderror, "SADDR scratch must start at $0400"
.assert mc_saddr_live_state + 1 = MC_SCRATCH_BASE + MC_SADDR_SIZE, lderror, "SADDR scratch size mismatch"
.assert MC_SADDR_SIZE <= MC_SCRATCH_SIZE, lderror, "SADDR scratch exceeds overlay"

        .segment        "CODE"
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
.ifdef FASTBASIC_FP
        cmp     #TOK_FP_STORE
        beq     saddr_clear
.endif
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

