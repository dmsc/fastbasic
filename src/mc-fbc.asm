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

; mc-fbc.asm: file-interface MC compiler front end
; ------------------------------------------------
;
; Reads a BASIC source filename and writes the generated XEX.  The common
; compiler core is included directly so the front end can fall through into it.

        .export         mc_open_output, mc_close_output, mc_compiler_start
        .import         parser_start, EXE_PRINT_STR, EXE_CLOSE, EXE_INPUT_STR, putc
        .import         mc_move_ir_to_top_final, mc_extract_cstrings
        .import         mc_gen_code, mc_finish_layout, mc_write_xex
        .importzp       IOERROR, mc_err_kind, mc_final_pass
        .include        "atari.inc"
        .segment        "MCGEN"
        .include        "mc-defs.inc"
        .import         bytecode_start, __HEAP_RUN__
        .import         __MCTPL_RUN__, __MCTPL_SIZE__
        .import         __MCGEN_RUN__, __MCGEN_SIZE__
        .import         __BSS_RUN__, __BSS_SIZE__
        .import         __CODE_RUN__, __CODE_SIZE__
.assert bytecode_start = __CODE_RUN__, lderror, "bytecode_start must start CODE"
.assert __MCTPL_RUN__ + __MCTPL_SIZE__ <= __MCGEN_RUN__, lderror, "MCGEN must follow MCTPL"
.assert __MCGEN_RUN__ + __MCGEN_SIZE__ <= __BSS_RUN__, lderror, "BSS must follow MCGEN"
.assert __BSS_RUN__ + __BSS_SIZE__ <= __CODE_RUN__, lderror, "CODE must follow BSS"
.assert __CODE_RUN__ + __CODE_SIZE__ <= __HEAP_RUN__, lderror, "HEAP must follow CODE"
.assert __HEAP_RUN__ >= __BSS_RUN__ + __BSS_SIZE__, lderror, "HEAP overlaps BSS"
.assert <__HEAP_RUN__ = 0, lderror, "IR heap must be page aligned"
.assert <MC_LABEL_SIZE = 0, lderror, "label scratch must be page aligned"

        .include        "mc-next-line.inc"

; Filenames are needed only before parsing or after code generation, when the
; $0400 pass overlays are dead.  LBUFF is also EXE_INPUT_STR's string buffer.
mc_file_name = LBUFF
mc_file_str  = LBUFF - 1

; Entry point from the MC runtime startup.  The runtime has already opened
; IOCB #0 (it closes channels 7..1 only) and cleared the zero page state.
mc_compiler_start:
        .include        "mc-init.inc"

        lda     #<banner_msg
        ldx     #>banner_msg
        jsr     EXE_PRINT_STR
        jsr     mc_open_input
        lda     #<compiling_msg
        ldx     #>compiling_msg
        jsr     EXE_PRINT_STR

        jsr     parser_start
        ; Close IOCB #1 without changing the parser result in carry.
        php
        lda     #1
        jsr     EXE_CLOSE
        plp
        bcs     mc_error
        lda     mc_io_error
        beq     :+
        jmp     mc_file_error
:

        .include        "mc-passes.inc"

        ; The passes are done; move the IR/tables to the top so CSTRINGs and
        ; generated code can use all space above the extracted DATA.
        jsr     mc_move_ir_to_top_final
        bcs     move_ir_error
        ; CSTRINGs are dead to the peephole now.  Extract them before codegen
        ; so mc_data_len is final when code generation starts.
        jsr     mc_extract_cstrings
        lda     mc_err_kind
        bne     mc_data_error
        lda     #0
        sta     mc_final_pass
        jsr     mc_gen_code
        lda     mc_err_kind
        bne     mc_data_error
        jsr     mc_finish_layout
        inc     mc_final_pass
        jsr     mc_gen_code
        lda     mc_err_kind
        bne     mc_data_error
        jsr     mc_write_xex
        jmp     mc_exit

mc_data_error:
        ldy     mc_err_kind
        lda     err_tab_lo-1,y
        ldx     err_tab_hi-1,y
        jmp     error_msg

        .include        "mc-errors.inc"

.ifdef MC_DEBUG_ZERO_CODE
        .importzp       tmp1
; Poison the CODE staging segment with BRK after all analysis.  Debug builds
; only: any call into a CODE routine during generation stops at a zero opcode.
; mc_gen_code reinitializes the label and fix overlays after this returns.
mc_debug_zero_code:
        lda     #<__CODE_RUN__
        sta     tmp1
        lda     #>__CODE_RUN__
        sta     tmp1+1
        ldy     #0
zero_code_loop:
        lda     #0
        sta     (tmp1),y
        inc     tmp1
        bne     :+
        inc     tmp1+1
:       lda     tmp1+1
        cmp     #>(__CODE_RUN__ + __CODE_SIZE__)
        bcc     zero_code_loop
        bne     zero_code_done
        lda     tmp1
        cmp     #<(__CODE_RUN__ + __CODE_SIZE__)
        bcc     zero_code_loop
zero_code_done:
        rts
.endif

; Error kind to message pointer (kinds 1..3).
err_tab_lo:
        .byte   <xex_internal, <xex_too_large, <xex_nested_usr
err_tab_hi:
        .byte   >xex_internal, >xex_too_large, >xex_nested_usr

; Code-generation error messages in runtime counted-string format.
xex_internal:  .byte 15, "internal error", $9B
xex_too_large: .byte 18, "program too large", $9B
xex_nested_usr: .byte 24, "nested USR not supported", $9B

; DOS filename interface, matching src/cmdline.bas.  Sparta-compatible DOS
; supplies successive names through CRNAME; otherwise each name is read from
; IOCB #0.  The filename buffer uses LBUFF while pass scratch is dead.
banner_msg:    .byte 19, "FastBasic Compiler", $9B
compiling_msg: .byte 13, "Compiling...", $9B
basic_prompt:  .byte 17, "BASIC  File Name "
output_prompt: .byte 18, "Output  File Name "
file_error_msg:.byte 11, "FILE ERROR", $9B

mc_open_output:
        lda     #<output_prompt
        ldx     #>output_prompt
        ldy     #OPNOT
        bne     mc_open_iocb

mc_open_input:
        lda     #<basic_prompt
        ldx     #>basic_prompt
        ldy     #OPNIN
        ; Fall through

; Gets the filename into mc_file_name and then opens with access mode in Y.
mc_open_iocb:
        sty     ICAX1+$10       ; Always IOCB#1
        jsr     mc_get_filename

        ldx     #$10
        lda     #<mc_file_name
        sta     ICBAL,x
        lda     #>mc_file_name
        sta     ICBAH,x
        lda     #0
        sta     ICAX2,x
        lda     #OPEN
        sta     ICCOM,x
        jsr     CIOV
        bmi     mc_file_error
        rts

mc_close_output:
        lda     IOERROR
        pha
        lda     #1
        jsr     EXE_CLOSE
        pla
        ora     IOERROR
        bmi     mc_file_error
        rts

mc_file_error:
        lda     #1
        jsr     EXE_CLOSE
        lda     #<file_error_msg
        ldx     #>file_error_msg
        jmp     error_msg

; Print a counted prompt in AX and obtain one filename.  Sparta CRNAME
; returns an EOL-terminated name; console input uses EXE_INPUT_STR's counted
; string in LBUFF.  Both paths finish with an EOL for CIO OPEN.
mc_get_filename:
        jsr     EXE_PRINT_STR
        lda     $700
        cmp     #'S'
        bne     mf_console

        ; Call Sparta CRNAME at (DOSVEC)+3.  Its RTS returns to our caller.
        lda     DOSVEC
        adc     #(ZCRNAME - 1)
        sta     mf_crname+1
        lda     DOSVEC+1
        adc     #0
        sta     mf_crname+2
mf_crname:
        jsr     $FFFF

        ldy     #COMFNAM
        ldx     #0
mf_cmd_copy:
        lda     (DOSVEC),y
        sta     mc_file_name,x
        inx
        cmp     #$9B
        beq     mf_cmd_done
        iny
        cpx     #28
        bcc     mf_cmd_copy
mf_cmd_done:
        cpx     #5
        bcc     mf_console
        stx     mc_file_str
        lda     #<mc_file_str
        ldx     #>mc_file_str
        jsr     EXE_PRINT_STR
        ldx     mc_file_str
        bne     mf_finish       ; CRNAME returns a device-qualified name

mf_console:
        lda     #'?'
        jsr     putc
        lda     #' '
        jsr     putc
        jsr     EXE_INPUT_STR
        lda     IOERROR
        bmi     mc_file_error
        ldx     mc_file_str
        bmi     mc_file_error

; Add D: unless the name already has a device colon in position 2 or 3.
; X is the counted-string length; finish with the EOL required by CIO OPEN.
mf_prefix:
        cpx     #3
        bcc     mf_default
        lda     mc_file_name+1
        cmp     #':'
        beq     mf_finish
        lda     mc_file_name+2
        cmp     #':'
        beq     mf_finish
mf_default:
        txa
        beq     mf_insert
        tay
mf_move:
        dey
        lda     mc_file_name,y
        sta     mc_file_name+2,y
        tya
        bne     mf_move
mf_insert:
        lda     #'D'
        sta     mc_file_name
        lda     #':'
        sta     mc_file_name+1
        inx
        inx
mf_finish:
        lda     #$9B
        sta     mc_file_name,x
        stx     mc_file_str
        rts
