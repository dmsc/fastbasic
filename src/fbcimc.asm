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

; fbcimc.asm: file-interface MC compiler front end
; ------------------------------------------------
;
; Reads a BASIC source filename and writes the generated XEX.  The common
; compiler core is included directly so the front end can fall through into it.

        .export         mc_open_output, mc_close_output
        .importzp       IOCHN, IOERROR, mc_data_len, mc_err_kind, mc_final_pass
        .include        "mc-common.inc"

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
        lda     #0
        sta     mc_input_iocb
        plp
        bcc     :+
        jmp     mc_error
:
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
        lda     err_tab_lo,y
        ldx     err_tab_hi,y
        bne     error_msg

; Error kind to message pointer.  All messages live in CODE, so the high
; byte is non-zero and the BNE above is unconditional.
err_tab_lo:
        .byte   <xex_internal, <xex_internal, <xex_internal
        .byte   <xex_too_large, <xex_internal, <xex_internal, <xex_nested_usr
err_tab_hi:
        .byte   >xex_internal, >xex_internal, >xex_internal
        .byte   >xex_too_large, >xex_internal, >xex_internal, >xex_nested_usr

        .include        "mc-errors.inc"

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
        jsr     mc_get_filename
        ldy     #OPNOT
        jsr     mc_open_iocb
        lda     #$10
        sta     IOCHN
        lda     #0
        sta     IOERROR
        rts

mc_open_input:
        lda     #<basic_prompt
        ldx     #>basic_prompt
        jsr     mc_get_filename
        ldy     #OPNIN
        ; Fall through

; Open the filename in mc_file_name with access mode in Y.
mc_open_iocb:
        ldx     #$10
        lda     #<mc_file_name
        sta     ICBAL,x
        lda     #>mc_file_name
        sta     ICBAH,x
        tya
        sta     ICAX1,x
        lda     #0
        sta     ICAX2,x
        lda     #OPEN
        sta     ICCOM,x
        jsr     CIOV
        cpy     #1
        bne     mf_io_error_jmp
        lda     #$10
        sta     mc_input_iocb
        rts

mc_close_output:
        lda     IOERROR
        sta     mc_io_error
        lda     #1
        jsr     EXE_CLOSE
        lda     #0
        sta     IOCHN
        ldx     mc_io_error
        dex
        bne     mf_io_error_jmp
        ldx     IOERROR
        dex
        beq     :+
mf_io_error_jmp:
        jmp     mc_file_error
:       rts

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
        sta     tmp1
        lda     DOSVEC+1
        adc     #0
        sta     tmp1+1
        jsr     mf_crname

        lda     DOSVEC
        sta     tmp1
        lda     DOSVEC+1
        sta     tmp1+1
        ldy     #COMFNAM
        ldx     #0
mf_cmd_copy:
        lda     (tmp1),y
        cmp     #$9B
        beq     mf_cmd_done
        sta     mc_file_name,x
        inx
        iny
        cpx     #28
        bcc     mf_cmd_copy
mf_cmd_done:
        stx     mc_file_str
        cpx     #4
        bcc     mf_console
        lda     #<mc_file_str
        ldx     #>mc_file_str
        jsr     EXE_PRINT_STR
        lda     #$9B
        jsr     putc
        ldx     mc_file_str
        jmp     mf_prefix

; CRNAME tail call; tmp1 holds its address.
mf_crname:
        jmp     (tmp1)

mf_console:
        lda     #'?'
        jsr     putc
        lda     #' '
        jsr     putc
        jsr     EXE_INPUT_STR
        ldy     IOERROR
        dey
        bne     mc_file_error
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
        txa
        clc
        adc     #2
        tax
mf_finish:
        lda     #$9B
        sta     mc_file_name,x
        stx     mc_file_str
        clc
        rts

mc_file_error:
        lda     #1
        jsr     EXE_CLOSE
        lda     #0
        sta     IOCHN
        lda     #<file_error_msg
        ldx     #>file_error_msg
        jmp     error_msg

        .include        "mc-next-line.inc"
