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
        .import         mc_apply_rule, mc_check_tok
        .importzp       for_saddr_set_tab_off, for_saddr_clear_tab_off
        .import         mc_m_end, mc_m_new_len
        .importzp       end_ptr
mc_m_start = end_ptr
        .import         mc_walk_first, mc_walk_next
        .importzp       mc_w_off, mc_w_tok
        .importzp       TOK_PUSH_SADDR, TOK_POP_SADDR
        .importzp       tmp1, buf_ptr, bmax, parse_err

        .include        "mc-walker.inc"
        .include        "mc-scratch.inc"

; The four scalar SADDR state bytes live in parser-only zero page, which is
; dead after parsing.  They are contiguous: buf_ptr (2 bytes), bmax and
; parse_err; peephole matching has finished and mc_apply_rule does not use
; them, so the pass can overlay them.
mc_saddr_sp      = buf_ptr
mc_saddr_count   = buf_ptr+1
mc_saddr_overflow = bmax
mc_saddr_live_state = parse_err

        .segment        "MCSCRATCH_SADDR"
        ; The deletion list and live stack use the SADDR scratch overlay.
mc_saddr_del:   .res    256
mc_saddr_live:  .res    128

.assert mc_saddr_del = MC_SCRATCH_BASE, lderror, "SADDR scratch must start at $0400"
.assert mc_saddr_live + MC_SADDR_LIVE_SIZE = MC_SCRATCH_BASE + MC_SADDR_SIZE, lderror, "SADDR scratch size mismatch"
.assert MC_SADDR_SIZE <= MC_SCRATCH_SIZE, lderror, "SADDR scratch exceeds overlay"

        .segment        "MCGEN"
;----------------------------------------------------------------------
; Remove redundant PUSH_SADDR/POP_SADDR pairs.  Mirrors the host
; remove_saddr_saves() linear pass.  Up to 128 deletions; larger programs
; keep all saves.
;----------------------------------------------------------------------
; Append the current item offset to the deletion list.
mc_saddr_add_del:
        lda     mc_saddr_count
        bmi     mc_saddr_set_overflow
        asl
        tay
        lda     mc_w_off
        sta     mc_saddr_del,y
        lda     mc_w_off+1
        sta     mc_saddr_del+1,y
        inc     mc_saddr_count
        rts
mc_saddr_set_overflow:
        sta     mc_saddr_overflow
        rts

mc_remove_saddr_saves:
        ; Clear the four contiguous state bytes: sp, count, overflow,
        ; live_state.
        lda     #0
        ldy     #3
clear_state:
        sta     mc_saddr_sp,y
        dey
        bpl     clear_state
        jsr     mc_walk_first
saddr_loop:
        beq     saddr_done
        bmi     saddr_clear
        ; live=false tokens
        lda     mc_w_tok
        ldx     #for_saddr_clear_tab_off
        jsr     mc_check_tok
        beq     saddr_clear
        ; live=true tokens
        ldx     #for_saddr_set_tab_off
        jsr     mc_check_tok
        beq     saddr_set
        cmp     #TOK_PUSH_SADDR
        beq     saddr_push
        cmp     #TOK_POP_SADDR
        beq     saddr_pop
        bne     saddr_next      ; always: the compare above did not match
saddr_push:
        lda     mc_saddr_overflow
        bne     saddr_clear
        lda     mc_saddr_sp
        bmi     saddr_push_overflow
        tax
        inc     mc_saddr_sp
        lda     mc_saddr_live_state
        sta     mc_saddr_live,x
        bne     saddr_clear
        jsr     mc_saddr_add_del
        bne     saddr_clear     ; always: Z is clear on both entry paths
saddr_push_overflow:
        jsr     mc_saddr_set_overflow
        bne     saddr_clear
saddr_pop:
        lda     mc_saddr_overflow
        bne     saddr_next
        ldx     mc_saddr_sp
        beq     saddr_clear
        ; Read the slot saved by the matching push, using the new depth.
        dex
        stx     mc_saddr_sp
        lda     mc_saddr_live,x
        sta     mc_saddr_live_state
        bne     saddr_next
        jsr     mc_saddr_add_del
        ; The saved state was not live; it stays clear for the next token.
saddr_clear:
        lda     #0
        beq     saddr_store
saddr_set:
        lda     #1
saddr_store:
        sta     mc_saddr_live_state
saddr_next:
        jsr     mc_walk_next
        bne     saddr_loop      ; END falls through to saddr_done
saddr_done:
        lda     mc_saddr_overflow
        bne     saddr_return
        lda     mc_saddr_count
        beq     saddr_return
saddr_del_loop:
        dec     mc_saddr_count
        lda     mc_saddr_count
        asl
        tay
        sec
        lda     mc_saddr_del,y
        sta     mc_m_start
        adc     #0
        sta     mc_m_end
        lda     mc_saddr_del+1,y
        sta     mc_m_start+1
        adc     #0
        sta     mc_m_end+1
        lda     #0
        sta     mc_m_new_len
        jsr     mc_apply_rule
        lda     mc_saddr_count
        bne     saddr_del_loop
saddr_return:
        rts
.export mc_remove_saddr_saves
