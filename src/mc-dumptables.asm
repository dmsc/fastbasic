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
; with this program; if not, write to the Free Software Foundation, Inc.,
; 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
;

; MC table/layout dump routines.  Linked only into label-debug variants.

.ifdef MC_LABEL_DEBUG
        .export         mc_dump_layout, mc_dump_tables
        .import         putc
        .importzp       move_source, tmp2, label_count
        .import         dbg_print_str, dbg_print_hex8, dbg_print_hex16
        .importzp       mc_ir_end, mc_target_base, mc_ref_base
        .importzp       mc_label_order_base, mc_tables_end
        .importzp       mc_ref_count
        .importzp       mc_patch
        .importzp       mc_m_rule

        .segment "MCGEN"

; Print the current table layout: ir, target, ref, order, end.
mc_dump_layout:
        lda     #'P'
        jsr     putc
        lda     mc_ir_end
        ldx     mc_ir_end+1
        jsr     dbg_print_hex16
        lda     #' '
        jsr     putc
        lda     mc_target_base
        ldx     mc_target_base+1
        jsr     dbg_print_hex16
        lda     #' '
        jsr     putc
        lda     mc_ref_base
        ldx     mc_ref_base+1
        jsr     dbg_print_hex16
        lda     #' '
        jsr     putc
        lda     mc_label_order_base
        ldx     mc_label_order_base+1
        jsr     dbg_print_hex16
        lda     #' '
        jsr     putc
        lda     mc_tables_end
        ldx     mc_tables_end+1
        jsr     dbg_print_hex16
        lda     #' '
        jsr     putc
        lda     mc_m_rule
        jsr     dbg_print_hex8
        lda     #$9B
        jsr     putc
        rts

; Print the converted tables: "T <id> <kind> <offset>" and "R <patch> <target>".
mc_dump_tables:
        lda     mc_target_base
        sta     move_source
        lda     mc_target_base+1
        sta     move_source+1
        lda     #0
        sta     mc_patch
dump_tloop:
        lda     mc_patch
        cmp     label_count
        beq     dump_refs
        lda     #<dump_t
        ldx     #>dump_t
        jsr     dbg_print_str
        lda     mc_patch
        jsr     dbg_print_hex8
        lda     #' '
        jsr     putc
        ldy     #2
        lda     (move_source),y
        jsr     dbg_print_hex8
        lda     #' '
        jsr     putc
        ldy     #0
        lda     (move_source),y
        pha
        iny
        lda     (move_source),y
        tax
        pla
        jsr     dbg_print_hex16
        lda     #$9B
        jsr     putc
        clc
        lda     move_source
        adc     #3
        sta     move_source
        bcc     :+
        inc     move_source+1
:       inc     mc_patch
        jmp     dump_tloop

dump_refs:
        lda     mc_ref_base
        sta     move_source
        lda     mc_ref_base+1
        sta     move_source+1
        lda     mc_ref_count
        sta     tmp2
        lda     mc_ref_count+1
        sta     tmp2+1
dump_rloop:
        lda     tmp2
        ora     tmp2+1
        beq     dump_done
        lda     #<dump_r
        ldx     #>dump_r
        jsr     dbg_print_str
        ldy     #0
        lda     (move_source),y
        pha
        iny
        lda     (move_source),y
        tax
        pla
        jsr     dbg_print_hex16
        lda     #' '
        jsr     putc
        ldy     #2
        lda     (move_source),y
        jsr     dbg_print_hex8
        lda     #$9B
        jsr     putc
        clc
        lda     move_source
        adc     #3
        sta     move_source
        bcc     :+
        inc     move_source+1
:
        lda     tmp2
        bne     :+
        dec     tmp2+1
:       dec     tmp2
        jmp     dump_rloop
dump_done:
        rts

dump_t: .byte 2, "T "
dump_r: .byte 2, "R "
.endif

; vi:syntax=asm_ca65
