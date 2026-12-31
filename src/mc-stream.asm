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

; mc-stream.asm: streaming MC compiler front end
; ---------------------------------------------------
;
; Used by the parse and dump tools.  Source is read from E: on IOCB #1 and the
; result is reported on the console.  The common compiler core is included
; directly so the front end can fall through into it.

        .export         mc_compiler_start

        .import         parser_start, EXE_PRINT_STR
        .import         mc_global_labels, mc_debug_after_passes
        .importzp       mc_ir_end, mc_ir_page, mc_ref_count
        .importzp       opos, var_count, label_count
        .importzp       tmp1, tmp2
        .include        "atari.inc"
        .segment        "MCGEN"
        .include        "mc-next-line.inc"

; Entry point from the MC runtime startup.
mc_compiler_start:
        .include        "mc-init.inc"
        ; Open the console E: device for source input on IOCB #1.
        ldx     #$10
        lda     #<e_device
        sta     ICBAL,x
        lda     #>e_device
        sta     ICBAH,x
        lda     #OPNIN
        sta     ICAX1,x
        lda     #0
        sta     ICAX2,x
        lda     #OPEN
        sta     ICCOM,x
        jsr     CIOV
        bpl     :+
        jmp     mc_io_error_msg
:       jsr     parser_start
        bcc     :+
        jmp     mc_error
:
        lda     mc_io_error
        beq     :+
        jmp     mc_io_error_msg
:
        .include        "mc-passes.inc"
        jmp     mc_passes_done
mc_data_error:
        lda     #<err_too_large_msg
        ldx     #>err_too_large_msg
        jmp     error_msg
mc_passes_done:
        jsr     mc_debug_after_passes
        bcc     debug_after_passes
        jmp     mc_exit
debug_after_passes:

        ; Success: report the parser state for the conformance harness.
        lda     #<ok_msg
        ldx     #>ok_msg
        jsr     EXE_PRINT_STR
        lda     opos
        jsr     mc_print_dec8
        lda     #<ok_ir
        ldx     #>ok_ir
        jsr     EXE_PRINT_STR
        lda     mc_ir_end
        sta     tmp1
        lda     mc_ir_end+1
        sec
        sbc     mc_ir_page
        sta     tmp2
        lda     tmp1
        ldx     tmp2
        jsr     mc_print_dec16
        lda     #<ok_vars
        ldx     #>ok_vars
        jsr     EXE_PRINT_STR
        lda     var_count
        jsr     mc_print_dec8
        lda     #<ok_labels
        ldx     #>ok_labels
        jsr     EXE_PRINT_STR
        lda     label_count
        jsr     mc_print_dec8
        lda     #<ok_glabels
        ldx     #>ok_glabels
        jsr     EXE_PRINT_STR
        lda     mc_global_labels
        jsr     mc_print_dec8
        lda     #<ok_refs
        ldx     #>ok_refs
        jsr     EXE_PRINT_STR
        lda     mc_ref_count
        ldx     mc_ref_count+1
        jsr     mc_print_dec16
        jmp     mc_eol_exit

ok_msg:    .byte 8, "OK opos="
ok_ir:     .byte 4, " ir="
ok_vars:   .byte 6, " vars="
ok_labels: .byte 8, " labels="
ok_glabels: .byte 9, " glabels="
ok_refs:   .byte 6, " refs="

        .include        "mc-errors.inc"

mc_io_error_msg:
        lda     #<err_io_msg
        ldx     #>err_io_msg
        bne     error_msg

err_io_msg:    .byte 10, "I/O error", $9B
err_too_large_msg: .byte 18, "program too large", $9B
e_device:      .byte "E:", $9B
