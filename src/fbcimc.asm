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
; Reads BASIC source from IOCB #0 through a 256-byte buffer, feeds the
; existing parser one line at a time, and exits.  No XEX writer yet.

        .export         mc_next_line, mc_compiler_start
        .export         mc_ir_end, mc_target_base, mc_ref_base
        .export         mc_ref_count, mc_ref_limit, mc_tables_end
        .export         mc_label_order_base, mc_label_order_count
        .import         parser_start, parser_alloc_init
        .import         putc, EXE_END
        .import         __HEAP_RUN__
        .importzp       buf_ptr, end_ptr, saved_cpu_stack
        .importzp       opos, var_count, label_count, linenum, bpos, bmax, prog_ptr
        .importzp       var_buf, var_ptr, label_buf, laddr_buf, mem_end, reloc_addr
        .importzp       TOK_DATA, TOK_CSTRING
        .import         mc_sort_label_order
.ifdef MC_WRITE_XEX
        .import         bytecode_start
        .import         start, compiled_var_page, compiled_num_vars, var_page
        .import         __RUNTIME_LOAD__, __RUNTIME_SIZE__
        .import         __INTERP_RUN__, __INTERP_SIZE__
        .import         __CODE_RUN__, __CODE_SIZE__
        .import         __MCTOK_RUN__
        .import         __MCTPL_RUN__, __MCTPL_SIZE__
        .import         __MCGEN_RUN__, __MCGEN_SIZE__
        .import         __BSS_RUN__, __BSS_SIZE__

MC_CODE_MAX = $3800 - bytecode_start
mc_code_end = bytecode_start + MC_CODE_MAX
MC_CODESTATE = $3800
mc_label_code = MC_CODESTATE
mc_fix_list = mc_label_code + 512
MC_PMGBASE  = $A03D
MC_PMGMODE  = MC_PMGBASE + 1
; Preserve the established generated-runtime bytes while compiler BSS/HEAP move.
MC_VAR_PAGE = $A100

.assert bytecode_start = __CODE_RUN__, lderror, "bytecode_start must start CODE"
.assert __CODE_SIZE__ >= MC_CODE_MAX, lderror, "CODE staging area too small"
.assert __CODE_RUN__ + __CODE_SIZE__ = __MCTOK_RUN__, lderror, "MCTOK must follow CODE"
.assert __MCTPL_RUN__ + __MCTPL_SIZE__ = __MCGEN_RUN__, lderror, "MCGEN must follow MCTPL"
.assert __MCGEN_RUN__ + __MCGEN_SIZE__ = __BSS_RUN__, lderror, "BSS must follow MCGEN"
.assert __HEAP_RUN__ >= __BSS_RUN__ + __BSS_SIZE__, lderror, "HEAP overlaps BSS"
.assert bytecode_start < $3800, lderror, "MC runtime leaves no output-code space"
.assert MC_CODE_MAX >= 10, lderror, "MC output space is smaller than the preamble"
.assert mc_label_code >= bytecode_start + MC_CODE_MAX, lderror, "code state overlaps output"
.assert mc_fix_list + 768 <= __CODE_RUN__ + __CODE_SIZE__, lderror, "code state exceeds CODE"
        .import         EXE_INT_STR, EXE_PRINT_STR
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
        .import         mc_remove_proc_call_args, mc_for_rewrite
.ifdef MC_DUMP_IR
        .import         mc_walk_first, mc_walk_next
        .importzp       mc_w_tok, mc_w_label, mc_w_ptr
        .include        "mc-walker.inc"
.endif
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest
.ifdef MC_LABEL_DEBUG
        .import         mc_walk_first, mc_walk_next
        .importzp       mc_w_tok, mc_w_label
        .import         mc_m_rule
        .include        "mc-walker.inc"
.endif

        .include        "atari.inc"

.ifdef MC_DUMP_FULL
MC_RUN_PASSES = 1
.else
.ifndef MC_DUMP_IR
MC_RUN_PASSES = 1
.endif
.endif

        .segment "BSS"
mc_buf:         .res    256
mc_len:         .res    2
mc_have_line:   .res    1
mc_eof:         .res    1
mc_io_error:    .res    1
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
mc_dump_i:      .res    1
mc_dump_size:   .res    1
mc_dump_lab:    .res    1
.ifdef MC_WRITE_XEX
mc_xex_left:    .res    2
mc_code_ptr:    .res    2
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
mc_str_addr:    .res    2
mc_str_len:     .res    1
mc_str_idx:     .res    1
mc_fix_count:   .res    2
mc_fix_label:   .res    1
mc_fix_off:     .res    2
mc_repl_arg:    .res    1
mc_emit_byte:   .res    1
mc_code_full:   .res    1
mc_err_kind:    .res    1
mc_err_tok:     .res    1
mc_err_lo:      .res    1
mc_err_hi:      .res    1
mc_src_lo:      .res    1
mc_src_hi:      .res    1
.endif

        .segment "MCGEN"
; Entry point from the MC runtime startup.  The runtime has already opened
; IOCB #0 (it closes channels 7..1 only) and cleared the zero page state.
mc_compiler_start:
        ; Keep the DOS return stack; parser_start overwrites saved_cpu_stack.
        lda     saved_cpu_stack
        pha

        lda     #0
        sta     mc_len
        sta     mc_len+1
        sta     mc_have_line
        sta     mc_eof
        sta     mc_io_error

        ; The linker addresses the IR at __HEAP_RUN__, so labels are stored
        ; relative to that base.  The command-line compiler uses reloc_addr;
        ; the MC compiler keeps it zero.
        sta     reloc_addr
        sta     reloc_addr+1

        ; Parser memory starts at the page-aligned HEAP segment.
        lda     #<__HEAP_RUN__
        ldy     #>__HEAP_RUN__
        jsr     parser_alloc_init

        jsr     parser_start
        bcc     :+
        jmp     mc_error
:       lda     mc_io_error
        beq     :+
        jmp     mc_io_error_msg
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
        ; blocks.  CSTRING data is not extracted here; it stays in the IR for
        ; the peephole and is copied by the code generator.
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
        ; The Atari PROC argument cleanup still mis-handles nested calls;
        ; keep the PUSH/POP pairs for now.  The code generator supports
        ; them and the host-confirmed outputs are correct.
        ; jsr   mc_remove_proc_call_args
.endif
        jsr     mc_rebuild_refs
        bcc     :+
        jmp     mc_nomem
:       jsr     mc_remove_unused_labels

.ifdef MC_WRITE_XEX
        jsr     mc_gen_code
        jsr     mc_write_xex
        jmp     mc_exit
.endif

.ifdef MC_DUMP_IR
        jsr     mc_dump_items
        jmp     mc_exit
.endif

.ifdef MC_LABEL_DEBUG
        jsr     mc_dump_layout
        jsr     mc_dump_tables
        jsr     mc_dump_ir
        jsr     mc_dump_walk
.endif

        ; Success: report the parser state for the conformance harness.
        lda     #<ok_msg
        ldy     #>ok_msg
        jsr     print_str
        lda     opos
        jsr     print_hex8
        lda     #<ok_ir
        ldy     #>ok_ir
        jsr     print_str
        lda     mc_ir_end
        sec
        sbc     #<__HEAP_RUN__
        sta     tmp1
        lda     mc_ir_end+1
        sbc     #>__HEAP_RUN__
        sta     tmp2
        lda     tmp1
        ldx     tmp2
        jsr     print_hex16
        lda     #<ok_vars
        ldy     #>ok_vars
        jsr     print_str
        lda     var_count
        jsr     print_hex8
        lda     #<ok_labels
        ldy     #>ok_labels
        jsr     print_str
        lda     label_count
        jsr     print_hex8
        lda     #<ok_glabels
        ldy     #>ok_glabels
        jsr     print_str
        lda     mc_global_labels
        jsr     print_hex8
        lda     #<ok_refs
        ldy     #>ok_refs
        jsr     print_str
        lda     mc_ref_count
        ldx     mc_ref_count+1
        jsr     print_hex16
        lda     #$9B
        jsr     putc
        jmp     mc_exit

mc_io_error_msg:
        lda     #<err_io_msg
        ldy     #>err_io_msg
        jsr     print_str
        lda     #$9B
        jsr     putc
        jmp     mc_exit

mc_nomem:
        lda     #<err_nomem_msg
        ldy     #>err_nomem_msg
        jsr     print_str
        lda     #$9B
        jsr     putc
        jmp     mc_exit

.ifdef MC_WRITE_XEX
mc_data_error:
        jsr     mc_write_xex
        jmp     mc_exit
.endif

mc_error:
        lda     #<err_line
        ldy     #>err_line
        jsr     print_str
        lda     linenum
        ldx     linenum+1
        jsr     print_dec16
        lda     #<err_pos
        ldy     #>err_pos
        jsr     print_str
        lda     bmax
        jsr     print_dec8
        lda     #$9B
        jsr     putc
mc_exit:
        pla
        sta     saved_cpu_stack
        jmp     EXE_END

ok_msg:    .byte "OK opos=", 0
ok_ir:     .byte " ir=", 0
ok_vars:   .byte " vars=", 0
ok_labels: .byte " labels=", 0
ok_glabels: .byte " glabels=", 0
ok_refs:   .byte " refs=", 0
err_line:  .byte " at line ", 0
err_pos:   .byte " column ", 0
err_nomem_msg: .byte "out of memory", 0
err_io_msg:    .byte "I/O error", 0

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
.ifdef MC_LABEL_DEBUG
        lda     #<dbg_c
        ldy     #>dbg_c
        jsr     print_str
        lda     mc_laddr_start
        ldx     mc_laddr_start+1
        jsr     print_hex16
        lda     #' '
        jsr     putc
        lda     mem_end
        ldx     mem_end+1
        jsr     print_hex16
        lda     #' '
        jsr     putc
        lda     label_count
        jsr     print_hex8
        lda     #$9B
        jsr     putc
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


.ifdef MC_DUMP_IR
; Compact post-optimization item stream for the conformance harness.
mc_dump_items:
        jsr     mc_walk_first
dump_item_loop:
        cmp     #IR_END
        beq     dump_item_done
        cmp     #IR_TOKEN
        beq     dump_item_token
        lda     #'L'
        jsr     putc
        lda     mc_w_label
        jsr     print_hex8
        lda     #' '
        jsr     putc
        jmp     dump_item_next
dump_item_token:
        lda     #'T'
        jsr     putc
        lda     mc_w_tok
        jsr     print_hex8
.ifdef MC_DUMP_OPERANDS
        jsr     mc_dump_operands
.endif
        lda     #' '
        jsr     putc
dump_item_next:
        jsr     mc_walk_next
        jmp     dump_item_loop
dump_item_done:
        lda     #$9B
        jsr     putc
        rts

.ifdef MC_DUMP_OPERANDS
; Print the current token's operands as :XX, with :L for label operands.
mc_dump_operands:
        lda     mc_w_ptr
        sta     move_source
        lda     mc_w_ptr+1
        sta     move_source+1
        ldx     mc_w_tok
        lda     mc_tok_size,x
        cmp     #$FF
        beq     dump_ops_string
        cmp     #$FE
        beq     dump_ops_data
        sta     mc_dump_size
        lda     mc_tok_label_offset,x
        sta     mc_dump_lab
        lda     #0
        sta     mc_dump_i
dump_ops_loop:
        lda     mc_dump_i
        cmp     mc_dump_size
        beq     dump_ops_done
        cmp     mc_dump_lab
        bne     dump_ops_byte
        lda     #':'
        jsr     putc
        lda     #'L'
        jsr     putc
        lda     mc_dump_i
        clc
        adc     #2
        sta     mc_dump_i
        jmp     dump_ops_loop
dump_ops_byte:
        lda     #':'
        jsr     putc
        ldy     mc_dump_i
        iny
        lda     (move_source),y
        jsr     print_hex8
        inc     mc_dump_i
        jmp     dump_ops_loop
dump_ops_string:
        lda     #':'
        jsr     putc
        ldy     #1
        lda     (move_source),y
        jsr     print_hex8
        sta     mc_dump_size
        lda     #2
        sta     mc_dump_i
dump_ops_str_loop:
        lda     mc_dump_size
        beq     dump_ops_done
        lda     #':'
        jsr     putc
        ldy     mc_dump_i
        lda     (move_source),y
        jsr     print_hex8
        inc     mc_dump_i
        dec     mc_dump_size
        jmp     dump_ops_str_loop
dump_ops_data:
        lda     #':'
        jsr     putc
        lda     #'?'
        jsr     putc
dump_ops_done:
        rts
.endif

.endif

.ifdef MC_LABEL_DEBUG
; Print the walker item stream: "Txx " or "Lxx ".
mc_dump_walk:
        lda     #'O'
        jsr     putc
        lda     mc_label_order_base
        sta     tmp1
        lda     mc_label_order_base+1
        sta     tmp1+1
        ldy     #0
ord_loop:
        cpy     mc_label_order_count
        beq     ord_done
        lda     (tmp1),y
        jsr     print_hex8
        iny
        jmp     ord_loop
ord_done:
        lda     #$9B
        jsr     putc
        jsr     mc_walk_first
walk_loop:
        cmp     #IR_END
        bne     :+
        jmp     walk_done
:       cmp     #IR_TOKEN
        bne     :+
        jmp     walk_token
:
        lda     #'L'
        jsr     putc
        lda     mc_w_label
        jsr     print_hex8
        lda     #' '
        jsr     putc
        jmp     walk_next
walk_token:
        lda     #'T'
        jsr     putc
        lda     mc_w_tok
        jsr     print_hex8
        lda     #' '
        jsr     putc
walk_next:
        jsr     mc_walk_next
        jmp     walk_loop
walk_done:
        lda     #$9B
        jsr     putc
        rts

; Print the current table layout: ir, target, ref, order, end.
mc_dump_layout:
        lda     #'P'
        jsr     putc
        lda     mc_ir_end
        ldx     mc_ir_end+1
        jsr     print_hex16
        lda     #' '
        jsr     putc
        lda     mc_target_base
        ldx     mc_target_base+1
        jsr     print_hex16
        lda     #' '
        jsr     putc
        lda     mc_ref_base
        ldx     mc_ref_base+1
        jsr     print_hex16
        lda     #' '
        jsr     putc
        lda     mc_label_order_base
        ldx     mc_label_order_base+1
        jsr     print_hex16
        lda     #' '
        jsr     putc
        lda     mc_tables_end
        ldx     mc_tables_end+1
        jsr     print_hex16
        lda     #' '
        jsr     putc
        lda     mc_m_rule
        jsr     print_hex8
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
        ldy     #>dump_t
        jsr     print_str
        lda     mc_patch
        jsr     print_hex8
        lda     #' '
        jsr     putc
        ldy     #2
        lda     (move_source),y
        jsr     print_hex8
        lda     #' '
        jsr     putc
        ldy     #0
        lda     (move_source),y
        pha
        iny
        lda     (move_source),y
        tax
        pla
        jsr     print_hex16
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
        ldy     #>dump_r
        jsr     print_str
        ldy     #0
        lda     (move_source),y
        pha
        iny
        lda     (move_source),y
        tax
        pla
        jsr     print_hex16
        lda     #' '
        jsr     putc
        ldy     #2
        lda     (move_source),y
        jsr     print_hex8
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

dbg_c: .byte "C ", 0
dump_t: .byte "T ", 0
dump_r: .byte "R ", 0

mc_dump_ir:
        lda     #<__HEAP_RUN__
        sta     move_source
        lda     #>__HEAP_RUN__
        sta     move_source+1
        ldy     #0
:       lda     (move_source),y
        jsr     print_hex8
        lda     #' '
        jsr     putc
        iny
        cpy     #$60
        bne     :-
        lda     #$9B
        jsr     putc
        rts
.endif

; Print a null-terminated string at AY.  putc preserves Y.
print_str:
        sta     tmp1
        sty     tmp1+1
        ldy     #0
:       lda     (tmp1), y
        beq     :+
        jsr     putc
        iny
        bne     :-
:       rts

; Print A as an unsigned decimal number.
print_dec8:
        ldx     #0
        ; Fall through

; Print A (low) and X (high) as an unsigned decimal number.
print_dec16:
        sta     tmp1
        stx     tmp1+1
        ldy     #0
dec_div:
        lda     #0
        sta     tmp2
        ldx     #16
:       asl     tmp1
        rol     tmp1+1
        rol     tmp2
        lda     tmp2
        cmp     #10
        bcc     :+
        sbc     #10
        sta     tmp2
        inc     tmp1
:       dex
        bne     :--
        lda     tmp2
        pha
        iny
        lda     tmp1
        ora     tmp1+1
        bne     dec_div
dec_print:
        pla
        clc
        adc     #'0'
        jsr     putc
        dey
        bne     dec_print
        rts

; Print one byte as two hex digits.
print_hex8:
        pha
        lsr
        lsr
        lsr
        lsr
        jsr     print_nibble
        pla
        and     #$0F
        jsr     print_nibble
        rts

; Print A (low) and X (high) as four hex digits.
print_hex16:
        pha
        txa
        jsr     print_hex8
        pla
        jsr     print_hex8
        rts

print_nibble:
        clc
        adc     #$30
        cmp     #$3A
        bcc     :+
        adc     #$06
:       jmp     putc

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

; Scan the buffered bytes for an end of line.
mc_scan:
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
        ; CIO GETCHR on IOCB #0, length = 256 - mc_len.
        lda     #<mc_buf
        clc
        adc     mc_len
        sta     ICBAL
        lda     #>mc_buf
        adc     mc_len+1
        sta     ICBAH
        sec
        lda     #0
        sbc     mc_len
        sta     ICBLL
        lda     #1
        sbc     mc_len+1
        sta     ICBLH
        lda     #GETCHR
        sta     ICCOM
        ldx     #0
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
        lda     ICBLL
        ora     ICBLH
        bne     mc_read_got
        lda     #1
        sta     mc_eof
        jmp     mc_scan
mc_read_got:
        clc
        lda     mc_len
        adc     ICBLL
        sta     mc_len
        lda     mc_len+1
        adc     ICBLH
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
; output addresses; the program code is placed at bytecode_start.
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
        jmp     mc_data_lookup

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
        sta     mc_err_hi
        lda     mc_fix_label
        sta     mc_err_lo
        lda     mc_w_tok
        sta     mc_err_tok
        lda     #1
        sta     mc_gen_err
        lda     #4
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
        lda     tmp2
        jmp     mc_emit_code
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
        lda     tmp2
        jmp     mc_emit_code
mc_repl_var_addr_p1:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jsr     mc_var_addr_p1
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jmp     mc_emit_code
mc_var_addr_p1:
        jsr     mc_var_addr
        inc     tmp1
        bne     :+
        inc     tmp2
:       rts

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
        sta     tmp3
        bcc     :+
        inc     tmp3+1
:
        ; Destination pointer = mc_data_buf + mc_data_len.
        clc
        lda     #<mc_data_buf
        adc     mc_data_len
        sta     move_dest
        lda     #>mc_data_buf
        adc     mc_data_len+1
        sta     move_dest+1
        ldy     #0
mc_data_copy_loop:
        lda     mc_data_copy_len
        ora     mc_data_copy_len+1
        beq     mc_data_copy_done
        lda     (tmp3),y
        sta     (move_dest),y
        inc     tmp3
        bne     :+
        inc     tmp3+1
:       inc     move_dest
        bne     :+
        inc     move_dest+1
:       lda     mc_data_copy_len
        bne     :+
        dec     mc_data_copy_len+1
:       dec     mc_data_copy_len
        jmp     mc_data_copy_loop
mc_data_copy_done:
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
        lda     #7
        sta     mc_err_kind
        rts
mc_data_scan_next:
        jsr     mc_walk_next
        jmp     mc_data_scan
mc_data_scan_done:
        rts

; Relocate tmp2/tmp3 if they point at a DATA block.
mc_data_lookup:
        lda     mc_data_map_count
        beq     mc_data_lookup_ret
        lda     tmp2
        sta     mc_src_lo
        lda     tmp3
        sta     mc_src_hi
        ldx     #0
mc_data_lookup_loop:
        cpx     mc_data_map_count
        beq     mc_data_lookup_ret
        ; Candidate must be at or above the block start.
        lda     tmp3
        cmp     mc_data_src_hi,x
        bcc     mc_data_lookup_next
        bne     :+
        lda     tmp2
        cmp     mc_data_src_lo,x
        bcc     mc_data_lookup_next
:       ; delta = candidate - block start
        sec
        lda     tmp2
        sbc     mc_data_src_lo,x
        sta     mc_data_copy_len
        lda     tmp3
        sbc     mc_data_src_hi,x
        sta     mc_data_orig_len
        ; delta must be below the block length.
        lda     mc_data_copy_len
        cmp     mc_data_len_lo,x
        lda     mc_data_orig_len
        sbc     mc_data_len_hi,x
        bcs     mc_data_lookup_next
        clc
        lda     mc_data_dst_lo,x
        adc     mc_data_copy_len
        sta     tmp2
        lda     mc_data_dst_hi,x
        adc     mc_data_orig_len
        sta     tmp3
        clc
        lda     tmp2
        adc     #$00
        sta     tmp2
        lda     tmp3
        adc     #$38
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
        sta     mc_err_tok
        sta     mc_fix_count
        sta     mc_fix_count+1
        ; Preamble: JMP main, USR trampoline JMP (usr_ret), a 2-byte
        ; continuation cell at +6, and a 2-byte USR vector at +8.  Main
        ; code starts at +10.
        lda     #$4C
        jsr     mc_emit_code
        lda     #<(bytecode_start + 10)
        jsr     mc_emit_code
        lda     #>(bytecode_start + 10)
        jsr     mc_emit_code
        lda     #$6C
        jsr     mc_emit_code
        lda     #<(bytecode_start + 6)
        jsr     mc_emit_code
        lda     #>(bytecode_start + 6)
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
        lda     mc_w_tok
        sta     mc_err_tok
        lda     #1
        sta     mc_err_kind
        sta     mc_gen_err
        rts
mc_gen_usr_addr:
        lda     #$8D
        jsr     mc_emit_code
        lda     #<(bytecode_start + 8)
        jsr     mc_emit_code
        lda     #>(bytecode_start + 8)
        jsr     mc_emit_code
        lda     #$8E
        jsr     mc_emit_code
        lda     #<(bytecode_start + 9)
        jsr     mc_emit_code
        lda     #>(bytecode_start + 9)
        jsr     mc_emit_code
        lda     #$A9
        jsr     mc_emit_code
        lda     #>(bytecode_start + 2)
        jsr     mc_emit_code
        lda     #$48
        jsr     mc_emit_code
        lda     #$A9
        jsr     mc_emit_code
        lda     #<(bytecode_start + 2)
        jsr     mc_emit_code
        lda     #$48
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_usr_call:
        ; Continuation is 13 bytes after the current end.
        clc
        lda     mc_code_ptr
        adc     #13
        sta     mc_src_lo
        lda     mc_code_ptr+1
        adc     #0
        sta     mc_src_hi
        lda     #$A9
        jsr     mc_emit_code
        lda     mc_src_lo
        jsr     mc_emit_code
        lda     #$8D
        jsr     mc_emit_code
        lda     #<(bytecode_start + 6)
        jsr     mc_emit_code
        lda     #>(bytecode_start + 6)
        jsr     mc_emit_code
        lda     #$A9
        jsr     mc_emit_code
        lda     mc_src_hi
        jsr     mc_emit_code
        lda     #$8D
        jsr     mc_emit_code
        lda     #<(bytecode_start + 7)
        jsr     mc_emit_code
        lda     #>(bytecode_start + 7)
        jsr     mc_emit_code
        lda     #$6C
        jsr     mc_emit_code
        lda     #<(bytecode_start + 8)
        jsr     mc_emit_code
        lda     #>(bytecode_start + 8)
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
        lda     #$40
        adc     #0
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
        sta     mc_err_tok
        lda     mc_err_tok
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
        adc     #<bytecode_start
        sta     tmp2
        iny
        lda     (tmp1),y
        adc     #>bytecode_start
        sta     tmp3
        ; Patch address = bytecode_start + fix offset.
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
        lda     #6
        sta     mc_err_kind
mc_gen_res_done:
        rts

mc_gen_cstring:
        ; Address of the new string: $3800 + current data length.
        clc
        lda     #$00
        adc     mc_data_len
        sta     mc_str_addr
        lda     #$38
        adc     mc_data_len+1
        sta     mc_str_addr+1

        ; Destination pointer in tmp1.
        clc
        lda     #<mc_data_buf
        adc     mc_data_len
        sta     tmp1
        lda     #>mc_data_buf
        adc     mc_data_len+1
        sta     tmp1+1
        lda     mc_w_ptr
        sta     move_source
        lda     mc_w_ptr+1
        sta     move_source+1

        ; Copy length byte + characters.
        ldy     #1
        lda     (move_source),y
        sta     mc_str_len
        ; Bounds: 2048-byte data buffer.
        clc
        lda     mc_data_len
        adc     mc_str_len
        adc     #1
        lda     mc_data_len+1
        adc     #0
        cmp     #$08
        bcs     mc_gen_cstr_overflow
        ldy     #0
        lda     mc_str_len
        sta     (tmp1),y
        beq     mc_gen_cstr_done
        lda     #1
        sta     mc_str_idx
mc_gen_cstr_loop:
        ldy     mc_str_idx
        iny
        lda     (move_source),y
        ldy     mc_str_idx
        sta     (tmp1),y
        inc     mc_str_idx
        dec     mc_str_len
        bne     mc_gen_cstr_loop
        jmp     mc_gen_cstr_done
mc_gen_cstr_overflow:
        lda     #1
        sta     mc_gen_err
        lda     #7
        sta     mc_err_kind
        jmp     mc_gen_next
mc_gen_cstr_done:
        ; Advance data length by 1 + string length.
        ldy     #0
        lda     (tmp1),y
        clc
        adc     #1
        adc     mc_data_len
        sta     mc_data_len
        bcc     :+
        inc     mc_data_len+1
:
        ; Emit the string address.
        lda     #$A9
        jsr     mc_emit_code
        lda     mc_str_addr
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     mc_str_addr+1
        jsr     mc_emit_code
        jmp     mc_gen_next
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

; Return the byte at move_source with output patches applied.
mc_xex_get_byte:
        ; Variables and arrays share the heap at $4000, above the 2 KB data
        ; area at $3800.  clear_data resets both pointers to the same page.
        lda     move_source
        cmp     #<compiled_var_page
        bne     :+
        lda     move_source+1
        cmp     #>compiled_var_page
        bne     :+
        lda     #$40
        rts
:       lda     move_source
        cmp     #<var_page
        bne     :+
        lda     move_source+1
        cmp     #>var_page
        bne     :+
        lda     #>MC_VAR_PAGE
        rts
:       lda     move_source
        cmp     #<compiled_num_vars
        bne     :+
        lda     move_source+1
        cmp     #>compiled_num_vars
        bne     :+
        lda     var_count
        rts
:       lda     move_source
        cmp     #<pmgbase_addr_lo
        bne     :+
        lda     move_source+1
        cmp     #>pmgbase_addr_lo
        bne     :+
        lda     #<MC_PMGBASE
        rts
:       lda     move_source
        cmp     #<pmgbase_addr_hi
        bne     :+
        lda     move_source+1
        cmp     #>pmgbase_addr_hi
        bne     :+
        lda     #>MC_PMGBASE
        rts
:       lda     move_source
        cmp     #<pmgmode_addr_lo
        bne     :+
        lda     move_source+1
        cmp     #>pmgmode_addr_lo
        bne     :+
        lda     #<MC_PMGMODE
        rts
:       lda     move_source
        cmp     #<pmgmode_addr_hi
        bne     :+
        lda     move_source+1
        cmp     #>pmgmode_addr_hi
        bne     :+
        lda     #>MC_PMGMODE
        rts
:       lda     move_source
        cmp     #<(bytecode_start-1)
        bne     :+
        lda     move_source+1
        cmp     #>(bytecode_start-1)
        bne     :+
        lda     #0
        rts
:       ldy     #0
        lda     (move_source),y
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
        beq     xex_error_token
        cmp     #4
        beq     xex_error_badlab
        cmp     #5
        beq     xex_error_fixfull
        cmp     #6
        beq     xex_error_undef
        cmp     #7
        beq     xex_error_data
        lda     #<xex_too_large
        ldy     #>xex_too_large
        jmp     xex_error_msg
xex_error_badlab:
        lda     #<xex_bad_label
        ldy     #>xex_bad_label
        jsr     print_str
        lda     mc_err_tok
        jsr     print_hex8
        lda     #' '
        jsr     putc
        lda     mc_err_hi
        jsr     print_hex8
        lda     mc_err_lo
        jsr     print_hex8
        lda     #$9B
        jsr     putc
        rts
xex_error_fixfull:
        lda     #<xex_fix_full
        ldy     #>xex_fix_full
        jmp     xex_error_msg
xex_error_undef:
        lda     #<xex_undef_label
        ldy     #>xex_undef_label
        jsr     print_str
        lda     mc_err_tok
        jsr     print_hex8
        lda     #$9B
        jsr     putc
        rts
xex_error_data:
        lda     #<xex_data_full
        ldy     #>xex_data_full
        jmp     xex_error_msg
xex_error_token:
        lda     #<xex_bad_token
        ldy     #>xex_bad_token
        jsr     print_str
        lda     mc_err_tok
        jsr     print_hex8
        lda     #$9B
        jsr     putc
        rts
xex_error_link:
        lda     #<xex_unsupported
        ldy     #>xex_unsupported
xex_error_msg:
        jsr     print_str
        lda     #$9B
        jsr     putc
        rts
xex_write_start:

        ; Data chunk at $3800 first, so the runtime chunk remains the last
        ; loaded chunk and the loader starts at $2000.  $3800 is above the
        ; maximum generated code (4 KB at $267E) and below the array heap.
        lda     mc_data_len
        ora     mc_data_len+1
        beq     xex_no_data
        lda     #$FF
        jsr     putc
        lda     #$FF
        jsr     putc
        lda     #$00
        jsr     putc
        lda     #$38
        jsr     putc
        clc
        lda     #$00
        adc     mc_data_len
        sta     tmp1
        lda     #$38
        adc     mc_data_len+1
        sta     tmp2
        sec
        lda     tmp1
        sbc     #1
        jsr     putc
        lda     tmp2
        sbc     #0
        jsr     putc
        lda     #<mc_data_buf
        sta     move_source
        lda     #>mc_data_buf
        sta     move_source+1
        lda     mc_data_len
        sta     mc_xex_left
        lda     mc_data_len+1
        sta     mc_xex_left+1
        ldy     #0
xex_data_loop:
        lda     mc_xex_left
        ora     mc_xex_left+1
        beq     xex_no_data
        lda     (move_source),y
        jsr     putc
        inc     move_source
        bne     :+
        inc     move_source+1
:       lda     mc_xex_left
        bne     :+
        dec     mc_xex_left+1
:       dec     mc_xex_left
        jmp     xex_data_loop
xex_no_data:

        ; INTERP code is linked at $0080.  Emit it before the final main
        ; chunk so that the main chunk remains the loader's run address.
        lda     #$FF
        jsr     putc
        lda     #$FF
        jsr     putc
        lda     #<__INTERP_RUN__
        jsr     putc
        lda     #>__INTERP_RUN__
        jsr     putc
        lda     #<(__INTERP_RUN__ + __INTERP_SIZE__ - 1)
        jsr     putc
        lda     #>(__INTERP_RUN__ + __INTERP_SIZE__ - 1)
        jsr     putc
        lda     #<__INTERP_RUN__
        sta     move_source
        lda     #>__INTERP_RUN__
        sta     move_source+1
        lda     #<__INTERP_SIZE__
        sta     mc_xex_left
        ldy     #0
xex_interp_loop:
        lda     mc_xex_left
        beq     xex_interp_done
        lda     (move_source),y
        jsr     putc
        iny
        dec     mc_xex_left
        jmp     xex_interp_loop
xex_interp_done:

        ; Single chunk $2000 .. code_end.  A single chunk makes the loader
        ; execute start at $2000; the generated code follows the runtime at
        ; the compiler's bytecode_start address.
        lda     mc_code_ptr
        sta     tmp1
        lda     mc_code_ptr+1
        sta     tmp2
        sec
        lda     tmp1
        sbc     #1
        sta     mc_xex_left
        lda     tmp2
        sbc     #0
        sta     mc_xex_left+1

        lda     #$FF
        jsr     putc
        lda     #$FF
        jsr     putc
        lda     #$00
        jsr     putc
        lda     #$20
        jsr     putc
        lda     mc_xex_left
        jsr     putc
        lda     mc_xex_left+1
        jsr     putc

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
xex_copy_loop:
        lda     mc_xex_left
        ora     mc_xex_left+1
        beq     xex_code_bytes
        jsr     mc_xex_get_byte
        jsr     putc
        inc     move_source
        bne     :+
        inc     move_source+1
:       lda     mc_xex_left
        bne     :+
        dec     mc_xex_left+1
:       dec     mc_xex_left
        jmp     xex_copy_loop

xex_code_bytes:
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
        ldy     #0
xex_code_loop:
        lda     mc_xex_left
        ora     mc_xex_left+1
        beq     xex_done
        lda     (move_source),y
        jsr     putc
        inc     move_source
        bne     :+
        inc     move_source+1
:       lda     mc_xex_left
        bne     :+
        dec     mc_xex_left+1
:       dec     mc_xex_left
        jmp     xex_code_loop
xex_done:
        rts

; Code-generation templates.  The first byte is the emitted length.
xex_unsupported: .byte "unsupported MC token", 0
xex_too_large:   .byte "program too large for MC", 0
xex_bad_token:   .byte "unsupported MC token $", 0
xex_bad_label:   .byte "bad label operand on token $", 0
xex_fix_full:    .byte "too many branch fixups", 0
xex_undef_label: .byte "undefined code label $", 0
xex_data_full:   .byte "program data too large", 0
.endif


; The compiler's IR/variable heap.  The parser grows it up to MEMTOP; the
; one reserved byte only defines __HEAP_RUN__/__HEAP_SIZE__ for the linker.
        .segment "BYTECODE"
        .byte   0

        .segment "HEAP"
        .res    1

; vi:syntax=asm_ca65
