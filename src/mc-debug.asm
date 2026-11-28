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

; Common support for MC debug dump modules.  This file is linked only into
; explicit dump compiler variants.

        .export         mc_debug_convert, mc_debug_after_passes
        .export         dbg_print_str, dbg_print_hex8, dbg_print_hex16
        .export         mc_dump_i, mc_dump_size, mc_dump_lab
        .import         putc
        .import         mc_report_str, mc_report_hex8, mc_report_hex16
        .importzp       mem_end, label_count
        .import         mc_laddr_start
.ifdef MC_DUMP_IR
        .import         mc_dump_items
.endif
.ifdef MC_LABEL_DEBUG
        .import         mc_dump_layout, mc_dump_tables, mc_dump_ir, mc_dump_walk
.endif

        .segment "BSS"
mc_dump_i:      .res    1
mc_dump_size:   .res    1
mc_dump_lab:    .res    1

        .segment "MCGEN"

; Debug names used by the dump modules.  Production diagnostics remain in
; mc-report.asm and are shared without linking this debug module.
dbg_print_str:
        jmp     mc_report_str
dbg_print_hex8:
        jmp     mc_report_hex8
dbg_print_hex16:
        jmp     mc_report_hex16

mc_debug_convert:
.ifdef MC_LABEL_DEBUG
        lda     #<dbg_c
        ldy     #>dbg_c
        jsr     dbg_print_str
        lda     mc_laddr_start
        ldx     mc_laddr_start+1
        jsr     dbg_print_hex16
        lda     #' '
        jsr     putc
        lda     mem_end
        ldx     mem_end+1
        jsr     dbg_print_hex16
        lda     #' '
        jsr     putc
        lda     label_count
        jsr     dbg_print_hex8
        lda     #$9B
        jsr     putc
.endif
        rts

; Returns carry set when a compact IR dump consumed the normal success path.
mc_debug_after_passes:
.ifdef MC_DUMP_IR
        jsr     mc_dump_items
        sec
        rts
.endif
.ifdef MC_LABEL_DEBUG
        jsr     mc_dump_layout
        jsr     mc_dump_tables
        jsr     mc_dump_ir
        jsr     mc_dump_walk
.endif
        clc
        rts

dbg_c:  .byte "C ", 0

; vi:syntax=asm_ca65
