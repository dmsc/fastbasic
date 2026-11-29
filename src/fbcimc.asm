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

; fbcimc.asm: Atari-hosted MC compiler front end
; ----------------------------------------------
;
; Reads BASIC source through a 256-byte buffer, feeds the existing parser one
; line at a time, and writes the generated XEX.  Production builds use the
; command-line compiler's DOS filename interface; parse/debug builds retain
; the streaming IOCB #0 interface.

        .export         mc_next_line, mc_compiler_start, mc_laddr_start
        .export         mc_ir_page
        .export         mc_ir_end, mc_target_base, mc_ref_base
        .export         mc_ref_count, mc_ref_limit, mc_tables_end, mc_patch
        .export         mc_label_order_base, mc_label_order_count
        .import         parser_start, parser_alloc_init
        .import         putc, EXE_END
        .import         EXE_PRINT_STR, EXE_INT_STR
        .import         __HEAP_RUN__
        .importzp       buf_ptr, end_ptr, saved_cpu_stack
        .importzp       opos, var_count, label_count, linenum, bpos, bmax, prog_ptr
        .importzp       var_buf, var_ptr, label_buf, laddr_buf, mem_end, reloc_addr
        .importzp       TOK_DATA, TOK_CSTRING
        .import         mc_sort_label_order
.ifdef MC_WRITE_XEX
        .import         bytecode_start
        .import         start, compiled_var_page, compiled_num_vars
        .import         compiled_code_lo, compiled_code_hi
        .import         compiled_entry_lo, compiled_entry_hi
        .import         __RUNTIME_LOAD__, __RUNTIME_SIZE__
        .import         __INTERP_RUN__, __INTERP_SIZE__
        .import         __CODE_RUN__, __CODE_SIZE__
        .import         __MCTOK_RUN__
        .import         __MCTPL_RUN__, __MCTPL_SIZE__
        .import         __MCGEN_RUN__, __MCGEN_SIZE__
        .import         __BSS_RUN__, __BSS_SIZE__

; Generated code uses the whole CODE segment up to its two fixed overlays.
; The IR moves to the top of RAM, leaving the heap below it for varrefs.
MC_CODESTATE = __MCTOK_RUN__ - 1280
mc_label_code = MC_CODESTATE
mc_fix_list = mc_label_code + 512
MC_VARREFS = __HEAP_RUN__
MC_CODE_MAX = MC_CODESTATE - bytecode_start
mc_code_end = MC_CODESTATE
MC_PMGBASE  = $A03D
MC_PMGMODE  = MC_PMGBASE + 1

.assert bytecode_start = __CODE_RUN__, lderror, "bytecode_start must start CODE"
.assert mc_fix_list + 768 = __MCTOK_RUN__, lderror, "code overlays must end at MCTOK"
.assert __CODE_RUN__ + __CODE_SIZE__ = __MCTOK_RUN__, lderror, "MCTOK must follow CODE"
.assert __MCTPL_RUN__ + __MCTPL_SIZE__ = __MCGEN_RUN__, lderror, "MCGEN must follow MCTPL"
.assert __MCGEN_RUN__ + __MCGEN_SIZE__ = __BSS_RUN__, lderror, "BSS must follow MCGEN"
.assert __HEAP_RUN__ >= __BSS_RUN__ + __BSS_SIZE__, lderror, "HEAP overlaps BSS"
.assert __CODE_SIZE__ >= MC_CODE_MAX, lderror, "CODE staging area too small"
.assert MC_CODE_MAX >= 10, lderror, "MC output space is smaller than the preamble"
        .import         EXE_PRINT_TAB, EXE_PRINT_RTAB
        .import         EXE_MUL, EXE_DIV, EXE_MOD
        .import         EXE_COPY_STR, EXE_CAT_STR, EXE_CHR, EXE_CMP_STR, EXE_STR_IDX
        .import         EXE_FOR, EXE_FOR_NEXT
        .import         EXE_PUT, EXE_TIME, EXE_MSET, EXE_MOVE, EXE_NMOVE
        .import         EXE_PMGRAPHICS, EXE_XIO, EXE_INPUT_STR, EXE_SGN
        .import         EXE_GETKEY, EXE_VAL, EXE_CLOSE, EXE_IOCHN
        .import         EXE_GRAPHICS, EXE_GET, EXE_BGET, EXE_BPUT, EXE_POSITION
        .import         EXE_DRAWTO
        .import         alloc_array
        .import         pmgbase_addr_lo, pmgbase_addr_hi
        .import         pmgmode_addr_lo, pmgmode_addr_hi
        .import         stack_l, stack_h
        .import         mc_tok_tab_l, mc_tok_tab_h
        .importzp       TOK_USR_ADDR, TOK_USR_CALL
.ifdef MC_FILE_IO
        .importzp       IOCHN, IOERROR
.endif
.ifdef FASTBASIC_FP
        .importzp       TOK_FLOAT
        .import         mc_fp_const
        .export         mc_gen_float
.endif
        .import         mc_repl_tab_l, mc_repl_tab_h
        .export         mc_repl_byte, mc_repl_lo, mc_repl_hi, mc_repl_word
        .export         mc_repl_lo_reloc, mc_repl_hi_reloc, mc_repl_word_reloc
        .export         mc_repl_label
        .export         mc_repl_var_lo, mc_repl_var_hi, mc_repl_var_lo_p1
        .export         mc_repl_var_addr, mc_repl_var_addr_p1
        .export         mc_gen_cstring, mc_gen_usr_addr, mc_gen_usr_call
        .importzp       sptr, saddr, move_dest
        .import         mc_walk_first, mc_walk_next
        .importzp       mc_w_tok, mc_w_ptr
        .importzp       mc_w_label
        .importzp       mc_w_off
        .include        "mc-walker.inc"
.endif
        .import         mc_tok_size, mc_tok_label_offset
        .import         mc_peep_run, mc_rebuild_refs, mc_remove_unused_labels
        .import         mc_const_prop, mc_remove_saddr_saves
        .import         mc_for_rewrite
.ifdef MC_DEBUG
        .import         mc_debug_convert, mc_debug_after_passes
.endif
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest

        .include        "atari.inc"
        .include        "mc-scratch.inc"

; The streaming source buffer overlaps the pass-private scratch overlay.
; Filename input finishes before source reading starts, and parsing finishes
; before any pass reuses this area.  This keeps 256 bytes out of persistent BSS
; and leaves LBUFF available for runtime string formatting on error paths.
mc_buf = MC_SCRATCH_BASE + $200
.assert mc_buf >= LBUFF + 128, lderror, "source buffer overlaps parser LBUFF"
.assert mc_buf >= $480 + 80, lderror, "source buffer overlaps runtime stack"
.assert mc_buf + 256 <= MC_SCRATCH_BASE + MC_SCRATCH_SIZE, lderror, "source buffer exceeds scratch"

        .segment "BSS"
mc_len:         .res    2
mc_have_line:   .res    1
mc_eof:         .res    1
mc_io_error:    .res    1
mc_input_iocb:  .res    1
; parser_start replaces saved_cpu_stack.  Keep the DOS return stack in BSS so
; fatal file-I/O paths can exit safely from inside nested helper calls.
mc_return_stack:.res    1
.ifdef MC_FILE_IO
; Filenames are needed only before parsing or after code generation, when the
; $0400 pass overlays are dead.  LBUFF is also EXE_INPUT_STR's string buffer.
mc_file_name = LBUFF
mc_file_str  = LBUFF - 1
.endif
; Saved start of the parser label-address table.  parse_eof advances
; laddr_buf to the end of the table, so the reader saves the start at EOF.
mc_laddr_start: .res    2
; Converted label tables, laid out directly after the IR:
;   targets: 3 bytes per label, indexed by label number
;            [offset lo, offset hi, kind]
;   refs:    3 bytes per reference, sorted by patch offset
;            [patch lo, patch hi, target label]
mc_ref_count:   .res    2
mc_ref_limit:   .res    2
mc_label_limit: .res    1
mc_extra_labels:.res    1
mc_order_bytes: .res    2
mc_scan_end:    .res    2
mc_scan_target: .res    2
mc_scan_patch:  .res    2
mc_scan_label:  .res    1
mc_scan_off:    .res    2
; Page of the current IR base.  The IR starts page-aligned and may be moved
; to the top of RAM before code generation.
mc_ir_page:     .res    1
; Contiguous heap-table boundaries.  The target table starts at the IR end.
mc_ir_end:      .res    2
mc_ref_base:    .res    2
mc_label_order_base: .res 2
mc_tables_end:  .res    2
mc_target_base = mc_ir_end
; Conversion-only target size; mc_scan_end is not live until add_local_labels.
mc_target_bytes = mc_scan_end
mc_total_bytes: .res    2
mc_patch:       .res    2
mc_target_count:.res    2
mc_label_order_count: .res 1
mc_global_labels: .res 1
.ifdef MC_WRITE_XEX
mc_xex_left:    .res    2
; mc_code_ptr is the staging pointer; mc_code_base is the final load address.
mc_code_ptr:    .res    2
mc_code_base:   .res    2
mc_var_ref_ptr: .res    2
mc_heap_page:   .res    1
mc_gen_err:     .res    1
; String/DATA storage remains live through codegen.
mc_data_buf:    .res    2048
mc_data_len:    .res    2
mc_data_map_count: .res 1
mc_data_src_lo: .res    64
mc_data_src_hi: .res    64
mc_data_dst_lo: .res    64
mc_data_dst_hi: .res    64
mc_data_len_lo: .res    64
mc_data_len_hi: .res    64
mc_data_copy_len: .res  2
mc_data_orig_len: .res  2
mc_reloc_idx:   .res    2
; Current CSTRING offset in the extracted data area; advanced in IR order.
mc_str_addr:    .res    2
mc_fix_count:   .res    2
mc_fix_label:   .res    1
mc_fix_off:     .res    2
mc_repl_arg:    .res    1
mc_emit_byte:   .res    1
mc_code_full:   .res    1
mc_err_kind:    .res    1
mc_src_lo:      .res    1
mc_src_hi:      .res    1
.endif

        .segment "MCGEN"
; Entry point from the MC runtime startup.  The runtime has already opened
; IOCB #0 (it closes channels 7..1 only) and cleared the zero page state.
mc_compiler_start:
        ; Keep the DOS return stack; parser_start overwrites saved_cpu_stack.
        lda     saved_cpu_stack
        sta     mc_return_stack

        lda     #0
        sta     mc_len
        sta     mc_len+1
        sta     mc_have_line
        sta     mc_eof
        sta     mc_io_error
        sta     mc_input_iocb

        ; The linker addresses the IR at __HEAP_RUN__, so labels are stored
        ; relative to that base.  The command-line compiler uses reloc_addr;
        ; the MC compiler keeps it zero.
        sta     reloc_addr
        sta     reloc_addr+1
.ifdef MC_FILE_IO
        lda     #<banner_msg
        ldx     #>banner_msg
        jsr     EXE_PRINT_STR
        jsr     mc_open_input
        lda     #<compiling_msg
        ldx     #>compiling_msg
        jsr     EXE_PRINT_STR
.endif

        ; Parser memory starts at the page-aligned HEAP segment.
        lda     #<__HEAP_RUN__
        ldy     #>__HEAP_RUN__
        sty     mc_ir_page
        jsr     parser_alloc_init

        jsr     parser_start
.ifdef MC_FILE_IO
        jsr     mc_close_input
.endif
        bcc     :+
        jmp     mc_error
:       lda     mc_io_error
        beq     :+
.ifdef MC_FILE_IO
        jmp     mc_file_error
.else
        jmp     mc_io_error_msg
.endif
:

        ; Convert the parser's absolute label-address list into compact
        ; relative target/reference tables.
        jsr     mc_convert_labels
        bcc     :+
        jmp     mc_nomem
:       jsr     mc_add_local_labels
        bcc     :+
        jmp     mc_nomem
:       jsr     mc_sort_label_order
.ifdef MC_WRITE_XEX
        ; DATA extraction and address relocation must run before the FOR pass:
        ; NUM operands still hold absolute IR addresses and FOR can move DATA
        ; blocks.  CSTRING data stays in the IR until after the peephole, then
        ; is extracted before code generation.
        jsr     mc_extract_data
        lda     mc_gen_err
        beq     :+
        jmp     mc_data_error
:       jsr     mc_reloc_data
        lda     mc_gen_err
        beq     :+
        jmp     mc_data_error
:
.endif
.ifdef MC_RUN_PASSES
        jsr     mc_const_prop
.endif
        jsr     mc_peep_run
.ifdef MC_RUN_PASSES
        jsr     mc_remove_saddr_saves
        jsr     mc_for_rewrite
.endif
        jsr     mc_rebuild_refs
        bcc     :+
        jmp     mc_nomem
:       jsr     mc_remove_unused_labels

.ifdef MC_WRITE_XEX
        ; CSTRINGs are dead to the peephole now.  Extract them before codegen
        ; so mc_data_len is final when code generation starts.
        jsr     mc_extract_cstrings
        lda     mc_gen_err
        beq     :+
        jmp     mc_data_error
:       jsr     mc_move_ir_to_top
        bcc     :+
        lda     #1
        sta     mc_gen_err
        lda     #3
        sta     mc_err_kind
        jmp     mc_data_error
:       clc
        lda     #<bytecode_start
        adc     mc_data_len
        sta     mc_code_base
        lda     #>bytecode_start
        adc     mc_data_len+1
        sta     mc_code_base+1
        jsr     mc_gen_code
        lda     mc_gen_err
        bne     :+
        jsr     mc_finish_layout
:       jsr     mc_write_xex
        jmp     mc_exit
.endif

.ifdef MC_DEBUG
        jsr     mc_debug_after_passes
        bcc     debug_after_passes
        jmp     mc_exit
debug_after_passes:
.endif

.ifndef MC_WRITE_XEX
        ; Success: report the parser state for the conformance harness.
        lda     #<ok_msg
        ldx     #>ok_msg
        jsr     EXE_PRINT_STR
        lda     opos
        ldx     #0
        jsr     mc_print_dec8
        lda     #<ok_ir
        ldx     #>ok_ir
        jsr     EXE_PRINT_STR
        lda     mc_ir_end
        sec
        sbc     #<__HEAP_RUN__
        sta     tmp1
        lda     mc_ir_end+1
        sbc     #>__HEAP_RUN__
        sta     tmp2
        lda     tmp1
        ldx     tmp2
        jsr     mc_print_dec16
        lda     #<ok_vars
        ldx     #>ok_vars
        jsr     EXE_PRINT_STR
        lda     var_count
        ldx     #0
        jsr     mc_print_dec8
        lda     #<ok_labels
        ldx     #>ok_labels
        jsr     EXE_PRINT_STR
        lda     label_count
        ldx     #0
        jsr     mc_print_dec8
        lda     #<ok_glabels
        ldx     #>ok_glabels
        jsr     EXE_PRINT_STR
        lda     mc_global_labels
        ldx     #0
        jsr     mc_print_dec8
        lda     #<ok_refs
        ldx     #>ok_refs
        jsr     EXE_PRINT_STR
        lda     mc_ref_count
        ldx     mc_ref_count+1
        jsr     mc_print_dec16
        lda     #$9B
        jsr     putc
        jmp     mc_exit
.endif

.ifndef MC_FILE_IO
mc_io_error_msg:
        lda     #<err_io_msg
        ldx     #>err_io_msg
        jsr     EXE_PRINT_STR
        jmp     mc_exit
.endif

mc_nomem:
        lda     #<err_nomem_msg
        ldx     #>err_nomem_msg
        jsr     EXE_PRINT_STR
        jmp     mc_exit

.ifdef MC_WRITE_XEX
mc_data_error:
        jsr     mc_write_xex
        jmp     mc_exit
.endif

mc_error:
        lda     #<err_line
        ldx     #>err_line
        jsr     EXE_PRINT_STR
        lda     linenum
        ldx     linenum+1
        jsr     mc_print_dec16
        lda     #<err_pos
        ldx     #>err_pos
        jsr     EXE_PRINT_STR
        lda     bmax
        ldx     #0
        jsr     mc_print_dec8
        lda     #$9B
        jsr     putc
mc_exit:
        lda     mc_return_stack
        sta     saved_cpu_stack
        jmp     EXE_END

; AX -> decimal string -> console, using the runtime's existing formatter.
mc_print_dec16:
        jsr     EXE_INT_STR
        jmp     EXE_PRINT_STR
mc_print_dec8:
        ldx     #0
        jmp     mc_print_dec16

.ifndef MC_WRITE_XEX
ok_msg:    .byte 8, "OK opos="
ok_ir:     .byte 4, " ir="
ok_vars:   .byte 6, " vars="
ok_labels: .byte 8, " labels="
ok_glabels: .byte 9, " glabels="
ok_refs:   .byte 6, " refs="
.endif
err_line:  .byte 9, " at line "
err_pos:   .byte 8, " column "
err_nomem_msg: .byte 14, "out of memory", $9B
.ifndef MC_FILE_IO
err_io_msg:    .byte 10, "I/O error", $9B
.endif

.ifdef MC_FILE_IO
; DOS filename interface, matching src/cmdline.bas.  Sparta-compatible DOS
; supplies successive names through CRNAME; otherwise each name is read from
; IOCB #0.  The filename buffer uses LBUFF while pass scratch is dead.
banner_msg:    .byte 19, "FastBasic Compiler", $9B
compiling_msg: .byte 13, "Compiling...", $9B
basic_prompt:  .byte 17, "BASIC  File Name "
output_prompt: .byte 18, "Output  File Name "
file_error_msg:.byte 11, "FILE ERROR", $9B
press_msg:     .byte 23, "Press any key to exit.", $9B

mc_open_input:
        lda     #<basic_prompt
        ldx     #>basic_prompt
        jsr     mc_get_filename
        ldx     #$10
        lda     #<mc_file_name
        sta     ICBAL,x
        lda     #>mc_file_name
        sta     ICBAH,x
        lda     #OPNIN
        sta     ICAX1,x
        lda     #0
        sta     ICAX2,x
        lda     #OPEN
        sta     ICCOM,x
        jsr     CIOV
        cpy     #1
        beq     :+
        tya
        jmp     mc_file_error
:       lda     #$10
        sta     mc_input_iocb
        rts

; Close IOCB #1 without changing the parser result in carry.
mc_close_input:
        php
        lda     #1
        jsr     EXE_CLOSE
        lda     #0
        sta     mc_input_iocb
        plp
        rts

mc_open_output:
        lda     #<output_prompt
        ldx     #>output_prompt
        jsr     mc_get_filename
        ldx     #$10
        lda     #<mc_file_name
        sta     ICBAL,x
        lda     #>mc_file_name
        sta     ICBAH,x
        lda     #OPNOT
        sta     ICAX1,x
        lda     #0
        sta     ICAX2,x
        lda     #OPEN
        sta     ICCOM,x
        jsr     CIOV
        cpy     #1
        beq     :+
        tya
        jmp     mc_file_error
:       lda     #$10
        sta     IOCHN
        lda     #0
        sta     IOERROR
        rts

mc_close_output:
        lda     IOERROR
        sta     mc_io_error
        lda     #1
        jsr     EXE_CLOSE
        lda     IOERROR
        cmp     #1
        beq     :+
        sta     mc_io_error
:       lda     #0
        sta     IOCHN
        lda     mc_io_error
        cmp     #1
        beq     :+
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
        clc
        adc     #ZCRNAME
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

mf_console:
        lda     #'?'
        jsr     putc
        lda     #' '
        jsr     putc
        jsr     EXE_INPUT_STR
        lda     IOERROR
        cmp     #1
        beq     :+
        jmp     mc_file_error
:
        ldx     mc_file_str
        cpx     #128
        bcc     mf_prefix
        lda     #TRNRCD
        jmp     mc_file_error

; CRNAME tail call; tmp1 holds its address.
mf_crname:
        jmp     (tmp1)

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
        lda     #0
        sta     IOCHN
        lda     #<file_error_msg
        ldx     #>file_error_msg
        jsr     EXE_PRINT_STR
        lda     #<press_msg
        ldx     #>press_msg
        jsr     EXE_PRINT_STR
        lda     #1
        jsr     EXE_CLOSE
        ldx     #0
        lda     #GETCHR
        sta     ICCOM,x
        lda     #0
        sta     ICBLL,x
        sta     ICBLH,x
        jsr     CIOV
        jmp     mc_exit
.endif

;----------------------------------------------------------------------
; mc_convert_labels: turn the parser's label-address list into compact
; relative tables.
;
; The parser stores the final absolute address of every label target and
; every forward reference, relative to __HEAP_RUN__.  After parsing:
;   [__HEAP_RUN__, mc_ir_end)     IR, including the final TOK_END
;   [mc_ir_end, mc_tables_end)    labels and refs
;
; Targets are indexed by label number, 3 bytes each:
;   offset low, offset high, kind (0=code, 1=data)
; References are in patch-offset order, 3 bytes each:
;   patch offset low, patch offset high, target label number
;
; Returns carry set when the converted tables do not fit in memory.
;----------------------------------------------------------------------
mc_convert_labels:
        lda     label_count
        sta     mc_global_labels
.ifdef MC_DEBUG
        jsr     mc_debug_convert
.endif
        ; IR end = prog_ptr + opos
        clc
        lda     prog_ptr
        adc     opos
        sta     mc_ir_end
        lda     prog_ptr+1
        adc     #0
        sta     mc_ir_end+1

        ; N = number of 4-byte entries in the label-address list.
        lda     mem_end
        sec
        sbc     mc_laddr_start
        sta     tmp1
        lda     mem_end+1
        sbc     mc_laddr_start+1
        sta     tmp1+1
        lsr     tmp1+1
        ror     tmp1
        lsr     tmp1+1
        ror     tmp1

        ; Reserve temporary capacity for local labels created from the
        ; parser's absolute FOR/IF jump targets.  Up to 128 extra slots.
        lda     label_count
        cmp     #128
        bcc     :+
        eor     #$FF
        sta     mc_extra_labels
        jmp     :++
:       lda     #128
        sta     mc_extra_labels
:       clc
        lda     label_count
        adc     mc_extra_labels
        sta     mc_label_limit

        ; target_bytes = label_limit * 3.  Failed syntax rules can leave
        ; extra label names behind, so slots without a target are kept but
        ; marked undefined.
        lda     mc_label_limit
        sta     tmp2
        lda     #0
        sta     tmp2+1
        asl     tmp2
        rol     tmp2+1
        lda     tmp2
        clc
        adc     mc_label_limit
        sta     mc_target_bytes
        lda     tmp2+1
        adc     #0
        sta     mc_target_bytes+1

        ; Count actual target entries (type 128).
        lda     mc_laddr_start
        sta     move_source
        lda     mc_laddr_start+1
        sta     move_source+1
        lda     #0
        sta     mc_patch
        sta     mc_patch+1
conv_count:
        lda     move_source
        cmp     mem_end
        lda     move_source+1
        sbc     mem_end+1
        bcc     :+
        jmp     conv_counted
:       ldy     #1
        lda     (move_source),y
        cmp     #128
        bne     :+
        inc     mc_patch
        bne     :+
        inc     mc_patch+1
:       clc
        lda     move_source
        adc     #4
        sta     move_source
        bcc     conv_count
        inc     move_source+1
        jmp     conv_count

conv_counted:
        ; R = N - target entries
        lda     tmp1
        sec
        sbc     mc_patch
        sta     mc_ref_count
        lda     tmp1+1
        sbc     mc_patch+1
        sta     mc_ref_count+1
        bcs     :+
        sec
        rts
:
        clc
        lda     mc_ref_count
        adc     mc_extra_labels
        sta     mc_ref_limit
        lda     mc_ref_count+1
        adc     #0
        sta     mc_ref_limit+1
        lda     mc_patch
        sta     mc_target_count
        lda     mc_patch+1
        sta     mc_target_count+1
        lda     mc_label_limit
        sta     mc_order_bytes
        lda     #0
        sta     mc_order_bytes+1

        ; total = target_bytes + ref_limit * 3 + order_bytes
        lda     mc_ref_limit
        sta     tmp2
        lda     mc_ref_limit+1
        sta     tmp2+1
        asl     tmp2
        rol     tmp2+1
        lda     tmp2
        clc
        adc     mc_ref_limit
        sta     tmp2
        lda     tmp2+1
        adc     mc_ref_limit+1
        sta     tmp2+1
        clc
        lda     mc_target_bytes
        adc     tmp2
        sta     mc_total_bytes
        lda     mc_target_bytes+1
        adc     tmp2+1
        sta     mc_total_bytes+1
        clc
        lda     mc_total_bytes
        adc     mc_order_bytes
        sta     mc_total_bytes
        lda     mc_total_bytes+1
        adc     mc_order_bytes+1
        sta     mc_total_bytes+1

        ; Make sure the temporary output tables fit below MEMTOP.
        clc
        lda     mem_end
        adc     mc_total_bytes
        tay
        lda     mem_end+1
        adc     mc_total_bytes+1
        tax
        bcc     :+
        jmp     conv_fail
:       cpy     MEMTOP
        txa
        sbc     MEMTOP+1
        bcc     :+
        jmp     conv_fail
:

        ; Output starts at the current end of parser memory.  mc_scan_target
        ; is conversion-only scratch; mc_target_base aliases the final IR end.
        lda     mem_end
        sta     mc_scan_target
        lda     mem_end+1
        sta     mc_scan_target+1
        clc
        lda     mc_scan_target
        adc     mc_target_bytes
        sta     mc_ref_base
        lda     mc_scan_target+1
        adc     mc_target_bytes+1
        sta     mc_ref_base+1
        lda     mc_ref_base
        sta     move_dest
        lda     mc_ref_base+1
        sta     move_dest+1
        ; The label-order list follows the reference table.
        clc
        lda     mc_ref_base
        adc     tmp2
        sta     tmp1
        lda     mc_ref_base+1
        adc     tmp2+1
        sta     tmp1+1

        ; Mark all target kind bytes as unset.
        lda     mc_scan_target
        sta     tmp2
        lda     mc_scan_target+1
        sta     tmp2+1
        ldx     mc_label_limit
        beq     :+
        lda     #$FE
:       ldy     #2
        sta     (tmp2),y
        clc
        lda     tmp2
        adc     #3
        sta     tmp2
        bcc     :+
        inc     tmp2+1
:       dex
        bne     :-

        ; Walk the label-address list.
        lda     mc_laddr_start
        sta     move_source
        lda     mc_laddr_start+1
        sta     move_source+1
conv_scan:
        lda     move_source
        cmp     mem_end
        lda     move_source+1
        sbc     mem_end+1
        bcc     :+
        jmp     conv_scanned
:
        ldy     #0
        lda     (move_source),y
        sta     tmp3            ; label number
        ldy     #1
        lda     (move_source),y
        cmp     #128
        bne     :+
        jmp     conv_target
:

        ; Reference: entry[2]=address high, entry[3]=address low.
        ldy     #3
        lda     (move_source),y
        sec
        sbc     #<__HEAP_RUN__
        sta     mc_patch
        dey
        lda     (move_source),y
        sbc     #>__HEAP_RUN__
        sta     mc_patch+1

        ; Store the label number directly in the IR operand.  The
        ; post-peephole pass rebuilds the patch table from this stream.
        clc
        lda     mc_patch
        adc     #<__HEAP_RUN__
        sta     tmp2
        lda     mc_patch+1
        adc     #>__HEAP_RUN__
        sta     tmp2+1
        ldy     #0
        lda     tmp3
        sta     (tmp2),y
        iny
        lda     #0
        sta     (tmp2),y

        ldy     #0
        lda     mc_patch
        sta     (move_dest),y
        iny
        lda     mc_patch+1
        sta     (move_dest),y
        iny
        lda     tmp3
        sta     (move_dest),y

        clc
        lda     move_dest
        adc     #3
        sta     move_dest
        bcs     :+
        jmp     conv_next
:       inc     move_dest+1
        jmp     conv_next

conv_target:
        ; Target: entry[2]=address high, entry[3]=address low.
        ldy     #3
        lda     (move_source),y
        sec
        sbc     #<__HEAP_RUN__
        sta     mc_patch
        dey
        lda     (move_source),y
        sbc     #>__HEAP_RUN__
        sta     mc_patch+1

        ; target_ptr = target_base + label * 3
        lda     tmp3
        sta     tmp2
        lda     #0
        sta     tmp2+1
        asl     tmp2
        rol     tmp2+1
        lda     tmp2
        clc
        adc     tmp3
        sta     tmp2
        lda     tmp2+1
        adc     #0
        sta     tmp2+1
        clc
        lda     mc_scan_target
        adc     tmp2
        sta     tmp2
        lda     mc_scan_target+1
        adc     tmp2+1
        sta     tmp2+1

        ldy     #0
        lda     mc_patch
        sta     (tmp2),y
        iny
        lda     mc_patch+1
        sta     (tmp2),y
        iny
        lda     #$FF
        sta     (tmp2),y
        ; Target entries are appended in definition (offset) order.
        ldy     #0
        lda     tmp3
        sta     (tmp1),y
        inc     tmp1
        bne     conv_next
        inc     tmp1+1

conv_next:
        clc
        lda     move_source
        adc     #4
        sta     move_source
        bcs     :+
        jmp     conv_scan
:       inc     move_source+1
        jmp     conv_scan

conv_scanned:
        ; Fill target kinds from the label name table.  PROC labels have
        ; type 0; DATA/DLI labels store their array type via E_LABEL_SET_TYPE.
        lda     var_ptr
        sta     tmp2
        lda     var_ptr+1
        sta     tmp2+1
        ldx     #0
conv_kind_loop:
        cpx     label_count
        beq     conv_copy
        ldy     #0
conv_kind_name:
        lda     (tmp2),y
        bmi     conv_kind_type
        iny
        bne     conv_kind_name
        inc     tmp2+1
        jmp     conv_kind_name
conv_kind_type:
        iny
        lda     (tmp2),y
        cmp     #0
        beq     :+
        lda     #1
:       sta     mc_patch
        iny
        tya
        clc
        adc     tmp2
        sta     tmp2
        bcc     :+
        inc     tmp2+1
:
        ; target kind address = target_base + label * 3 + 2
        stx     tmp3
        lda     #0
        sta     tmp3+1
        asl     tmp3
        rol     tmp3+1
        txa
        clc
        adc     tmp3
        sta     tmp3
        lda     tmp3+1
        adc     #0
        sta     tmp3+1
        clc
        lda     tmp3
        adc     #2
        sta     tmp3
        lda     tmp3+1
        adc     #0
        sta     tmp3+1
        clc
        lda     mc_scan_target
        adc     tmp3
        sta     tmp3
        lda     mc_scan_target+1
        adc     tmp3+1
        sta     tmp3+1
        ldy     #0
        lda     (tmp3),y
        cmp     #$FE
        beq     :+
        lda     mc_patch
        sta     (tmp3),y
:       inx
        jmp     conv_kind_loop

conv_copy:
        ; Move the converted tables down over the now-unused name tables.
        lda     mc_total_bytes
        ora     mc_total_bytes+1
        beq     conv_copied
        lda     mem_end
        sta     move_source
        lda     mem_end+1
        sta     move_source+1
        lda     mc_ir_end
        sta     move_dest
        lda     mc_ir_end+1
        sta     move_dest+1
        lda     mc_total_bytes
        sta     tmp1
        lda     mc_total_bytes+1
        sta     tmp1+1
        ldy     #0
conv_copy_loop:
        lda     (move_source),y
        sta     (move_dest),y
        iny
        bne     :+
        inc     move_source+1
        inc     move_dest+1
:       lda     tmp1
        bne     :+
        dec     tmp1+1
:       dec     tmp1
        lda     tmp1
        ora     tmp1+1
        bne     conv_copy_loop

conv_copied:
        ; Final table locations.  mc_target_base already aliases mc_ir_end.
        clc
        lda     mc_ir_end
        adc     mc_target_bytes
        sta     mc_ref_base
        lda     mc_ir_end+1
        adc     mc_target_bytes+1
        sta     mc_ref_base+1
        clc
        lda     mc_ir_end
        adc     mc_total_bytes
        sta     mc_tables_end
        lda     mc_ir_end+1
        adc     mc_total_bytes+1
        sta     mc_tables_end+1
        sec
        lda     mc_tables_end
        sbc     mc_order_bytes
        sta     mc_label_order_base
        lda     mc_tables_end+1
        sbc     mc_order_bytes+1
        sta     mc_label_order_base+1
        lda     mc_target_count
        sta     mc_label_order_count

        ; The parser memory now starts after the converted tables.
        lda     mc_tables_end
        sta     var_buf
        sta     label_buf
        sta     laddr_buf
        sta     mem_end
        lda     mc_tables_end+1
        sta     var_buf+1
        sta     label_buf+1
        sta     laddr_buf+1
        sta     mem_end+1
        lda     mc_ir_end
        sta     prog_ptr
        lda     mc_ir_end+1
        sta     prog_ptr+1
        lda     #0
        sta     opos
        clc
        rts

conv_fail:
        sec
        rts

;----------------------------------------------------------------------
; Helpers for local (parser-patched) control-flow labels.
;----------------------------------------------------------------------

; tmp1 = target table pointer for label X.
mc_target_ptr_label:
        stx     mc_scan_label
        lda     #0
        sta     tmp1+1
        txa
        asl
        rol     tmp1+1
        clc
        adc     mc_scan_label
        sta     tmp1
        lda     tmp1+1
        adc     #0
        sta     tmp1+1
        clc
        lda     mc_target_base
        adc     tmp1
        sta     tmp2
        lda     mc_target_base+1
        adc     tmp1+1
        sta     tmp2+1
        rts

; Advance tmp1 over the IR item at that offset.
mc_next_item:
        clc
        lda     tmp1
        adc     #<__HEAP_RUN__
        sta     tmp3
        lda     tmp1+1
        adc     #>__HEAP_RUN__
        sta     tmp3+1
        ldy     #0
        lda     (tmp3),y
        cmp     #TOK_DATA
        beq     next_item_data
        cmp     #TOK_CSTRING
        beq     next_item_string
        tax
        lda     mc_tok_size,x
        clc
        adc     #1
        sta     tmp2
        lda     #0
        sta     tmp2+1
        jmp     next_item_add
next_item_data:
        ldy     #1
        lda     (tmp3),y
        sta     tmp2
        iny
        lda     (tmp3),y
        sta     tmp2+1
        cmp     #$FF
        bne     :+
        lda     tmp2
        cmp     #$FF
        bne     :+
        lda     #3
        sta     tmp2
        lda     #0
        sta     tmp2+1
        jmp     next_item_add
:       clc
        lda     tmp2
        adc     #3
        sta     tmp2
        lda     tmp2+1
        adc     #0
        sta     tmp2+1
        jmp     next_item_add
next_item_string:
        ldy     #1
        lda     (tmp3),y
        clc
        adc     #2
        sta     tmp2
        lda     #0
        sta     tmp2+1
next_item_add:
        clc
        lda     tmp1
        adc     tmp2
        sta     tmp1
        lda     tmp1+1
        adc     tmp2+1
        sta     tmp1+1
        rts

; Search labels for a code target at mc_scan_target.
; Returns carry set and A = label number when found.
mc_find_target:
        ldx     #0
find_target_loop:
        cpx     label_count
        beq     find_target_no
        jsr     mc_target_ptr_label
        ldy     #0
        lda     (tmp2),y
        cmp     mc_scan_target
        bne     find_target_next
        iny
        lda     (tmp2),y
        cmp     mc_scan_target+1
        bne     find_target_next
        iny
        lda     (tmp2),y
        cmp     #0
        bne     find_target_next
        txa
        sec
        rts
find_target_next:
        inx
        jmp     find_target_loop
find_target_no:
        clc
        rts

; Rebuild the offset-sorted label order list from defined targets.
mc_rebuild_label_order:
        lda     #0
        sta     mc_label_order_count
        ldx     #0
rebuild_order_loop:
        cpx     label_count
        beq     rebuild_order_done
        jsr     mc_target_ptr_label
        ldy     #2
        lda     (tmp2),y
        cmp     #$FE
        beq     rebuild_order_next
        ldy     mc_label_order_count
        txa
        pha
        lda     mc_label_order_base
        sta     tmp1
        lda     mc_label_order_base+1
        sta     tmp1+1
        pla
        sta     (tmp1),y
        inc     mc_label_order_count
rebuild_order_next:
        inx
        jmp     rebuild_order_loop
rebuild_order_done:
        ; The walker consumes targets in offset order, so keep the order
        ; list sorted after every rebuild.  Label numbers themselves stay
        ; unchanged.
        jmp     mc_sort_label_order
.export mc_rebuild_label_order

; Convert parser-patched absolute control-flow targets into local label
; numbers, appending targets as needed.
mc_add_local_labels:
        lda     #0
        sta     tmp1
        sta     tmp1+1
        sec
        lda     mc_ir_end
        sbc     #<__HEAP_RUN__
        sta     mc_scan_end
        lda     mc_ir_end+1
        sbc     #>__HEAP_RUN__
        sta     mc_scan_end+1
add_local_loop:
        lda     tmp1
        cmp     mc_scan_end
        lda     tmp1+1
        sbc     mc_scan_end+1
        bcc     :+
        jmp     add_local_done
:
        lda     tmp1
        sta     mc_scan_off
        lda     tmp1+1
        sta     mc_scan_off+1

        clc
        lda     tmp1
        adc     #<__HEAP_RUN__
        sta     tmp3
        lda     tmp1+1
        adc     #>__HEAP_RUN__
        sta     tmp3+1
        ldy     #0
        lda     (tmp3),y
        tax
        lda     mc_tok_label_offset,x
        cmp     #$FF
        bne     :+
        jmp     add_local_next
:

        ; patch offset = item offset + 1 + label operand offset
        sta     tmp2
        lda     #0
        sta     tmp2+1
        clc
        lda     tmp1
        adc     tmp2
        sta     mc_scan_patch
        lda     tmp1+1
        adc     tmp2+1
        sta     mc_scan_patch+1
        inc     mc_scan_patch
        bne     :+
        inc     mc_scan_patch+1
:
        clc
        lda     mc_scan_patch
        adc     #<__HEAP_RUN__
        sta     tmp3
        lda     mc_scan_patch+1
        adc     #>__HEAP_RUN__
        sta     tmp3+1
        ldy     #0
        lda     (tmp3),y
        sta     mc_scan_target
        iny
        lda     (tmp3),y
        sta     mc_scan_target+1
        bne     :+
        jmp     add_local_next
:
        ; absolute target address -> IR offset
        sec
        lda     mc_scan_target
        sbc     #<__HEAP_RUN__
        sta     mc_scan_target
        lda     mc_scan_target+1
        sbc     #>__HEAP_RUN__
        sta     mc_scan_target+1

        jsr     mc_find_target
        bcc     :+
        jmp     add_local_store
:
        lda     label_count
        cmp     mc_label_limit
        bcs     add_local_overflow
        tax
        jsr     mc_target_ptr_label
        ldy     #0
        lda     mc_scan_target
        sta     (tmp2),y
        iny
        lda     mc_scan_target+1
        sta     (tmp2),y
        iny
        lda     #0
        sta     (tmp2),y
        lda     label_count
        inc     label_count
add_local_store:
        ; A = label number; store at the operand patch.
        sta     mc_scan_label
        clc
        lda     mc_scan_patch
        adc     #<__HEAP_RUN__
        sta     tmp3
        lda     mc_scan_patch+1
        adc     #>__HEAP_RUN__
        sta     tmp3+1
        ldy     #0
        lda     mc_scan_label
        sta     (tmp3),y
        iny
        lda     #0
        sta     (tmp3),y

add_local_next:
        lda     mc_scan_off
        sta     tmp1
        lda     mc_scan_off+1
        sta     tmp1+1
        jsr     mc_next_item
        jmp     add_local_loop
add_local_done:
        jsr     mc_rebuild_label_order
        clc
        rts
add_local_overflow:
        sec
        rts
.export mc_add_local_labels


;----------------------------------------------------------------------
; mc_next_line: present the next source line to the parser.
;
; Returns carry clear with buf_ptr/end_ptr set to one line, or carry set
; at EOF.  The line buffer is compacted after the parser advances buf_ptr.
;----------------------------------------------------------------------
mc_next_line:
        lda     mc_have_line
        bne     :+
        jmp     mc_scan
:

        ; consumed = buf_ptr - mc_buf
        lda     buf_ptr
        sec
        sbc     #<mc_buf
        sta     tmp1
        lda     buf_ptr+1
        sbc     #>mc_buf
        sta     tmp1+1

        ; remaining = mc_len - consumed
        lda     mc_len
        sec
        sbc     tmp1
        sta     tmp2
        lda     mc_len+1
        sbc     tmp1+1
        sta     tmp2+1

        ; Move the unprocessed bytes to the front.  Copy forwards: the
        ; destination is below the source, so a forward copy cannot overwrite
        ; unread bytes.
        lda     tmp2
        sta     mc_len
        lda     tmp2+1
        sta     mc_len+1
        lda     tmp2
        ora     tmp2+1
        beq     mc_compacted
        lda     #<mc_buf
        clc
        adc     tmp1
        sta     move_source
        lda     #>mc_buf
        adc     tmp1+1
        sta     move_source+1
        lda     #<mc_buf
        sta     move_dest
        lda     #>mc_buf
        sta     move_dest+1

        lda     tmp2
        sta     tmp1
        lda     tmp2+1
        sta     tmp1+1
        ldy     #0
mc_copy_loop:
        lda     (move_source), y
        sta     (move_dest), y
        iny
        bne     :+
        inc     move_source+1
        inc     move_dest+1
:       lda     tmp1
        bne     :+
        dec     tmp1+1
:       dec     tmp1
        lda     tmp1
        ora     tmp1+1
        bne     mc_copy_loop
mc_compacted:
        lda     #0
        sta     mc_have_line

; Scan the buffered bytes for an end of line.  The parser uses X as its
; quoted-string state and relies on mc_next_line returning with X = 0.
mc_scan:
        ldx     #0
        lda     #<mc_buf
        sta     tmp1
        lda     #>mc_buf
        sta     tmp1+1
        lda     mc_len
        sta     tmp2
        lda     mc_len+1
        sta     tmp2+1
mc_scan_loop:
        lda     tmp2
        ora     tmp2+1
        beq     mc_no_line
        ldy     #0
        lda     (tmp1), y
        cmp     #$9B
        beq     mc_found
        inc     tmp1
        bne     :+
        inc     tmp1+1
:       lda     tmp2
        bne     :+
        dec     tmp2+1
:       dec     tmp2
        jmp     mc_scan_loop

mc_found:
        lda     tmp1
        clc
        adc     #1
        sta     end_ptr
        lda     tmp1+1
        adc     #0
        sta     end_ptr+1
        lda     #<mc_buf
        sta     buf_ptr
        lda     #>mc_buf
        sta     buf_ptr+1
        lda     #1
        sta     mc_have_line
        clc
        rts

mc_no_line:
        lda     mc_eof
        bne     mc_eof_line
        lda     mc_len+1
        bne     mc_long_line
        jmp     mc_read

mc_eof_line:
        ; A full final line cannot receive an EOL inside the buffer.
        lda     mc_len+1
        bne     mc_long_line
        lda     mc_len
        bne     mc_final_line
        ; parse_eof will advance laddr_buf through the table; keep its start.
        lda     laddr_buf
        sta     mc_laddr_start
        lda     laddr_buf+1
        sta     mc_laddr_start+1
        sec
        rts

mc_final_line:
        ; Append an EOL to the final unterminated line.
        lda     #<mc_buf
        clc
        adc     mc_len
        sta     tmp1
        lda     #>mc_buf
        adc     mc_len+1
        sta     tmp1+1
        ldy     #0
        lda     #$9B
        sta     (tmp1), y
        inc     mc_len
        bne     mc_found
        inc     mc_len+1
        jmp     mc_found

mc_long_line:
        ; No EOL in 256 bytes: hand the first 256 bytes to the parser, which
        ; reports the normal "line too long" error.
        lda     #<mc_buf
        sta     buf_ptr
        lda     #>mc_buf
        sta     buf_ptr+1
        lda     #<(mc_buf+256)
        sta     end_ptr
        lda     #>(mc_buf+256)
        sta     end_ptr+1
        lda     #1
        sta     mc_have_line
        clc
        rts

mc_read:
        ; CIO GETCHR on the selected input IOCB, length = 256 - mc_len.
        ldx     mc_input_iocb
        lda     #<mc_buf
        clc
        adc     mc_len
        sta     ICBAL,x
        lda     #>mc_buf
        adc     mc_len+1
        sta     ICBAH,x
        sec
        lda     #0
        sbc     mc_len
        sta     ICBLL,x
        lda     #1
        sbc     mc_len+1
        sta     ICBLH,x
        lda     #GETCHR
        sta     ICCOM,x
        jsr     CIOV

        ; Y is the CIO status: 1 = ok, 136 = EOF.  Any other status is an
        ; I/O error; partial data from an EOF read is still processed.
        cpy     #1
        beq     mc_read_status
        cpy     #136
        beq     mc_read_eof
        lda     #1
        sta     mc_io_error
        sta     mc_eof
        jmp     mc_scan
mc_read_eof:
        lda     #1
        sta     mc_eof
mc_read_status:
        ldx     mc_input_iocb
        lda     ICBLL,x
        ora     ICBLH,x
        bne     mc_read_got
        lda     #1
        sta     mc_eof
        jmp     mc_scan
mc_read_got:
        clc
        lda     mc_len
        adc     ICBLL,x
        sta     mc_len
        lda     mc_len+1
        adc     ICBLH,x
        sta     mc_len+1
        ; Preserve 256 as non-zero so it is not mistaken for an empty buffer.
        lda     mc_len
        ora     mc_len+1
        bne     :+
        lda     #1
        sta     mc_len+1
:       jmp     mc_scan

.ifdef MC_WRITE_XEX
; Temporary Phase 5 bring-up: compile the small supported token subset into a
; runnable XEX.  The runtime image is copied from the compiler at the same
; output addresses; the program code is expanded in the IR heap and loaded at
; mc_code_base.
;
; Supported IR: END, NUM, BYTE, 0, 1, INT_STR, PRINT_STR, BYTE_PUT.
; Other tokens are reported as unsupported.

mc_emit_code:
        sta     mc_emit_byte
        lda     mc_code_full
        bne     mc_emit_full_done
        ; Check mc_code_ptr >= mc_code_end before storing.
        lda     mc_code_ptr+1
        cmp     #>mc_code_end
        bcc     mc_emit_store
        bne     mc_emit_full
        lda     mc_code_ptr
        cmp     #<mc_code_end
        bcs     mc_emit_full
mc_emit_store:
        lda     mc_code_ptr
        sta     move_dest
        lda     mc_code_ptr+1
        sta     move_dest+1
        ldy     #0
        lda     mc_emit_byte
        sta     (move_dest),y
        inc     mc_code_ptr
        bne     :+
        inc     mc_code_ptr+1
:       rts
mc_emit_full:
        lda     #1
        sta     mc_gen_err
        sta     mc_code_full
        lda     #3
        sta     mc_err_kind
mc_emit_full_done:
        rts

; A = label number; tmp1 = address of its 2-byte code offset.
mc_label_code_ptr:
        sta     tmp3
        asl
        sta     tmp1
        lda     #0
        rol
        sta     tmp2
        clc
        lda     #<mc_label_code
        adc     tmp1
        sta     tmp1
        lda     #>mc_label_code
        adc     tmp2
        sta     tmp1+1
        rts

mc_code_operand:
        tay
        lda     mc_w_ptr
        sta     tmp1
        lda     mc_w_ptr+1
        sta     tmp1+1
        lda     (tmp1),y
        rts

; A = offset after mc_code_base.  Returns low in A and high in X.
mc_code_addr:
        clc
        adc     mc_code_base
        pha
        lda     mc_code_base+1
        adc     #0
        tax
        pla
        rts

; Emit a template.  A/X = address; the first byte is the data length and the
; following bytes are emitted in order.
; Emit a generated template.  A/X = template address.  The format is a
; sequence of literal runs and replacement items:
;   length (1..127), literal bytes
;   $80|replacement, operand offset
;   $80 = end
mc_emit_template:
        sta     move_source
        stx     move_source+1
mc_tpl_loop:
        jsr     mc_tpl_next_byte
        cmp     #$80
        beq     mc_tpl_done
        bcs     mc_tpl_repl
        tax
mc_tpl_literal:
        jsr     mc_tpl_next_byte
        jsr     mc_emit_code
        dex
        bne     mc_tpl_literal
        jmp     mc_tpl_loop
mc_tpl_repl:
        and     #$7F
        tax
        dex
        lda     mc_repl_tab_l,x
        sta     tmp1
        lda     mc_repl_tab_h,x
        sta     tmp1+1
        jsr     mc_tpl_next_byte
        sta     mc_repl_arg
        jsr     mc_tpl_call_repl
        jmp     mc_tpl_loop
mc_tpl_done:
        rts
mc_tpl_call_repl:
        jmp     (tmp1)
mc_tpl_next_byte:
        ldy     #0
        lda     (move_source),y
        inc     move_source
        bne     :+
        inc     move_source+1
:       rts

; Template replacement routines.  mc_repl_arg is the operand byte offset
; relative to the token byte.
mc_repl_byte:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jmp     mc_emit_code

mc_repl_lo:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jmp     mc_emit_code

mc_repl_hi:
        lda     mc_repl_arg
        clc
        adc     #1
        jsr     mc_code_operand
        jmp     mc_emit_code

mc_repl_word:
        ldx     mc_repl_arg
        txa
        jsr     mc_code_operand
        jsr     mc_emit_code
        inx
        txa
        jsr     mc_code_operand
        jmp     mc_emit_code

; Read the word operand at mc_repl_arg and relocate it if it points into DATA.
mc_repl_read_word:
        lda     mc_repl_arg
        jsr     mc_code_operand
        sta     tmp2
        lda     mc_repl_arg
        clc
        adc     #1
        jsr     mc_code_operand
        sta     tmp3
        jmp     mc_data_lookup_range

mc_repl_lo_reloc:
        jsr     mc_repl_read_word
        lda     tmp2
        jmp     mc_emit_code
mc_repl_hi_reloc:
        jsr     mc_repl_read_word
        lda     tmp3
        jmp     mc_emit_code
mc_repl_word_reloc:
        jsr     mc_repl_read_word
        lda     tmp2
        jsr     mc_emit_code
        lda     tmp3
        jmp     mc_emit_code

mc_repl_label:
        lda     mc_repl_arg
        jsr     mc_code_operand
        sta     mc_fix_label
        lda     mc_repl_arg
        clc
        adc     #1
        jsr     mc_code_operand
        bne     mc_repl_label_bad
        lda     mc_fix_label
        jmp     mc_add_fix
mc_repl_label_bad:
        lda     #1
        sta     mc_gen_err
        sta     mc_err_kind
        rts

mc_repl_var_lo:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     tmp1
        jmp     mc_emit_code
mc_repl_var_hi:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jsr     mc_var_addr
        jmp     mc_emit_var_hi
mc_repl_var_lo_p1:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jsr     mc_var_addr_p1
        lda     tmp1
        jmp     mc_emit_code
mc_repl_var_addr:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     tmp1
        jsr     mc_emit_code
        jmp     mc_emit_var_hi
mc_repl_var_addr_p1:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jsr     mc_var_addr_p1
        lda     tmp1
        jsr     mc_emit_code
        jmp     mc_emit_var_hi
mc_var_addr_p1:
        jsr     mc_var_addr
        inc     tmp1        ; the low byte is even, so it cannot wrap here
        rts

; Emit the high byte of a variable address and record its patch offset.
; The emitted byte is the page carry (0/1/2); finalization adds the heap page.
mc_emit_var_hi:
        lda     tmp2
        sta     mc_src_lo
        lda     mc_var_ref_ptr+1
        cmp     mc_ir_page
        bcs     mc_var_ref_overflow
        lda     mc_var_ref_ptr
        sta     tmp1
        lda     mc_var_ref_ptr+1
        sta     tmp1+1
        ldy     #0
        sec
        lda     mc_code_ptr
        sbc     #<bytecode_start
        sta     (tmp1),y
        iny
        lda     mc_code_ptr+1
        sbc     #>bytecode_start
        sta     (tmp1),y
        inc     mc_var_ref_ptr
        bne     :+
        inc     mc_var_ref_ptr+1
:       inc     mc_var_ref_ptr
        bne     :+
        inc     mc_var_ref_ptr+1
:       lda     mc_src_lo
        jmp     mc_emit_code
mc_var_ref_overflow:
        lda     #1
        sta     mc_gen_err
        lda     #3
        sta     mc_err_kind
        rts

; Extract DATA blocks into the generated data area and record source/dest
; offsets.  DATA tokens with length $FFFF are code markers and produce no
; bytes.
mc_extract_data:
        lda     #0
        sta     mc_data_len
        sta     mc_data_len+1
        sta     mc_data_map_count
        jsr     mc_walk_first
mc_data_scan:
        cmp     #IR_END
        bne     :+
        jmp     mc_data_scan_done
:       cmp     #IR_TOKEN
        beq     :+
        jmp     mc_data_scan_next
:       lda     mc_w_tok
        cmp     #TOK_DATA
        beq     :+
        jmp     mc_data_scan_next
:
        ; Length at mc_w_ptr+1/+2.
        lda     mc_w_ptr
        sta     tmp1
        lda     mc_w_ptr+1
        sta     tmp1+1
        ldy     #1
        lda     (tmp1),y
        sta     mc_data_copy_len
        iny
        lda     (tmp1),y
        sta     mc_data_copy_len+1
        cmp     #$FF
        bne     mc_data_real
        lda     mc_data_copy_len
        cmp     #$FF
        bne     :+
        jmp     mc_data_scan_next
:
mc_data_real:
        lda     mc_data_copy_len
        sta     mc_data_orig_len
        lda     mc_data_copy_len+1
        sta     mc_data_orig_len+1
        ; Bounds: data buffer is 2048 bytes.
        clc
        lda     mc_data_len
        adc     mc_data_copy_len
        lda     mc_data_len+1
        adc     mc_data_copy_len+1
        cmp     #$08
        bcc     mc_data_fits
        jmp     mc_data_overflow
mc_data_fits:
        lda     mc_data_map_count
        cmp     #64
        bcc     :+
        jmp     mc_data_overflow
:
        ; Record the absolute address of the data bytes.  NUM operands keep
        ; these addresses even when a later pass moves the IR block.
        clc
        lda     mc_w_ptr
        adc     #3
        sta     tmp2
        lda     mc_w_ptr+1
        adc     #0
        sta     tmp3
        ldx     mc_data_map_count
        lda     tmp2
        sta     mc_data_src_lo,x
        lda     tmp3
        sta     mc_data_src_hi,x
        lda     mc_data_len
        sta     mc_data_dst_lo,x
        lda     mc_data_len+1
        sta     mc_data_dst_hi,x
        lda     mc_data_copy_len
        sta     mc_data_len_lo,x
        lda     mc_data_copy_len+1
        sta     mc_data_len_hi,x
        inc     mc_data_map_count

        ; Source pointer = mc_w_ptr + 3.
        lda     mc_w_ptr
        sta     tmp3
        lda     mc_w_ptr+1
        sta     tmp3+1
        lda     tmp3
        clc
        adc     #3
        sta     move_source
        lda     tmp3+1
        adc     #0
        sta     move_source+1
        ; Destination pointer = mc_data_buf + mc_data_len.
        clc
        lda     #<mc_data_buf
        adc     mc_data_len
        sta     move_dest
        lda     #>mc_data_buf
        adc     mc_data_len+1
        sta     move_dest+1
        jsr     mc_copy_data
        clc
        lda     mc_data_len
        adc     mc_data_orig_len
        sta     mc_data_len
        lda     mc_data_len+1
        adc     mc_data_orig_len+1
        sta     mc_data_len+1
        jmp     mc_data_scan_next
mc_data_overflow:
        lda     #1
        sta     mc_gen_err
        lda     #3
        sta     mc_err_kind
        rts
mc_data_scan_next:
        jsr     mc_walk_next
        jmp     mc_data_scan
mc_data_scan_done:
        rts

; Copy mc_data_copy_len bytes from move_source to move_dest.  Y stays zero.
mc_copy_data:
        ldy     #0
mc_copy_data_loop:
        lda     mc_data_copy_len
        ora     mc_data_copy_len+1
        beq     mc_copy_data_done
        lda     (move_source),y
        sta     (move_dest),y
        inc     move_source
        bne     :+
        inc     move_source+1
:       inc     move_dest
        bne     :+
        inc     move_dest+1
:       lda     mc_data_copy_len
        bne     :+
        dec     mc_data_copy_len+1
:       dec     mc_data_copy_len
        jmp     mc_copy_data_loop
mc_copy_data_done:
        rts

; Copy mc_data_copy_len bytes from move_source to move_dest, backwards.
; Requires dest > source; used to move the IR and tables to high memory.
mc_move_up:
        clc
        lda     move_source
        adc     mc_data_copy_len
        sta     tmp1
        lda     move_source+1
        adc     mc_data_copy_len+1
        sta     tmp1+1
        clc
        lda     move_dest
        adc     mc_data_copy_len
        sta     tmp2
        lda     move_dest+1
        adc     mc_data_copy_len+1
        sta     tmp2+1
        lda     tmp1
        bne     :+
        dec     tmp1+1
:       dec     tmp1
        lda     tmp2
        bne     :+
        dec     tmp2+1
:       dec     tmp2
        ldy     #0
mc_move_up_loop:
        lda     (tmp1),y
        sta     (tmp2),y
        lda     tmp1
        bne     :+
        dec     tmp1+1
:       dec     tmp1
        lda     tmp2
        bne     :+
        dec     tmp2+1
:       dec     tmp2
        lda     mc_data_copy_len
        bne     :+
        dec     mc_data_copy_len+1
:       dec     mc_data_copy_len
        lda     mc_data_copy_len
        ora     mc_data_copy_len+1
        bne     mc_move_up_loop
        rts

; Copy CSTRING data in IR order after the DATA blocks.  Code generation sees
; the same order and advances mc_str_addr by one length byte plus characters.
mc_extract_cstrings:
        lda     mc_data_len
        sta     mc_str_addr
        lda     mc_data_len+1
        sta     mc_str_addr+1
        jsr     mc_walk_first
mc_cstr_scan:
        cmp     #IR_END
        bne     :+
        jmp     mc_cstr_scan_done
:       cmp     #IR_TOKEN
        bne     mc_cstr_scan_next
        lda     mc_w_tok
        cmp     #TOK_CSTRING
        bne     mc_cstr_scan_next
        ; Copy [length][bytes] from the IR to the data buffer.
        lda     mc_w_ptr
        sta     tmp1
        lda     mc_w_ptr+1
        sta     tmp1+1
        ldy     #1
        lda     (tmp1),y
        sta     mc_data_orig_len
        lda     #0
        sta     mc_data_orig_len+1
        inc     mc_data_orig_len
        bne     :+
        inc     mc_data_orig_len+1
:
        ; Bounds: data buffer is 2048 bytes.
        clc
        lda     mc_data_len
        adc     mc_data_orig_len
        lda     mc_data_len+1
        adc     mc_data_orig_len+1
        cmp     #$08
        bcs     mc_cstr_overflow

        lda     mc_w_ptr
        clc
        adc     #1
        sta     move_source
        lda     mc_w_ptr+1
        adc     #0
        sta     move_source+1
        clc
        lda     #<mc_data_buf
        adc     mc_data_len
        sta     move_dest
        lda     #>mc_data_buf
        adc     mc_data_len+1
        sta     move_dest+1
        lda     mc_data_orig_len
        sta     mc_data_copy_len
        lda     mc_data_orig_len+1
        sta     mc_data_copy_len+1
        jsr     mc_copy_data

        clc
        lda     mc_data_len
        adc     mc_data_orig_len
        sta     mc_data_len
        lda     mc_data_len+1
        adc     mc_data_orig_len+1
        sta     mc_data_len+1
mc_cstr_scan_next:
        jsr     mc_walk_next
        jmp     mc_cstr_scan
mc_cstr_overflow:
        lda     #1
        sta     mc_gen_err
        lda     #3
        sta     mc_err_kind
mc_cstr_scan_done:
        rts

; Relocate tmp2/tmp3 if they refer to a DATA block.  Raw DATA bytes use the
; exact-label entry point: arbitrary bytes inside a block must not be mistaken
; for pointers.  Generated code uses the range entry point because expressions
; such as ADR(array)+2 legitimately produce interior addresses.
mc_data_lookup:
        ldy     #0
        jmp     mc_data_lookup_common
mc_data_lookup_range:
        ldy     #1
mc_data_lookup_common:
        lda     mc_data_map_count
        beq     mc_data_lookup_ret
        ldx     #0
mc_data_lookup_loop:
        cpx     mc_data_map_count
        beq     mc_data_lookup_ret
        lda     tmp2
        cmp     mc_data_src_lo,x
        bne     mc_data_lookup_range_check
        lda     tmp3
        cmp     mc_data_src_hi,x
        beq     mc_data_lookup_exact
mc_data_lookup_range_check:
        tya
        beq     mc_data_lookup_next
        ; Subtract the block start; carry is clear for candidates below it.
        sec
        lda     tmp2
        sbc     mc_data_src_lo,x
        sta     mc_data_copy_len
        lda     tmp3
        sbc     mc_data_src_hi,x
        sta     mc_data_orig_len
        bcc     mc_data_lookup_next
        ; Delta must be below the block length.
        lda     mc_data_copy_len
        cmp     mc_data_len_lo,x
        lda     mc_data_orig_len
        sbc     mc_data_len_hi,x
        bcs     mc_data_lookup_next
        jmp     mc_data_lookup_reloc
mc_data_lookup_exact:
        lda     #0
        sta     mc_data_copy_len
        sta     mc_data_orig_len
mc_data_lookup_reloc:
        clc
        lda     mc_data_dst_lo,x
        adc     mc_data_copy_len
        sta     tmp2
        lda     mc_data_dst_hi,x
        adc     mc_data_orig_len
        sta     tmp3
        clc
        lda     tmp2
        adc     #<bytecode_start
        sta     tmp2
        lda     tmp3
        adc     #>bytecode_start
        sta     tmp3
        rts
mc_data_lookup_next:
        inx
        jmp     mc_data_lookup_loop
mc_data_lookup_ret:
        rts

; The parser leaves defined DATA-label addresses as IR offsets.  CSTRING
; bytes and string offsets are already final, but a DATA list can contain a
; label address (for example "data a() b. = 1, arr1").  Scan the extracted
; data for such 16-bit values and move any that point into a DATA block to
; the final $3800-based address.
mc_reloc_data:
        lda     #0
        sta     mc_reloc_idx
        sta     mc_reloc_idx+1
mc_reloc_loop:
        ; Stop when idx+1 is past the end of the data.
        lda     mc_reloc_idx
        clc
        adc     #1
        sta     tmp2
        lda     mc_reloc_idx+1
        adc     #0
        sta     tmp3
        lda     tmp3
        cmp     mc_data_len+1
        bcc     mc_reloc_read
        bne     mc_reloc_done
        lda     tmp2
        cmp     mc_data_len
        bcs     mc_reloc_done

mc_reloc_read:
        clc
        lda     #<mc_data_buf
        adc     mc_reloc_idx
        sta     tmp1
        lda     #>mc_data_buf
        adc     mc_reloc_idx+1
        sta     tmp1+1
        ldy     #0
        lda     (tmp1), y
        sta     tmp2
        iny
        lda     (tmp1), y
        sta     tmp3
        jsr     mc_data_lookup
        ldy     #0
        lda     (tmp1), y
        cmp     tmp2
        bne     mc_reloc_store
        iny
        lda     (tmp1), y
        cmp     tmp3
        beq     mc_reloc_next

mc_reloc_store:
        ldy     #0
        lda     tmp2
        sta     (tmp1), y
        iny
        lda     tmp3
        sta     (tmp1), y
        clc
        lda     mc_reloc_idx
        adc     #2
        sta     mc_reloc_idx
        bcc     mc_reloc_loop
        inc     mc_reloc_idx+1
        jmp     mc_reloc_loop

mc_reloc_next:
        inc     mc_reloc_idx
        bne     mc_reloc_loop
        inc     mc_reloc_idx+1
        jmp     mc_reloc_loop
mc_reloc_done:
        rts

mc_gen_code:
        lda     #<bytecode_start
        sta     mc_code_ptr
        lda     #>bytecode_start
        sta     mc_code_ptr+1
        lda     #0
        sta     mc_gen_err
        sta     mc_code_full
        sta     mc_err_kind
        sta     mc_fix_count
        sta     mc_fix_count+1
        lda     #<MC_VARREFS
        sta     mc_var_ref_ptr
        lda     #>MC_VARREFS
        sta     mc_var_ref_ptr+1
        ; Preamble: JMP main, USR trampoline JMP (usr_ret), a 2-byte
        ; continuation cell at +6, and a 2-byte USR vector at +8.  Main
        ; code starts at +10.
        lda     #$4C
        jsr     mc_emit_code
        lda     #10
        jsr     mc_code_addr
        jsr     mc_emit_code
        txa
        jsr     mc_emit_code
        lda     #$6C
        jsr     mc_emit_code
        lda     #6
        jsr     mc_code_addr
        jsr     mc_emit_code
        txa
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        jsr     mc_gen_init_labels
        jsr     mc_walk_first
mc_gen_loop:
        cmp     #IR_END
        bne     :+
        jmp     mc_gen_done
:       cmp     #IR_TOKEN
        beq     mc_gen_token
        cmp     #IR_LABEL
        bne     :+
        jmp     mc_gen_label
:       jsr     mc_walk_next
        jmp     mc_gen_loop
mc_gen_token:
        ldx     mc_w_tok
        lda     mc_tok_tab_l,x
        ora     mc_tok_tab_h,x
        beq     mc_gen_bad_token
        cpx     #TOK_CSTRING
        beq     mc_gen_action
        cpx     #TOK_USR_ADDR
        beq     mc_gen_action
        cpx     #TOK_USR_CALL
        beq     mc_gen_action
.ifdef FASTBASIC_FP
        cpx     #TOK_FLOAT
        beq     mc_gen_action
.endif
        ; Template: A/X = table entry.
        lda     mc_tok_tab_l,x
        sta     tmp1
        lda     mc_tok_tab_h,x
        sta     tmp1+1
        lda     tmp1
        ldx     tmp1+1
        jsr     mc_emit_template
        jmp     mc_gen_next
mc_gen_action:
        lda     mc_tok_tab_l,x
        sta     tmp1
        lda     mc_tok_tab_h,x
        sta     tmp1+1
        jmp     (tmp1)
mc_gen_bad_token:
        lda     #1
        sta     mc_err_kind
        sta     mc_gen_err
        rts
mc_gen_usr_addr:
        lda     #$8D
        jsr     mc_emit_code
        lda     #8
        jsr     mc_code_addr
        jsr     mc_emit_code
        txa
        jsr     mc_emit_code
        lda     #$8E
        jsr     mc_emit_code
        lda     #9
        jsr     mc_code_addr
        jsr     mc_emit_code
        txa
        jsr     mc_emit_code
        lda     #$A9
        jsr     mc_emit_code
        lda     #2
        jsr     mc_code_addr
        txa
        jsr     mc_emit_code
        lda     #$48
        jsr     mc_emit_code
        lda     #$A9
        jsr     mc_emit_code
        lda     #2
        jsr     mc_code_addr
        jsr     mc_emit_code
        lda     #$48
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_usr_call:
        ; Continuation is 13 bytes after the staging end, loaded at code_base.
        clc
        lda     mc_code_ptr
        adc     #13
        sta     mc_src_lo
        lda     mc_code_ptr+1
        adc     #0
        sta     mc_src_hi
        clc
        lda     mc_src_lo
        adc     mc_data_len
        sta     mc_src_lo
        lda     mc_src_hi
        adc     mc_data_len+1
        sta     mc_src_hi
        lda     #$A9
        jsr     mc_emit_code
        lda     mc_src_lo
        jsr     mc_emit_code
        lda     #$8D
        jsr     mc_emit_code
        lda     #6
        jsr     mc_code_addr
        jsr     mc_emit_code
        txa
        jsr     mc_emit_code
        lda     #$A9
        jsr     mc_emit_code
        lda     mc_src_hi
        jsr     mc_emit_code
        lda     #$8D
        jsr     mc_emit_code
        lda     #7
        jsr     mc_code_addr
        jsr     mc_emit_code
        txa
        jsr     mc_emit_code
        lda     #$6C
        jsr     mc_emit_code
        lda     #8
        jsr     mc_code_addr
        jsr     mc_emit_code
        txa
        jsr     mc_emit_code
        jmp     mc_gen_next
.ifdef FASTBASIC_FP
mc_gen_float:
        ; JSR mc_fp_const followed by the six encoded FP bytes in the IR.
        lda     #$20
        jsr     mc_emit_code
        lda     #<mc_fp_const
        jsr     mc_emit_code
        lda     #>mc_fp_const
        jsr     mc_emit_code
        ldx     #1
mc_gen_float_loop:
        txa
        tay
        jsr     mc_code_operand
        jsr     mc_emit_code
        inx
        cpx     #7
        bne     mc_gen_float_loop
        jmp     mc_gen_next
.endif
mc_var_addr:
        asl
        sta     tmp1
        lda     #0
        rol     a
        sta     tmp2
        rts

; Emit an absolute opcode at tmp1/tmp2 + offset A.
mc_add_fix:
        sta     mc_fix_label
        lda     mc_fix_count+1
        bne     mc_fix_overflow
        ; tmp1 = mc_fix_list + count * 3
        lda     mc_fix_count
        sta     tmp1
        lda     mc_fix_count+1
        sta     tmp1+1
        asl     tmp1
        rol     tmp1+1
        clc
        lda     tmp1
        adc     mc_fix_count
        sta     tmp1
        lda     tmp1+1
        adc     mc_fix_count+1
        sta     tmp1+1
        clc
        lda     #<mc_fix_list
        adc     tmp1
        sta     tmp1
        lda     #>mc_fix_list
        adc     tmp1+1
        sta     tmp1+1
        ; Store the patch offset relative to bytecode_start.
        sec
        lda     mc_code_ptr
        sbc     #<bytecode_start
        ldy     #0
        sta     (tmp1),y
        iny
        lda     mc_code_ptr+1
        sbc     #>bytecode_start
        sta     (tmp1),y
        iny
        lda     mc_fix_label
        sta     (tmp1),y
        inc     mc_fix_count
        bne     :+
        inc     mc_fix_count+1
:       lda     #0
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        rts
mc_fix_overflow:
        lda     #1
        sta     mc_gen_err
        lda     #5
        sta     mc_err_kind
        rts

mc_gen_init_labels:
        ldx     #0
        lda     #$FF
mc_gen_init_loop:
        cpx     label_count
        beq     mc_gen_init_done
        txa
        jsr     mc_label_code_ptr
        ldy     #0
        lda     #$FF
        sta     (tmp1),y
        iny
        sta     (tmp1),y
        inx
        jmp     mc_gen_init_loop
mc_gen_init_done:
        rts

mc_gen_label:
        lda     mc_w_label
        jsr     mc_label_code_ptr
        sec
        lda     mc_code_ptr
        sbc     #<bytecode_start
        ldy     #0
        sta     (tmp1),y
        iny
        lda     mc_code_ptr+1
        sbc     #>bytecode_start
        sta     (tmp1),y
        jmp     mc_gen_next

mc_gen_resolve:
        lda     #<mc_fix_list
        sta     move_source
        lda     #>mc_fix_list
        sta     move_source+1
mc_gen_res_loop:
        lda     mc_fix_count
        ora     mc_fix_count+1
        beq     mc_gen_res_done
        ldy     #0
        lda     (move_source),y
        sta     mc_fix_off
        iny
        lda     (move_source),y
        sta     mc_fix_off+1
        iny
        lda     (move_source),y
        jsr     mc_label_code_ptr
        ldy     #1
        lda     (tmp1),y
        cmp     #$FF
        bne     :+
        dey
        lda     (tmp1),y
        cmp     #$FF
        beq     mc_gen_res_bad
        iny
:       clc
        ldy     #0
        lda     (tmp1),y
        adc     mc_code_base
        sta     tmp2
        iny
        lda     (tmp1),y
        adc     mc_code_base+1
        sta     tmp3
        ; Patch address = staging base + fix offset.
        clc
        lda     mc_fix_off
        adc     #<bytecode_start
        sta     move_dest
        lda     mc_fix_off+1
        adc     #>bytecode_start
        sta     move_dest+1
        ldy     #0
        lda     tmp2
        sta     (move_dest),y
        iny
        lda     tmp3
        sta     (move_dest),y
        ; Advance the fix-list pointer by one three-byte entry.
        inc     move_source
        bne     :+
        inc     move_source+1
:       inc     move_source
        bne     :+
        inc     move_source+1
:       inc     move_source
        bne     :+
        inc     move_source+1
:
        lda     mc_fix_count
        bne     :+
        dec     mc_fix_count+1
:       dec     mc_fix_count
        jmp     mc_gen_res_loop
mc_gen_res_bad:
        lda     #1
        sta     mc_gen_err
        sta     mc_err_kind
mc_gen_res_done:
        rts

mc_gen_cstring:
        ; Address of the pre-extracted string: bytecode_start + mc_str_addr.
        clc
        lda     #<bytecode_start
        adc     mc_str_addr
        sta     tmp1
        lda     #>bytecode_start
        adc     mc_str_addr+1
        sta     tmp2

        lda     #$A9
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code

        ; Advance by one length byte plus the characters.
        ldy     #1
        lda     (mc_w_ptr),y
        clc
        adc     #1
        adc     mc_str_addr
        sta     mc_str_addr
        bcc     :+
        inc     mc_str_addr+1
:       jmp     mc_gen_next
mc_gen_next:
        lda     mc_gen_err
        bne     :+
        jsr     mc_walk_next
        jmp     mc_gen_loop
:       jmp     mc_gen_done
mc_gen_done:
        lda     mc_gen_err
        bne     :+
        jsr     mc_gen_resolve
:       rts

; Move the IR and retained tables to a page-aligned top of RAM.  Generated
; code then expands from __HEAP_RUN__ up to the moved IR page.
mc_move_ir_to_top:
        lda     mc_tables_end
        sta     mc_data_copy_len
        sec
        lda     mc_tables_end+1
        sbc     #>__HEAP_RUN__
        sta     mc_data_copy_len+1
        sec
        lda     MEMTOP
        sbc     mc_data_copy_len
        lda     MEMTOP+1
        sbc     mc_data_copy_len+1
        sta     mc_ir_page
        bcc     mc_ir_no_room
        cmp     #>__HEAP_RUN__
        bcc     mc_ir_no_room
        beq     mc_ir_no_room

        lda     #<__HEAP_RUN__
        sta     move_source
        lda     #>__HEAP_RUN__
        sta     move_source+1
        lda     #0
        sta     move_dest
        lda     mc_ir_page
        sta     move_dest+1
        jsr     mc_move_up

        lda     mc_ir_page
        sec
        sbc     #>__HEAP_RUN__
        sta     tmp1
        clc
        lda     mc_ir_end+1
        adc     tmp1
        sta     mc_ir_end+1
        ; mc_target_base aliases mc_ir_end, so it is adjusted above.
        clc
        lda     mc_ref_base+1
        adc     tmp1
        sta     mc_ref_base+1
        clc
        lda     mc_label_order_base+1
        adc     tmp1
        sta     mc_label_order_base+1
        clc
        lda     mc_tables_end+1
        adc     tmp1
        sta     mc_tables_end+1
        clc
        rts
mc_ir_no_room:
        sec
        rts

; Compute the page-aligned heap after CODE and patch variable high bytes.
mc_finish_layout:
        ; code_end = mc_code_ptr + mc_data_len.
        clc
        lda     mc_code_ptr
        adc     mc_data_len
        sta     tmp1
        lda     mc_code_ptr+1
        adc     mc_data_len+1
        sta     tmp2
        lda     tmp2
        sta     mc_heap_page
        lda     tmp1
        beq     :+
        inc     mc_heap_page
:
        lda     #<MC_VARREFS
        sta     move_source
        lda     #>MC_VARREFS
        sta     move_source+1
mc_patch_var_loop:
        lda     move_source
        cmp     mc_var_ref_ptr
        bne     :+
        lda     move_source+1
        cmp     mc_var_ref_ptr+1
        beq     mc_patch_var_done
:
        ldy     #0
        lda     (move_source),y
        sta     tmp1
        iny
        lda     (move_source),y
        sta     tmp1+1
        clc
        lda     tmp1
        adc     #<bytecode_start
        sta     tmp1
        lda     tmp1+1
        adc     #>bytecode_start
        sta     tmp1+1
        ldy     #0
        lda     (tmp1),y
        clc
        adc     mc_heap_page
        sta     (tmp1),y
        inc     move_source
        bne     :+
        inc     move_source+1
:       inc     move_source
        bne     mc_patch_var_loop
        inc     move_source+1
        jmp     mc_patch_var_loop
mc_patch_var_done:
        rts

; Write the runtime chunk and the generated code chunk.
mc_write_xex:
        .assert __RUNTIME_LOAD__ = $2000, error, "MC runtime must start at $2000"
        .assert __RUNTIME_SIZE__ < bytecode_start - __RUNTIME_LOAD__, error, "MC runtime overlaps code"
        lda     mc_gen_err
        bne     :+
        jmp     xex_write_start
:
        lda     mc_err_kind
        cmp     #1
        beq     xex_error_internal
        cmp     #5
        beq     xex_error_fixfull
        lda     #<xex_too_large
        ldx     #>xex_too_large
        jmp     xex_error_msg
xex_error_internal:
        lda     #<xex_internal
        ldx     #>xex_internal
        jmp     xex_error_msg
xex_error_fixfull:
        lda     #<xex_fix_full
        ldx     #>xex_fix_full
xex_error_msg:
        jsr     EXE_PRINT_STR
        rts

; AX -> four-byte start/end address pair.
xex_write_header:
        sta     tmp1
        stx     tmp1+1
        ldy     #0
:       lda     (tmp1),y
        jsr     putc
        iny
        cpy     #4
        bne     :-
        rts

; Apply the output-only runtime values once, before the main chunk is copied.
; The patched routines are not used again by the compiler after codegen.
xex_patch_runtime:
        .assert (>MC_PMGBASE) = (>MC_PMGMODE), error, "P/M page differs"
        lda     mc_heap_page
        sta     compiled_var_page
        lda     var_count
        sta     compiled_num_vars
        lda     #<MC_PMGBASE
        sta     pmgbase_addr_lo
        lda     #<MC_PMGMODE
        sta     pmgmode_addr_lo
        lda     #>MC_PMGBASE
        sta     pmgbase_addr_hi
        sta     pmgmode_addr_hi
        lda     mc_code_base
        sta     compiled_code_lo
        sta     compiled_entry_lo
        lda     mc_code_base+1
        sta     compiled_code_hi
        sta     compiled_entry_hi
        rts

xex_write_start:
.ifdef MC_FILE_IO
        jsr     mc_open_output
.endif
        jsr     xex_patch_runtime

        ; Only the first chunk needs the $FFFF separator.  The main chunk is
        ; first because the loader uses the first load address as run address.
        lda     #$FF
        jsr     putc
        lda     #$FF
        jsr     putc

        ; Main chunk: runtime, DATA at bytecode_start, CODE at mc_code_base.
        ; The end is (mc_code_ptr + mc_data_len) - 1.
        clc
        lda     mc_code_ptr
        adc     mc_data_len
        sta     xex_main_header+2
        lda     mc_code_ptr+1
        adc     mc_data_len+1
        sta     xex_main_header+3
        lda     xex_main_header+2
        bne     :+
        dec     xex_main_header+3
:       dec     xex_main_header+2
        lda     #<xex_main_header
        ldx     #>xex_main_header
        jsr     xex_write_header

        ; Runtime image up to the staging base.
        lda     #<__RUNTIME_LOAD__
        sta     move_source
        lda     #>__RUNTIME_LOAD__
        sta     move_source+1
        sec
        lda     #<bytecode_start
        sbc     #<__RUNTIME_LOAD__
        sta     mc_xex_left
        lda     #>bytecode_start
        sbc     #>__RUNTIME_LOAD__
        sta     mc_xex_left+1
        jsr     xex_write_bytes

        ; DATA bytes, if any.
        lda     mc_data_len
        ora     mc_data_len+1
        beq     xex_code_chunk
        lda     #<mc_data_buf
        sta     move_source
        lda     #>mc_data_buf
        sta     move_source+1
        lda     mc_data_len
        sta     mc_xex_left
        lda     mc_data_len+1
        sta     mc_xex_left+1
        jsr     xex_write_bytes

        ; Staged generated code.
xex_code_chunk:
        lda     #<bytecode_start
        sta     move_source
        lda     #>bytecode_start
        sta     move_source+1
        sec
        lda     mc_code_ptr
        sbc     #<bytecode_start
        sta     mc_xex_left
        lda     mc_code_ptr+1
        sbc     #>bytecode_start
        sta     mc_xex_left+1
        jsr     xex_write_bytes

        ; Interpreter chunk at $0080.
        lda     #<xex_interp_header
        ldx     #>xex_interp_header
        jsr     xex_write_header
        ldy     #0
xex_interp_loop:
        lda     __INTERP_RUN__,y
        jsr     putc
        iny
        cpy     #<__INTERP_SIZE__
        bne     xex_interp_loop

xex_done:
.ifdef MC_FILE_IO
        jsr     mc_close_output
.endif
        rts

; Copy mc_xex_left bytes from move_source.  Y stays zero; putc preserves Y.
xex_write_bytes:
        ldy     #0
xex_bytes_loop:
        lda     (move_source),y
        jsr     putc
        inc     move_source
        bne     :+
        inc     move_source+1
:       lda     mc_xex_left
        bne     :+
        dec     mc_xex_left+1
:       dec     mc_xex_left
        lda     mc_xex_left
        ora     mc_xex_left+1
        bne     xex_bytes_loop
        rts

; Code-generation error messages in runtime counted-string format.
xex_internal:  .byte 15, "internal error", $9B
xex_too_large: .byte 18, "program too large", $9B
xex_fix_full:  .byte 23, "too many branch fixups", $9B

; Main and interpreter chunk headers.  DATA is part of the main chunk.
xex_main_header:   .word __RUNTIME_LOAD__, 0
xex_interp_header: .word __INTERP_RUN__, __INTERP_RUN__ + __INTERP_SIZE__ - 1
.endif


; The compiler's IR/variable heap.  The parser grows it up to MEMTOP; the
; one reserved byte only defines __HEAP_RUN__/__HEAP_SIZE__ for the linker.
        .segment "BYTECODE"
        .byte   0

        .segment "HEAP"
        .res    1

; vi:syntax=asm_ca65
