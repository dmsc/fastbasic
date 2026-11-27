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
; Reads BASIC source from IOCB #0 through a 512-byte buffer, feeds the
; existing parser one line at a time, and exits.  No XEX writer yet.

        .export         bytecode_start, mc_next_line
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
        .import         start, compiled_var_page, compiled_num_vars
        .import         __RUNTIME_LOAD__, __RUNTIME_SIZE__
        .import         __INTERP_START__, __INTERP_SIZE__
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
        .import         stack_l, stack_h
        .importzp       sptr, saddr, move_dest
        .import         mc_walk_first, mc_walk_next, mc_w_tok, mc_w_ptr
        .import         mc_w_label
        .import         mc_w_off
        .importzp       TOK_END, TOK_NUM, TOK_BYTE, TOK_0, TOK_1
        .importzp       TOK_INT_STR, TOK_PRINT_STR, TOK_BYTE_PUT
        .importzp       TOK_PRINT_TAB, TOK_PRINT_RTAB
        .importzp       TOK_CSTRING, TOK_VAR_LOAD, TOK_VAR_STORE
        .importzp       TOK_VAR_STORE_0, TOK_VAR_USED, TOK_FOR_VAR
        .importzp       TOK_JUMP, TOK_BRANCH_NV0, TOK_BRANCH_NV1
        .importzp       TOK_CALL, TOK_RET, TOK_DATA
        .importzp       TOK_CMP_GT_W, TOK_CMP_LT_W, TOK_INCVAR, TOK_DECVAR
        .importzp       TOK_CMP_GT_V, TOK_CMP_LT_V
        .importzp       TOK_CJUMP, TOK_CNJUMP, TOK_CJUMP_Z, TOK_CJUMP_NZ
        .importzp       TOK_CJUMP_BYTE_Z, TOK_CJUMP_BYTE_NZ
        .importzp       TOK_CJUMP_EQ_BYTE, TOK_CJUMP_NE_BYTE
        .importzp       TOK_CJUMP_EQ_V, TOK_CJUMP_NE_V
        .importzp       TOK_PUSH, TOK_PUSH_0, TOK_PUSH_1, TOK_PUSH_BYTE
        .importzp       TOK_PUSH_NUM, TOK_POP, TOK_PUSH_VAR_LOAD
        .importzp       TOK_ADD, TOK_SUB, TOK_ADD_CONST, TOK_ADD_VAR
        .importzp       TOK_SUB_VAR, TOK_USHL, TOK_NEG, TOK_MUL, TOK_DIV, TOK_MOD
        .importzp       TOK_SADDR, TOK_PEEK, TOK_POKE, TOK_BYTE_PEEK, TOK_BYTE_POKE
        .importzp       TOK_ADD_VAR_PEEK, TOK_ADD_VAR_SADDR, TOK_DIM
        .importzp       TOK_DPEEK, TOK_DPOKE, TOK_VAR_ADDR, TOK_VAR_SADDR
        .importzp       TOK_GT, TOK_LT, TOK_EQ, TOK_NEQ, TOK_SUB_VAR_STORE
        .importzp       TOK_COPY_STR, TOK_CAT_STR, TOK_CHR, TOK_CMP_STR, TOK_STR_IDX
        .importzp       TOK_PUT, TOK_USR_ADDR, TOK_USR_PARAM, TOK_USR_CALL
        .importzp       TOK_TIME, TOK_MSET, TOK_MOVE, TOK_NMOVE
        .importzp       TOK_PMGRAPHICS, TOK_XIO, TOK_INPUT_STR, TOK_SGN
        .importzp       TOK_GETKEY, TOK_VAL, TOK_PUSH_SADDR, TOK_POP_SADDR
        .importzp       TOK_CRET_Z, TOK_CNRET_Z, TOK_NUM_POKE, TOK_EQ_BYTE
        .importzp       TOK_L_AND, TOK_L_OR, TOK_BIT_AND, TOK_BIT_OR
        .importzp       TOK_BIT_EXOR, TOK_SHL8, TOK_INC, TOK_DEC
        .importzp       TOK_CLOSE, TOK_IOCHN, TOK_COMP_0, TOK_CRET, TOK_CNRET
        .importzp       TOK_GRAPHICS, TOK_GET, TOK_BGET, TOK_BPUT, TOK_L_NOT
        .importzp       TOK_POSITION, TOK_DRAWTO
        .importzp       TOK_FOR, TOK_FOR_NEXT, TOK_FOR_EXIT
        .importzp       TOK_ADD_VAR_INC, TOK_ADD_VAR_DEC, TOK_ADD_VAR_DPEEK
        .importzp       TOK_ADD_VAR_STORE, TOK_VAR_FOR_CMP_V, TOK_VAR_FOR_CMP_W
        .include        "mc-walker.inc"
.endif
        .import         mc_tok_size, mc_tok_label_offset
        .import         mc_peep_run, mc_rebuild_refs, mc_remove_unused_labels
        .import         mc_const_prop, mc_remove_saddr_saves
        .import         mc_remove_proc_call_args, mc_for_rewrite
.ifdef MC_DUMP_IR
        .import         mc_walk_first, mc_walk_next
        .import         mc_w_tok, mc_w_label, mc_w_ptr
        .include        "mc-walker.inc"
.endif
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest
.ifdef MC_LABEL_DEBUG
        .import         mc_walk_first, mc_walk_next
        .import         mc_w_tok, mc_w_label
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
mc_buf:         .res    512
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
mc_target_base: .res    2
mc_ref_base:    .res    2
mc_tables_end:  .res    2
mc_ir_end:      .res    2
mc_target_bytes:.res    2
mc_total_bytes: .res    2
mc_patch:       .res    2
mc_target_count:.res    2
mc_label_order_base: .res 2
mc_label_order_count: .res 1
mc_global_labels: .res 1
mc_dump_i:      .res    1
mc_dump_size:   .res    1
mc_dump_lab:    .res    1
.ifdef MC_WRITE_XEX
mc_xex_left:    .res    2
.segment "MCBUF"
mc_code_buf:    .res    4096
.segment "BSS"
mc_code_len:    .res    2
mc_gen_err:     .res    1
; String/DATA storage.  This must live outside MCBUF: the peephole and parser
; code still runs while the data is collected, and MCBUF overlaps that code.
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
mc_label_code:  .res    512
mc_fix_list:    .res    768
mc_fix_count:   .res    1
mc_fix_label:   .res    1
mc_fix_off:     .res    2
mc_fix_arg:     .res    1
mc_block_len:   .res    1
mc_block_idx:   .res    1
mc_emit_byte:   .res    1
mc_code_full:   .res    1
mc_err_kind:    .res    1
mc_err_tok:     .res    1
mc_err_lo:      .res    1
mc_err_hi:      .res    1
mc_src_lo:      .res    1
mc_src_hi:      .res    1
mc_vfc_step_lo: .res    1
mc_vfc_step_hi: .res    1
mc_vfc_var_lo:  .res    1
mc_vfc_var_hi:  .res    1
mc_vfc_var1_lo: .res    1
mc_vfc_var1_hi: .res    1
mc_vfc_lim_lo:  .res    1
mc_vfc_lim_hi:  .res    1
mc_vfc_lim_kind: .res   1
mc_vfc_label_arg: .res  1
.endif

        .code
; Entry point from the MC runtime startup.  The runtime has already opened
; IOCB #0 (it closes channels 7..1 only) and cleared the zero page state.
bytecode_start:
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
        jsr     mc_extract_data
        jsr     mc_reloc_data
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

        ; Output starts at the current end of parser memory.
        lda     mem_end
        sta     mc_target_base
        lda     mem_end+1
        sta     mc_target_base+1
        clc
        lda     mc_target_base
        adc     mc_target_bytes
        sta     mc_ref_base
        lda     mc_target_base+1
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
        lda     mc_target_base
        sta     tmp2
        lda     mc_target_base+1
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
        lda     mc_target_base
        adc     tmp2
        sta     tmp2
        lda     mc_target_base+1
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
        lda     mc_target_base
        adc     tmp3
        sta     tmp3
        lda     mc_target_base+1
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
        ; Final table locations.
        lda     mc_ir_end
        sta     mc_target_base
        lda     mc_ir_end+1
        sta     mc_target_base+1
        clc
        lda     mc_target_base
        adc     mc_target_bytes
        sta     mc_ref_base
        lda     mc_target_base+1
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
        lda     mc_len
        ora     mc_len+1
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
        ; CIO GETCHR on IOCB #0, length 256, into mc_buf + mc_len.
        lda     #<mc_buf
        clc
        adc     mc_len
        sta     ICBAL
        lda     #>mc_buf
        adc     mc_len+1
        sta     ICBAH
        lda     #0
        sta     ICBLL
        lda     #1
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
        jmp     mc_scan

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
        lda     mc_code_len+1
        cmp     #$10
        bcs     mc_emit_full
        lda     #<mc_code_buf
        clc
        adc     mc_code_len
        sta     move_dest
        lda     #>mc_code_buf
        adc     mc_code_len+1
        sta     move_dest+1
        ldy     #0
        lda     mc_emit_byte
        sta     (move_dest),y
        inc     mc_code_len
        bne     :+
        inc     mc_code_len+1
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
mc_emit_block:
        sta     move_source
        stx     move_source+1
        ldy     #0
        lda     (move_source),y
        sta     mc_block_len
        beq     mc_emit_block_done
        lda     #1
        sta     mc_block_idx
mc_emit_block_loop:
        ldy     mc_block_idx
        lda     (move_source),y
        jsr     mc_emit_code
        inc     mc_block_idx
        dec     mc_block_len
        bne     mc_emit_block_loop
mc_emit_block_done:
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
        lda     #0
        sta     mc_code_len
        sta     mc_code_len+1
        sta     mc_gen_err
        sta     mc_code_full
        sta     mc_err_kind
        sta     mc_err_tok
        sta     mc_fix_count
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
        lda     mc_w_tok
        cmp     #TOK_END
        bne     :+
        jmp     mc_gen_end
:       cmp     #TOK_NUM
        bne     :+
        jmp     mc_gen_num
:       cmp     #TOK_BYTE
        bne     :+
        jmp     mc_gen_byte
:       cmp     #TOK_0
        bne     :+
        jmp     mc_gen_0
:       cmp     #TOK_1
        bne     :+
        jmp     mc_gen_1
:       cmp     #TOK_INT_STR
        bne     :+
        jmp     mc_gen_int_str
:       cmp     #TOK_PRINT_STR
        bne     :+
        jmp     mc_gen_print_str
:       cmp     #TOK_BYTE_PUT
        bne     :+
        jmp     mc_gen_byte_put
:       cmp     #TOK_CSTRING
        bne     :+
        jmp     mc_gen_cstring
:       cmp     #TOK_VAR_LOAD
        bne     :+
        jmp     mc_gen_var_load
:       cmp     #TOK_VAR_STORE
        bne     :+
        jmp     mc_gen_var_store
:       cmp     #TOK_VAR_STORE_0
        bne     :+
        jmp     mc_gen_var_store_0
:       cmp     #TOK_VAR_USED
        bne     :+
        jmp     mc_gen_next
:       cmp     #TOK_FOR_VAR
        bne     :+
        jmp     mc_gen_next
:       cmp     #TOK_JUMP
        bne     :+
        jmp     mc_gen_jump
:       cmp     #TOK_BRANCH_NV0
        bne     :+
        jmp     mc_gen_branch_nv0
:       cmp     #TOK_BRANCH_NV1
        bne     :+
        jmp     mc_gen_branch_nv1
:       cmp     #TOK_CMP_GT_W
        bne     :+
        jmp     mc_gen_cmp_gt_w
:       cmp     #TOK_CMP_LT_W
        bne     :+
        jmp     mc_gen_cmp_lt_w
:       cmp     #TOK_CMP_GT_V
        bne     :+
        jmp     mc_gen_cmp_gt_v
:       cmp     #TOK_CMP_LT_V
        bne     :+
        jmp     mc_gen_cmp_lt_v
:       cmp     #TOK_INCVAR
        bne     :+
        jmp     mc_gen_incvar
:       cmp     #TOK_DECVAR
        bne     :+
        jmp     mc_gen_decvar
:       cmp     #TOK_CJUMP
        bne     :+
        jmp     mc_gen_cjump
:       cmp     #TOK_CNJUMP
        bne     :+
        jmp     mc_gen_cnjump
:       cmp     #TOK_CJUMP_Z
        bne     :+
        jmp     mc_gen_cjump_z
:       cmp     #TOK_CJUMP_NZ
        bne     :+
        jmp     mc_gen_cjump_nz
:       cmp     #TOK_CJUMP_BYTE_Z
        bne     :+
        jmp     mc_gen_cjump_byte_z
:       cmp     #TOK_CJUMP_BYTE_NZ
        bne     :+
        jmp     mc_gen_cjump_byte_nz
:       cmp     #TOK_CJUMP_EQ_BYTE
        bne     :+
        jmp     mc_gen_cjump_eq_byte
:       cmp     #TOK_CJUMP_NE_BYTE
        bne     :+
        jmp     mc_gen_cjump_ne_byte
:       cmp     #TOK_CJUMP_EQ_V
        bne     :+
        jmp     mc_gen_cjump_eq_v
:       cmp     #TOK_CJUMP_NE_V
        bne     :+
        jmp     mc_gen_cjump_ne_v
:       cmp     #TOK_PUSH
        bne     :+
        jmp     mc_gen_push
:       cmp     #TOK_PUSH_0
        bne     :+
        jmp     mc_gen_push_0
:       cmp     #TOK_PUSH_1
        bne     :+
        jmp     mc_gen_push_1
:       cmp     #TOK_PUSH_BYTE
        bne     :+
        jmp     mc_gen_push_byte
:       cmp     #TOK_PUSH_NUM
        bne     :+
        jmp     mc_gen_push_num
:       cmp     #TOK_PUSH_VAR_LOAD
        bne     :+
        jmp     mc_gen_push_var_load
:       cmp     #TOK_POP
        bne     :+
        jmp     mc_gen_pop
:       cmp     #TOK_ADD
        bne     :+
        jmp     mc_gen_add
:       cmp     #TOK_SUB
        bne     :+
        jmp     mc_gen_sub
:       cmp     #TOK_ADD_CONST
        bne     :+
        jmp     mc_gen_add_const
:       cmp     #TOK_ADD_VAR
        bne     :+
        jmp     mc_gen_add_var
:       cmp     #TOK_SUB_VAR
        bne     :+
        jmp     mc_gen_sub_var
:       cmp     #TOK_ADD_VAR_STORE
        bne     :+
        jmp     mc_gen_add_var_store
:       cmp     #TOK_VAR_FOR_CMP_W
        bne     :+
        jmp     mc_gen_var_for_cmp_w
:       cmp     #TOK_VAR_FOR_CMP_V
        bne     :+
        jmp     mc_gen_var_for_cmp_v
:       cmp     #TOK_USHL
        bne     :+
        jmp     mc_gen_ushl
:       cmp     #TOK_NEG
        bne     :+
        jmp     mc_gen_neg
:       cmp     #TOK_MUL
        bne     :+
        jmp     mc_gen_exe_mul
:       cmp     #TOK_DIV
        bne     :+
        jmp     mc_gen_exe_div
:       cmp     #TOK_MOD
        bne     :+
        jmp     mc_gen_exe_mod
:       cmp     #TOK_CALL
        bne     :+
        jmp     mc_gen_call
:       cmp     #TOK_RET
        bne     :+
        jmp     mc_gen_ret
:       cmp     #TOK_DATA
        bne     :+
        jmp     mc_gen_next
:       cmp     #TOK_SADDR
        bne     :+
        jmp     mc_gen_saddr
:       cmp     #TOK_PEEK
        bne     :+
        jmp     mc_gen_peek
:       cmp     #TOK_POKE
        bne     :+
        jmp     mc_gen_poke
:       cmp     #TOK_BYTE_PEEK
        bne     :+
        jmp     mc_gen_byte_peek
:       cmp     #TOK_BYTE_POKE
        bne     :+
        jmp     mc_gen_byte_poke
:       cmp     #TOK_ADD_VAR_PEEK
        bne     :+
        jmp     mc_gen_add_var_peek
:       cmp     #TOK_ADD_VAR_SADDR
        bne     :+
        jmp     mc_gen_add_var_saddr
:       cmp     #TOK_DIM
        bne     :+
        jmp     mc_gen_dim
:       cmp     #TOK_DPEEK
        bne     :+
        jmp     mc_gen_dpeek
:       cmp     #TOK_DPOKE
        bne     :+
        jmp     mc_gen_dpoke
:       cmp     #TOK_VAR_ADDR
        bne     :+
        jmp     mc_gen_var_addr
:       cmp     #TOK_VAR_SADDR
        bne     :+
        jmp     mc_gen_var_saddr
:       cmp     #TOK_GT
        bne     :+
        jmp     mc_gen_exe_gt
:       cmp     #TOK_LT
        bne     :+
        jmp     mc_gen_exe_lt
:       cmp     #TOK_EQ
        bne     :+
        jmp     mc_gen_exe_eq
:       cmp     #TOK_NEQ
        bne     :+
        jmp     mc_gen_exe_neq
:       cmp     #TOK_SUB_VAR_STORE
        bne     :+
        jmp     mc_gen_sub_var_store
:       cmp     #TOK_ADD_VAR_INC
        bne     :+
        jmp     mc_gen_add_var_inc
:       cmp     #TOK_ADD_VAR_DEC
        bne     :+
        jmp     mc_gen_add_var_dec
:       cmp     #TOK_ADD_VAR_DPEEK
        bne     :+
        jmp     mc_gen_add_var_dpeek
:       cmp     #TOK_COPY_STR
        bne     :+
        jmp     mc_gen_copy_str
:       cmp     #TOK_CAT_STR
        bne     :+
        jmp     mc_gen_cat_str
:       cmp     #TOK_CHR
        bne     :+
        jmp     mc_gen_chr
:       cmp     #TOK_CMP_STR
        bne     :+
        jmp     mc_gen_cmp_str
:       cmp     #TOK_STR_IDX
        bne     :+
        jmp     mc_gen_str_idx
:       cmp     #TOK_PUT
        bne     :+
        jmp     mc_gen_put
:       cmp     #TOK_TIME
        bne     :+
        jmp     mc_gen_time
:       cmp     #TOK_PMGRAPHICS
        bne     :+
        jmp     mc_gen_exe_pmgraphics
:       cmp     #TOK_XIO
        bne     :+
        jmp     mc_gen_exe_xio
:       cmp     #TOK_INPUT_STR
        bne     :+
        jmp     mc_gen_exe_input_str
:       cmp     #TOK_SGN
        bne     :+
        jmp     mc_gen_exe_sgn
:       cmp     #TOK_GETKEY
        bne     :+
        jmp     mc_gen_exe_getkey
:       cmp     #TOK_VAL
        bne     :+
        jmp     mc_gen_exe_val
:       cmp     #TOK_PUSH_SADDR
        bne     :+
        jmp     mc_gen_push_saddr
:       cmp     #TOK_POP_SADDR
        bne     :+
        jmp     mc_gen_pop_saddr
:       cmp     #TOK_CRET_Z
        bne     :+
        jmp     mc_gen_cret_z
:       cmp     #TOK_CNRET_Z
        bne     :+
        jmp     mc_gen_cnret_z
:       cmp     #TOK_NUM_POKE
        bne     :+
        jmp     mc_gen_num_poke
:       cmp     #TOK_EQ_BYTE
        bne     :+
        jmp     mc_gen_eq_byte
:       cmp     #TOK_L_AND
        bne     :+
        jmp     mc_gen_l_and
:       cmp     #TOK_L_OR
        bne     :+
        jmp     mc_gen_l_or
:       cmp     #TOK_BIT_AND
        bne     :+
        jmp     mc_gen_bit_and
:       cmp     #TOK_BIT_OR
        bne     :+
        jmp     mc_gen_bit_or
:       cmp     #TOK_BIT_EXOR
        bne     :+
        jmp     mc_gen_bit_exor
:       cmp     #TOK_SHL8
        bne     :+
        jmp     mc_gen_shl8
:       cmp     #TOK_INC
        bne     :+
        jmp     mc_gen_inc
:       cmp     #TOK_DEC
        bne     :+
        jmp     mc_gen_dec
:       cmp     #TOK_GRAPHICS
        bne     :+
        jmp     mc_gen_exe_graphics
:       cmp     #TOK_GET
        bne     :+
        jmp     mc_gen_exe_get
:       cmp     #TOK_BGET
        bne     :+
        jmp     mc_gen_exe_bget
:       cmp     #TOK_BPUT
        bne     :+
        jmp     mc_gen_exe_bput
:       cmp     #TOK_L_NOT
        bne     :+
        jmp     mc_gen_l_not
:       cmp     #TOK_POSITION
        bne     :+
        jmp     mc_gen_exe_position
:       cmp     #TOK_DRAWTO
        bne     :+
        jmp     mc_gen_exe_drawto
:       cmp     #TOK_CLOSE
        bne     :+
        jmp     mc_gen_exe_close
:       cmp     #TOK_IOCHN
        bne     :+
        jmp     mc_gen_exe_iochn
:       cmp     #TOK_COMP_0
        bne     :+
        jmp     mc_gen_comp_0
:       cmp     #TOK_CRET
        bne     :+
        jmp     mc_gen_cret
:       cmp     #TOK_CNRET
        bne     :+
        jmp     mc_gen_cnret
:       cmp     #TOK_MSET
        bne     :+
        jmp     mc_gen_mset
:       cmp     #TOK_MOVE
        bne     :+
        jmp     mc_gen_move
:       cmp     #TOK_NMOVE
        bne     :+
        jmp     mc_gen_nmove
:       cmp     #TOK_USR_ADDR
        bne     :+
        jmp     mc_gen_usr_addr
:       cmp     #TOK_USR_PARAM
        bne     :+
        jmp     mc_gen_usr_param
:       cmp     #TOK_USR_CALL
        bne     :+
        jmp     mc_gen_usr_call
:       cmp     #TOK_FOR
        bne     :+
        jmp     mc_gen_exe_for
:       cmp     #TOK_FOR_NEXT
        bne     :+
        jmp     mc_gen_exe_for_next
:       cmp     #TOK_FOR_EXIT
        bne     :+
        jmp     mc_gen_exe_for_exit
:       cmp     #TOK_PRINT_TAB
        bne     :+
        jmp     mc_gen_print_tab
:       cmp     #TOK_PRINT_RTAB
        bne     :+
        jmp     mc_gen_print_rtab
:
        lda     mc_w_tok
        sta     mc_err_tok
        lda     #1
        sta     mc_err_kind
        lda     #1
        sta     mc_gen_err
        rts
mc_gen_end:
        lda     #$4C
        jsr     mc_emit_code
        lda     #<EXE_END
        jsr     mc_emit_code
        lda     #>EXE_END
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_num:
        lda     #1
        jsr     mc_code_operand
        sta     tmp2
        lda     #2
        jsr     mc_code_operand
        sta     tmp3
        jsr     mc_data_lookup
        lda     #$A9
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     tmp3
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_byte:
        lda     #$A9
        jsr     mc_emit_code
        lda     #1
        jsr     mc_code_operand
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_0:
        lda     #$A9
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        lda     #$AA
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_1:
        lda     #$A9
        jsr     mc_emit_code
        lda     #1
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_int_str:
        lda     #$20
        jsr     mc_emit_code
        lda     #<EXE_INT_STR
        jsr     mc_emit_code
        lda     #>EXE_INT_STR
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_print_str:
        lda     #$20
        jsr     mc_emit_code
        lda     #<EXE_PRINT_STR
        jsr     mc_emit_code
        lda     #>EXE_PRINT_STR
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_byte_put:
        lda     #$A9
        jsr     mc_emit_code
        lda     #1
        jsr     mc_code_operand
        jsr     mc_emit_code
        lda     #$20
        jsr     mc_emit_code
        lda     #<putc
        jsr     mc_emit_code
        lda     #>putc
        jsr     mc_emit_code
        lda     #$A4
        jsr     mc_emit_code
        lda     #<sptr
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_exe_gt:
        lda     #<tpl_gt
        ldx     #>tpl_gt
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_exe_lt:
        lda     #<tpl_lt
        ldx     #>tpl_lt
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_exe_eq:
        lda     #<tpl_eq
        ldx     #>tpl_eq
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_exe_neq:
        lda     #<tpl_neq
        ldx     #>tpl_neq
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_sub_var_store:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_svs_head
        ldx     #>tpl_svs_head
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        clc
        lda     tmp1
        adc     #1
        sta     mc_src_lo
        lda     tmp2
        adc     #0
        sta     mc_src_hi
        lda     #2
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_avs_sta
        ldx     #>tpl_avs_sta
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_svs_mid
        ldx     #>tpl_svs_mid
        jsr     mc_emit_block
        lda     mc_src_lo
        jsr     mc_emit_code
        lda     mc_src_hi
        jsr     mc_emit_code
        lda     tmp1
        sta     tmp3
        inc     tmp3
        bne     :+
        inc     tmp2
:       lda     #<tpl_avs_sta
        ldx     #>tpl_avs_sta
        jsr     mc_emit_block
        lda     tmp3
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_dpeek:
        lda     #<tpl_dpeek
        ldx     #>tpl_dpeek
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_dpoke:
        lda     #<tpl_dpoke
        ldx     #>tpl_dpoke
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_var_addr:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #$A9
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_var_saddr:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #$A9
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_saddr
        ldx     #>tpl_saddr
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_dim:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_dim_call
        ldx     #>tpl_dim_call
        jsr     mc_emit_block
        lda     #<alloc_array
        jsr     mc_emit_code
        lda     #>alloc_array
        jsr     mc_emit_code
        lda     #<tpl_dim_load
        ldx     #>tpl_dim_load
        jsr     mc_emit_block
        lda     #$8D
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     tmp1
        sta     tmp3
        inc     tmp3
        bne     :+
        inc     tmp2
:       lda     #$8E
        jsr     mc_emit_code
        lda     tmp3
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_dim_end
        ldx     #>tpl_dim_end
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_saddr:
        lda     #<tpl_saddr
        ldx     #>tpl_saddr
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_peek:
        lda     #<tpl_peek
        ldx     #>tpl_peek
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_poke:
        lda     #<tpl_poke
        ldx     #>tpl_poke
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_byte_peek:
        lda     #1
        jsr     mc_code_operand
        sta     tmp3
        lda     #$A0
        jsr     mc_emit_code
        lda     tmp3
        jsr     mc_emit_code
        lda     #<tpl_byte_peek_rest
        ldx     #>tpl_byte_peek_rest
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_byte_poke:
        lda     #1
        jsr     mc_code_operand
        sta     tmp3
        lda     #$85
        jsr     mc_emit_code
        lda     tmp3
        jsr     mc_emit_code
        jmp     mc_gen_next
; Common setup for ADD_VAR_*: var address in tmp1/tmp2 and var+1 in
; mc_src_lo/mc_src_hi; emits the add and leaves tmp1 pointing at the address.
mc_add_var_setup:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_avp_head
        ldx     #>tpl_avp_head
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        clc
        lda     tmp1
        adc     #1
        sta     mc_src_lo
        lda     tmp2
        adc     #0
        sta     mc_src_hi
        lda     #<tpl_avp_mid
        ldx     #>tpl_avp_mid
        jsr     mc_emit_block
        lda     mc_src_lo
        jsr     mc_emit_code
        lda     mc_src_hi
        jsr     mc_emit_code
        rts
; A = target low, X = target high: emit JSR AX.
mc_emit_jsr_ax:
        sta     tmp3
        stx     mc_src_lo
        lda     #$20
        jsr     mc_emit_code
        lda     tmp3
        jsr     mc_emit_code
        lda     mc_src_lo
        jsr     mc_emit_code
        rts
mc_gen_copy_str:
        lda     #<EXE_COPY_STR
        ldx     #>EXE_COPY_STR
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_cat_str:
        lda     #<EXE_CAT_STR
        ldx     #>EXE_CAT_STR
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_chr:
        lda     #<EXE_CHR
        ldx     #>EXE_CHR
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_cmp_str:
        lda     #<EXE_CMP_STR
        ldx     #>EXE_CMP_STR
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_str_idx:
        lda     #<EXE_STR_IDX
        ldx     #>EXE_STR_IDX
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_for:
        lda     #<EXE_FOR
        ldx     #>EXE_FOR
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_for_next:
        lda     #<EXE_FOR_NEXT
        ldx     #>EXE_FOR_NEXT
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_for_exit:
        lda     #<tpl_for_exit
        ldx     #>tpl_for_exit
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_exe_pmgraphics:
        lda     #<EXE_PMGRAPHICS
        ldx     #>EXE_PMGRAPHICS
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_xio:
        lda     #<EXE_XIO
        ldx     #>EXE_XIO
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_input_str:
        lda     #<EXE_INPUT_STR
        ldx     #>EXE_INPUT_STR
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_sgn:
        lda     #<EXE_SGN
        ldx     #>EXE_SGN
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_getkey:
        lda     #<EXE_GETKEY
        ldx     #>EXE_GETKEY
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_val:
        lda     #<EXE_VAL
        ldx     #>EXE_VAL
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_push_saddr:
        lda     #<tpl_push_saddr
        ldx     #>tpl_push_saddr
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_pop_saddr:
        lda     #<tpl_pop_saddr
        ldx     #>tpl_pop_saddr
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_cret_z:
        lda     #<tpl_cret_z
        ldx     #>tpl_cret_z
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_cnret_z:
        lda     #<tpl_cnret_z
        ldx     #>tpl_cnret_z
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_num_poke:
        lda     #1
        jsr     mc_code_operand
        sta     tmp2
        lda     #2
        jsr     mc_code_operand
        sta     tmp3
        jsr     mc_data_lookup
        lda     #$8D
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     tmp3
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_eq_byte:
        lda     #1
        jsr     mc_code_operand
        sta     tmp2
        lda     #<tpl_eq_byte_head
        ldx     #>tpl_eq_byte_head
        jsr     mc_emit_block
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_eq_byte_rest
        ldx     #>tpl_eq_byte_rest
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_l_and:
        lda     #<tpl_l_and
        ldx     #>tpl_l_and
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_l_or:
        lda     #<tpl_l_or
        ldx     #>tpl_l_or
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_bit_and:
        lda     #<tpl_bit_and
        ldx     #>tpl_bit_and
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_bit_or:
        lda     #<tpl_bit_or
        ldx     #>tpl_bit_or
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_bit_exor:
        lda     #<tpl_bit_exor
        ldx     #>tpl_bit_exor
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_shl8:
        lda     #<tpl_shl8
        ldx     #>tpl_shl8
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_inc:
        lda     #<tpl_inc
        ldx     #>tpl_inc
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_dec:
        lda     #<tpl_dec
        ldx     #>tpl_dec
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_exe_graphics:
        lda     #<EXE_GRAPHICS
        ldx     #>EXE_GRAPHICS
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_get:
        lda     #<EXE_GET
        ldx     #>EXE_GET
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_bget:
        lda     #<EXE_BGET
        ldx     #>EXE_BGET
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_bput:
        lda     #<EXE_BPUT
        ldx     #>EXE_BPUT
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_l_not:
        lda     #<tpl_l_not
        ldx     #>tpl_l_not
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_exe_position:
        lda     #<EXE_POSITION
        ldx     #>EXE_POSITION
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_drawto:
        lda     #<EXE_DRAWTO
        ldx     #>EXE_DRAWTO
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_close:
        lda     #<EXE_CLOSE
        ldx     #>EXE_CLOSE
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_exe_iochn:
        lda     #<EXE_IOCHN
        ldx     #>EXE_IOCHN
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_comp_0:
        lda     #<tpl_comp_0
        ldx     #>tpl_comp_0
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_cret:
        lda     #<tpl_cret
        ldx     #>tpl_cret
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_cnret:
        lda     #<tpl_cnret
        ldx     #>tpl_cnret
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_time:
        lda     #<EXE_TIME
        ldx     #>EXE_TIME
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_mset:
        lda     #<EXE_MSET
        ldx     #>EXE_MSET
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_move:
        lda     #<EXE_MOVE
        ldx     #>EXE_MOVE
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_nmove:
        lda     #<EXE_NMOVE
        ldx     #>EXE_NMOVE
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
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
mc_gen_usr_param:
        lda     #<tpl_usr_param
        ldx     #>tpl_usr_param
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_usr_call:
        ; Continuation is 13 bytes after the current end.
        clc
        lda     #<bytecode_start
        adc     mc_code_len
        sta     mc_src_lo
        lda     #>bytecode_start
        adc     mc_code_len+1
        sta     mc_src_hi
        clc
        lda     mc_src_lo
        adc     #13
        sta     mc_src_lo
        lda     mc_src_hi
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
mc_gen_put:
        lda     #<EXE_PUT
        ldx     #>EXE_PUT
        jsr     mc_emit_jsr_ax
        jmp     mc_gen_next
mc_gen_add_var_dpeek:
        jsr     mc_add_var_setup
        lda     #<tpl_avdp_tail
        ldx     #>tpl_avdp_tail
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_add_var_inc:
        jsr     mc_add_var_setup
        lda     #<tpl_avi_tail
        ldx     #>tpl_avi_tail
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_add_var_dec:
        jsr     mc_add_var_setup
        lda     #<tpl_avd_tail
        ldx     #>tpl_avd_tail
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_add_var_peek:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_avp_head
        ldx     #>tpl_avp_head
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        clc
        lda     tmp1
        adc     #1
        sta     mc_src_lo
        lda     tmp2
        adc     #0
        sta     mc_src_hi
        lda     #<tpl_avp_mid
        ldx     #>tpl_avp_mid
        jsr     mc_emit_block
        lda     mc_src_lo
        jsr     mc_emit_code
        lda     mc_src_hi
        jsr     mc_emit_code
        lda     #<tpl_avp_tail
        ldx     #>tpl_avp_tail
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_add_var_saddr:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_avsaddr_head
        ldx     #>tpl_avsaddr_head
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        clc
        lda     tmp1
        adc     #1
        sta     mc_src_lo
        lda     tmp2
        adc     #0
        sta     mc_src_hi
        lda     #<tpl_avsaddr_mid
        ldx     #>tpl_avsaddr_mid
        jsr     mc_emit_block
        lda     mc_src_lo
        jsr     mc_emit_code
        lda     mc_src_hi
        jsr     mc_emit_code
        lda     #<tpl_avsaddr_tail
        ldx     #>tpl_avsaddr_tail
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_push:
        lda     #<tpl_push
        ldx     #>tpl_push
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_push_0:
        lda     #<tpl_push
        ldx     #>tpl_push
        jsr     mc_emit_block
        lda     #$A9
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        lda     #$AA
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_push_1:
        lda     #<tpl_push
        ldx     #>tpl_push
        jsr     mc_emit_block
        lda     #$A9
        jsr     mc_emit_code
        lda     #1
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_push_byte:
        lda     #<tpl_push
        ldx     #>tpl_push
        jsr     mc_emit_block
        lda     #1
        jsr     mc_code_operand
        sta     tmp3
        lda     #$A9
        jsr     mc_emit_code
        lda     tmp3
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_push_num:
        lda     #<tpl_push
        ldx     #>tpl_push
        jsr     mc_emit_block
        lda     #1
        jsr     mc_code_operand
        sta     tmp2
        lda     #2
        jsr     mc_code_operand
        sta     tmp3
        jsr     mc_data_lookup
        lda     #$A9
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     tmp3
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_push_var_load:
        lda     #<tpl_push
        ldx     #>tpl_push
        jsr     mc_emit_block
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #$AD
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     tmp1
        sta     tmp3
        inc     tmp3
        bne     :+
        inc     tmp2
:       lda     #$AE
        jsr     mc_emit_code
        lda     tmp3
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_pop:
        lda     #<tpl_pop
        ldx     #>tpl_pop
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_add:
        lda     #<tpl_add
        ldx     #>tpl_add
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_sub:
        lda     #<tpl_sub
        ldx     #>tpl_sub
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_add_const:
        lda     #1
        jsr     mc_code_operand
        sta     tmp3
        lda     #2
        jsr     mc_code_operand
        sta     tmp2
        lda     #<tpl_add_const_head
        ldx     #>tpl_add_const_head
        jsr     mc_emit_block
        lda     tmp3
        jsr     mc_emit_code
        lda     #<tpl_add_const_mid
        ldx     #>tpl_add_const_mid
        jsr     mc_emit_block
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_add_const_tail
        ldx     #>tpl_add_const_tail
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_add_var:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_add_var_head
        ldx     #>tpl_add_var_head
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     tmp1
        sta     tmp3
        inc     tmp3
        bne     :+
        inc     tmp2
:       lda     #<tpl_add_var_mid
        ldx     #>tpl_add_var_mid
        jsr     mc_emit_block
        lda     tmp3
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_add_const_tail
        ldx     #>tpl_add_const_tail
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_sub_var:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_sub_var_head
        ldx     #>tpl_sub_var_head
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     tmp1
        sta     tmp3
        inc     tmp3
        bne     :+
        inc     tmp2
:       lda     #<tpl_sub_var_mid
        ldx     #>tpl_sub_var_mid
        jsr     mc_emit_block
        lda     tmp3
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_sub_var_tail
        ldx     #>tpl_sub_var_tail
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_var_for_cmp_w:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        clc
        lda     tmp1
        adc     #1
        sta     mc_vfc_step_lo
        lda     tmp2
        adc     #0
        sta     mc_vfc_step_hi
        lda     #2
        jsr     mc_code_operand
        jsr     mc_var_addr
        jsr     mc_vfc_save_var
        lda     #3
        jsr     mc_code_operand
        sta     mc_vfc_lim_lo
        lda     #4
        jsr     mc_code_operand
        sta     mc_vfc_lim_hi
        lda     #0
        sta     mc_vfc_lim_kind
        lda     #5
        sta     mc_vfc_label_arg
        jmp     mc_gen_vfc_common
mc_gen_var_for_cmp_v:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        clc
        lda     tmp1
        adc     #1
        sta     mc_vfc_step_lo
        lda     tmp2
        adc     #0
        sta     mc_vfc_step_hi
        lda     #2
        jsr     mc_code_operand
        jsr     mc_var_addr
        jsr     mc_vfc_save_var
        lda     #3
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     tmp1
        sta     mc_vfc_lim_lo
        lda     tmp2
        sta     mc_vfc_lim_hi
        lda     #1
        sta     mc_vfc_lim_kind
        lda     #4
        sta     mc_vfc_label_arg
        jmp     mc_gen_vfc_common
; Save loop variable address from tmp1/tmp2 and compute +1.
mc_vfc_save_var:
        lda     tmp1
        sta     mc_vfc_var_lo
        lda     tmp2
        sta     mc_vfc_var_hi
        clc
        lda     tmp1
        adc     #1
        sta     mc_vfc_var1_lo
        lda     tmp2
        adc     #0
        sta     mc_vfc_var1_hi
        rts
mc_gen_vfc_common:
        lda     #<tpl_vfc_ad1
        ldx     #>tpl_vfc_ad1
        jsr     mc_emit_block
        lda     mc_vfc_step_lo
        jsr     mc_emit_code
        lda     mc_vfc_step_hi
        jsr     mc_emit_code
        jsr     mc_vfc_emit_bmi_neg
        jsr     mc_vfc_emit_lim_lo
        jsr     mc_vfc_emit_lim_hi
        lda     #<tpl_vfc_cmp
        ldx     #>tpl_vfc_cmp
        jsr     mc_emit_block
        lda     mc_vfc_var_lo
        jsr     mc_emit_code
        lda     mc_vfc_var_hi
        jsr     mc_emit_code
        lda     #<tpl_vfc_txa
        ldx     #>tpl_vfc_txa
        jsr     mc_emit_block
        lda     #<tpl_vfc_sbc
        ldx     #>tpl_vfc_sbc
        jsr     mc_emit_block
        lda     mc_vfc_var1_lo
        jsr     mc_emit_code
        lda     mc_vfc_var1_hi
        jsr     mc_emit_code
        lda     #<tpl_vfc_bvc
        ldx     #>tpl_vfc_bvc
        jsr     mc_emit_block
        jsr     mc_vfc_emit_bmi_body
        lda     #<tpl_vfc_jmp
        ldx     #>tpl_vfc_jmp
        jsr     mc_emit_block
        lda     mc_vfc_label_arg
        jsr     mc_gen_fix_label_at
        lda     #<tpl_vfc_bmi_back
        ldx     #>tpl_vfc_bmi_back
        jsr     mc_emit_block
        jsr     mc_vfc_emit_bpl_body
        jsr     mc_vfc_emit_lim_lo
        jsr     mc_vfc_emit_lim_hi
        lda     #<tpl_vfc_clc
        ldx     #>tpl_vfc_clc
        jsr     mc_emit_block
        lda     #<tpl_vfc_sbc
        ldx     #>tpl_vfc_sbc
        jsr     mc_emit_block
        lda     mc_vfc_var_lo
        jsr     mc_emit_code
        lda     mc_vfc_var_hi
        jsr     mc_emit_code
        lda     #<tpl_vfc_txa
        ldx     #>tpl_vfc_txa
        jsr     mc_emit_block
        lda     #<tpl_vfc_sbc
        ldx     #>tpl_vfc_sbc
        jsr     mc_emit_block
        lda     mc_vfc_var1_lo
        jsr     mc_emit_code
        lda     mc_vfc_var1_hi
        jsr     mc_emit_code
        lda     #<tpl_vfc_bvc
        ldx     #>tpl_vfc_bvc
        jsr     mc_emit_block
        lda     #<tpl_vfc_bpl_ndone
        ldx     #>tpl_vfc_bpl_ndone
        jsr     mc_emit_block
        lda     #<tpl_vfc_jmp
        ldx     #>tpl_vfc_jmp
        jsr     mc_emit_block
        lda     mc_vfc_label_arg
        jsr     mc_gen_fix_label_at
        lda     #<tpl_vfc_bpl_back
        ldx     #>tpl_vfc_bpl_back
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_vfc_emit_lim_lo:
        lda     mc_vfc_lim_kind
        bne     mc_vfc_lim_lo_abs
        lda     #<tpl_vfc_a9
        ldx     #>tpl_vfc_a9
        jsr     mc_emit_block
        lda     mc_vfc_lim_lo
        jmp     mc_emit_code
mc_vfc_lim_lo_abs:
        lda     #<tpl_vfc_ad
        ldx     #>tpl_vfc_ad
        jsr     mc_emit_block
        lda     mc_vfc_lim_lo
        jsr     mc_emit_code
        lda     mc_vfc_lim_hi
        jmp     mc_emit_code
mc_vfc_emit_lim_hi:
        lda     mc_vfc_lim_kind
        bne     mc_vfc_lim_hi_abs
        lda     #<tpl_vfc_a2
        ldx     #>tpl_vfc_a2
        jsr     mc_emit_block
        lda     mc_vfc_lim_hi
        jmp     mc_emit_code
mc_vfc_lim_hi_abs:
        lda     #<tpl_vfc_ae
        ldx     #>tpl_vfc_ae
        jsr     mc_emit_block
        clc
        lda     mc_vfc_lim_lo
        adc     #1
        sta     mc_src_lo
        lda     mc_vfc_lim_hi
        adc     #0
        sta     mc_src_hi
        lda     mc_src_lo
        jsr     mc_emit_code
        lda     mc_src_hi
        jmp     mc_emit_code
mc_vfc_emit_bmi_neg:
        lda     mc_vfc_lim_kind
        bne     :+
        lda     #<tpl_vfc_bmi_neg
        ldx     #>tpl_vfc_bmi_neg
        jmp     :++
:       lda     #<tpl_vfc_bmi_neg_v
        ldx     #>tpl_vfc_bmi_neg_v
:       jsr     mc_emit_block
        rts
mc_vfc_emit_bmi_body:
        lda     mc_vfc_lim_kind
        bne     :+
        lda     #<tpl_vfc_bmi_body
        ldx     #>tpl_vfc_bmi_body
        jmp     :++
:       lda     #<tpl_vfc_bmi_body_v
        ldx     #>tpl_vfc_bmi_body_v
:       jsr     mc_emit_block
        rts
mc_vfc_emit_bpl_body:
        lda     mc_vfc_lim_kind
        bne     :+
        lda     #<tpl_vfc_bpl_body
        ldx     #>tpl_vfc_bpl_body
        jmp     :++
:       lda     #<tpl_vfc_bpl_body_v
        ldx     #>tpl_vfc_bpl_body_v
:       jsr     mc_emit_block
        rts
mc_gen_add_var_store:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_avs_head
        ldx     #>tpl_avs_head
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        clc
        lda     tmp1
        adc     #1
        sta     mc_src_lo
        lda     tmp2
        adc     #0
        sta     mc_src_hi
        lda     #2
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_avs_sta
        ldx     #>tpl_avs_sta
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_avs_mid
        ldx     #>tpl_avs_mid
        jsr     mc_emit_block
        lda     mc_src_lo
        jsr     mc_emit_code
        lda     mc_src_hi
        jsr     mc_emit_code
        lda     tmp1
        sta     tmp3
        inc     tmp3
        bne     :+
        inc     tmp2
:       lda     #<tpl_avs_sta
        ldx     #>tpl_avs_sta
        jsr     mc_emit_block
        lda     tmp3
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_ushl:
        lda     #<tpl_ushl
        ldx     #>tpl_ushl
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_neg:
        lda     #<tpl_neg
        ldx     #>tpl_neg
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_exe_mul:
        lda     #$20
        jsr     mc_emit_code
        lda     #<EXE_MUL
        jsr     mc_emit_code
        lda     #>EXE_MUL
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_exe_div:
        lda     #$20
        jsr     mc_emit_code
        lda     #<EXE_DIV
        jsr     mc_emit_code
        lda     #>EXE_DIV
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_exe_mod:
        lda     #$20
        jsr     mc_emit_code
        lda     #<EXE_MOD
        jsr     mc_emit_code
        lda     #>EXE_MOD
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_cjump:
        lda     #<tpl_cjump
        ldx     #>tpl_cjump
        jsr     mc_emit_block
        jsr     mc_gen_fix_label
        jmp     mc_gen_next
mc_gen_cnjump:
        lda     #<tpl_cnjump
        ldx     #>tpl_cnjump
        jsr     mc_emit_block
        jsr     mc_gen_fix_label
        jmp     mc_gen_next
mc_gen_cjump_z:
        lda     #<tpl_cjump_z
        ldx     #>tpl_cjump_z
        jsr     mc_emit_block
        jsr     mc_gen_fix_label
        jmp     mc_gen_next
mc_gen_cjump_nz:
        lda     #<tpl_cjump_nz
        ldx     #>tpl_cjump_nz
        jsr     mc_emit_block
        jsr     mc_gen_fix_label
        jmp     mc_gen_next
mc_gen_cjump_byte_z:
        lda     #<tpl_cjump_byte_z
        ldx     #>tpl_cjump_byte_z
        jsr     mc_emit_block
        jsr     mc_gen_fix_label
        jmp     mc_gen_next
mc_gen_cjump_byte_nz:
        lda     #<tpl_cjump_byte_nz
        ldx     #>tpl_cjump_byte_nz
        jsr     mc_emit_block
        jsr     mc_gen_fix_label
        jmp     mc_gen_next
mc_gen_cjump_eq_byte:
        lda     #1
        jsr     mc_code_operand
        sta     tmp3
        lda     #<tpl_eq_byte_head
        ldx     #>tpl_eq_byte_head
        jsr     mc_emit_block
        lda     tmp3
        jsr     mc_emit_code
        lda     #<tpl_eq_byte_tail
        ldx     #>tpl_eq_byte_tail
        jsr     mc_emit_block
        lda     #3
        jsr     mc_gen_fix_label_at
        jmp     mc_gen_next
mc_gen_cjump_ne_byte:
        lda     #1
        jsr     mc_code_operand
        sta     tmp3
        lda     #<tpl_eq_byte_head
        ldx     #>tpl_eq_byte_head
        jsr     mc_emit_block
        lda     tmp3
        jsr     mc_emit_code
        lda     #<tpl_ne_byte_tail
        ldx     #>tpl_ne_byte_tail
        jsr     mc_emit_block
        lda     #3
        jsr     mc_gen_fix_label_at
        jmp     mc_gen_next
mc_gen_cjump_eq_v:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_eq_v_head
        ldx     #>tpl_eq_v_head
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_eq_v_mid
        ldx     #>tpl_eq_v_mid
        jsr     mc_emit_block
        lda     tmp1
        sta     tmp3
        inc     tmp3
        bne     :+
        inc     tmp2
:       lda     tmp3
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_eq_v_tail
        ldx     #>tpl_eq_v_tail
        jsr     mc_emit_block
        lda     #2
        jsr     mc_gen_fix_label_at
        jmp     mc_gen_next
mc_gen_cjump_ne_v:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_eq_v_head
        ldx     #>tpl_eq_v_head
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_ne_v_mid
        ldx     #>tpl_ne_v_mid
        jsr     mc_emit_block
        lda     tmp1
        sta     tmp3
        inc     tmp3
        bne     :+
        inc     tmp2
:       lda     tmp3
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_ne_v_tail
        ldx     #>tpl_ne_v_tail
        jsr     mc_emit_block
        lda     #2
        jsr     mc_gen_fix_label_at
        jmp     mc_gen_next
mc_gen_print_tab:
        lda     #$20
        jsr     mc_emit_code
        lda     #<EXE_PRINT_TAB
        jsr     mc_emit_code
        lda     #>EXE_PRINT_TAB
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_print_rtab:
        lda     #$20
        jsr     mc_emit_code
        lda     #<EXE_PRINT_RTAB
        jsr     mc_emit_code
        lda     #>EXE_PRINT_RTAB
        jsr     mc_emit_code
        jmp     mc_gen_next
; A = varn; set tmp1/tmp2 to __HEAP_RUN__ + 2*varn.
mc_var_addr:
        asl
        sta     tmp1
        lda     #$40
        adc     #0
        sta     tmp2
        rts

; Emit an absolute opcode at tmp1/tmp2 + offset A.
mc_emit_abs:
        sta     tmp3
        lda     tmp1
        clc
        adc     tmp3
        sta     tmp3
        lda     tmp2
        adc     #0
        sta     tmp2
        lda     tmp3
        sta     tmp1
        ; fall through with address in tmp1/tmp2
        rts

mc_gen_var_load:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #$AD
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        inc     tmp1
        bne     :+
        inc     tmp2
:       lda     #$AE
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        jmp     mc_gen_next

mc_gen_var_store:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #$8D
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        inc     tmp1
        bne     :+
        inc     tmp2
:       lda     #$8E
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        jmp     mc_gen_next

mc_gen_var_store_0:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #$A9
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        lda     #$AA
        jsr     mc_emit_code
        lda     #$8D
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        inc     tmp1
        bne     :+
        inc     tmp2
:       lda     #$8E
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        jmp     mc_gen_next

; A = operand offset; read the label word and emit a 2-byte fixup.
mc_gen_fix_label_at:
        sta     mc_fix_arg
        jsr     mc_code_operand
        sta     mc_fix_label
        lda     mc_fix_arg
        clc
        adc     #1
        jsr     mc_code_operand
        bne     mc_fix_bad_high
        lda     mc_fix_label
        jsr     mc_add_fix
        rts
mc_gen_fix_label:
        lda     #1
        jmp     mc_gen_fix_label_at
mc_fix_bad_high:
        lda     mc_w_tok
        sta     mc_err_tok
        lda     mc_fix_label
        sta     mc_err_lo
        lda     mc_code_operand
        sta     mc_err_hi
        lda     #1
        sta     mc_gen_err
        lda     #4
        sta     mc_err_kind
        rts

; A = label; record a 2-byte fixup at current code length and emit zeros.
mc_add_fix:
        sta     mc_fix_label
        lda     mc_fix_count
        cmp     #192
        bcs     mc_fix_overflow
        ; y = count * 3
        sta     tmp3
        asl
        clc
        adc     tmp3
        tay
        lda     mc_code_len
        sta     mc_fix_list,y
        lda     mc_code_len+1
        sta     mc_fix_list+1,y
        lda     mc_fix_label
        sta     mc_fix_list+2,y
        inc     mc_fix_count
        lda     #0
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

mc_gen_jump:
        lda     #$4C
        jsr     mc_emit_code
        jsr     mc_gen_fix_label
        jmp     mc_gen_next
mc_gen_call:
        lda     #$20
        jsr     mc_emit_code
        jsr     mc_gen_fix_label
        jmp     mc_gen_next
mc_gen_ret:
        lda     #$60
        jsr     mc_emit_code
        jmp     mc_gen_next

mc_gen_branch_nv0:
        lda     #$50
        jsr     mc_emit_code
        lda     #$05
        jsr     mc_emit_code
        lda     #$10
        jsr     mc_emit_code
        lda     #$05
        jsr     mc_emit_code
        lda     #$4C
        jsr     mc_emit_code
        jsr     mc_gen_fix_label
        lda     #$10
        jsr     mc_emit_code
        lda     #$FB
        jsr     mc_emit_code
        jmp     mc_gen_next

mc_gen_branch_nv1:
        lda     #$50
        jsr     mc_emit_code
        lda     #$05
        jsr     mc_emit_code
        lda     #$30
        jsr     mc_emit_code
        lda     #$05
        jsr     mc_emit_code
        lda     #$4C
        jsr     mc_emit_code
        jsr     mc_gen_fix_label
        lda     #$30
        jsr     mc_emit_code
        lda     #$FB
        jsr     mc_emit_code
        jmp     mc_gen_next

mc_gen_cmp_gt_w:
        lda     #$85
        jsr     mc_emit_code
        lda     #<tmp1
        jsr     mc_emit_code
        lda     #$86
        jsr     mc_emit_code
        lda     #<(tmp1+1)
        jsr     mc_emit_code
        lda     #$A9
        jsr     mc_emit_code
        lda     #1
        jsr     mc_code_operand
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     #2
        jsr     mc_code_operand
        jsr     mc_emit_code
        lda     #$C5
        jsr     mc_emit_code
        lda     #<tmp1
        jsr     mc_emit_code
        lda     #$8A
        jsr     mc_emit_code
        lda     #$E5
        jsr     mc_emit_code
        lda     #<(tmp1+1)
        jsr     mc_emit_code
        jmp     mc_gen_next

mc_gen_cmp_lt_w:
        lda     #$85
        jsr     mc_emit_code
        lda     #<tmp1
        jsr     mc_emit_code
        lda     #$86
        jsr     mc_emit_code
        lda     #<(tmp1+1)
        jsr     mc_emit_code
        lda     #$A9
        jsr     mc_emit_code
        lda     #1
        jsr     mc_code_operand
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     #2
        jsr     mc_code_operand
        jsr     mc_emit_code
        lda     #$18
        jsr     mc_emit_code
        lda     #$E5
        jsr     mc_emit_code
        lda     #<tmp1
        jsr     mc_emit_code
        lda     #$8A
        jsr     mc_emit_code
        lda     #$E5
        jsr     mc_emit_code
        lda     #<(tmp1+1)
        jsr     mc_emit_code
        jmp     mc_gen_next

mc_gen_cmp_gt_v:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_cmpv_save
        ldx     #>tpl_cmpv_save
        jsr     mc_emit_block
        lda     #<tpl_cmpv_load
        ldx     #>tpl_cmpv_load
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     tmp1
        sta     tmp3
        inc     tmp3
        bne     :+
        inc     tmp2
:       lda     #<tpl_cmpv_loadx
        ldx     #>tpl_cmpv_loadx
        jsr     mc_emit_block
        lda     tmp3
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_cmpv_gt_tail
        ldx     #>tpl_cmpv_gt_tail
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_cmp_lt_v:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #<tpl_cmpv_save
        ldx     #>tpl_cmpv_save
        jsr     mc_emit_block
        lda     #<tpl_cmpv_load
        ldx     #>tpl_cmpv_load
        jsr     mc_emit_block
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     tmp1
        sta     tmp3
        inc     tmp3
        bne     :+
        inc     tmp2
:       lda     #<tpl_cmpv_loadx
        ldx     #>tpl_cmpv_loadx
        jsr     mc_emit_block
        lda     tmp3
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #<tpl_cmpv_lt_tail
        ldx     #>tpl_cmpv_lt_tail
        jsr     mc_emit_block
        jmp     mc_gen_next
mc_gen_incvar:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     #$EE
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #$D0
        jsr     mc_emit_code
        lda     #$03
        jsr     mc_emit_code
        inc     tmp1
        bne     :+
        inc     tmp2
:       lda     #$EE
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        jmp     mc_gen_next

mc_gen_decvar:
        lda     #1
        jsr     mc_code_operand
        jsr     mc_var_addr
        ; Keep the low byte in tmp1 and compute low+1 in tmp3, so no
        ; compile-time borrow is needed to recover it.
        lda     tmp1
        sta     tmp3
        inc     tmp3
        bne     :+
        inc     tmp2
:       lda     #$AD
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #$D0
        jsr     mc_emit_code
        lda     #$03
        jsr     mc_emit_code
        lda     #$CE
        jsr     mc_emit_code
        lda     tmp3
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #$CE
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        jmp     mc_gen_next

; Initialize label code offsets to $FFFF, then resolve fixups at done.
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
        ldy     #0
        lda     mc_code_len
        sta     (tmp1),y
        iny
        lda     mc_code_len+1
        sta     (tmp1),y
        jmp     mc_gen_next

mc_gen_resolve:
        ldx     #0
mc_gen_res_loop:
        cpx     mc_fix_count
        beq     mc_gen_res_done
        ; y = index * 3
        txa
        sta     tmp3
        asl
        clc
        adc     tmp3
        tay
        lda     mc_fix_list,y
        sta     mc_fix_off
        iny
        lda     mc_fix_list,y
        sta     mc_fix_off+1
        iny
        lda     mc_fix_list,y
        sta     mc_err_tok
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
        lda     mc_fix_off
        clc
        adc     #<mc_code_buf
        sta     move_source
        lda     mc_fix_off+1
        adc     #>mc_code_buf
        sta     move_source+1
        ldy     #0
        lda     tmp2
        sta     (move_source),y
        iny
        lda     tmp3
        sta     (move_source),y
        inx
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
        cmp     #<compiled_num_vars
        bne     :+
        lda     move_source+1
        cmp     #>compiled_num_vars
        bne     :+
        lda     var_count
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
        lda     #<__INTERP_START__
        jsr     putc
        lda     #>__INTERP_START__
        jsr     putc
        lda     #<(__INTERP_START__ + __INTERP_SIZE__ - 1)
        jsr     putc
        lda     #>(__INTERP_START__ + __INTERP_SIZE__ - 1)
        jsr     putc
        lda     #<__INTERP_START__
        sta     move_source
        lda     #>__INTERP_START__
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
        clc
        lda     #<bytecode_start
        adc     mc_code_len
        sta     tmp1
        lda     #>bytecode_start
        adc     mc_code_len+1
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
        lda     #<mc_code_buf
        sta     move_source
        lda     #>mc_code_buf
        sta     move_source+1
        lda     mc_code_len
        sta     mc_xex_left
        lda     mc_code_len+1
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
tpl_dpeek:       .byte 14, $85, .lobyte(tmp1), $86, .lobyte(tmp1)+1, $A0, $01, $B1, .lobyte(tmp1), $AA, $88, $B1, .lobyte(tmp1), $A4, .lobyte(sptr)
tpl_dpoke:       .byte 10, $A0, $00, $91, .lobyte(saddr), $C8, $8A, $91, .lobyte(saddr), $A4, .lobyte(sptr)
tpl_dim_call:    .byte 1, $20
tpl_dim_load:    .byte 4, $A5, .lobyte(move_dest), $A6, .lobyte(move_dest)+1
tpl_dim_end:     .byte 2, $A4, .lobyte(sptr)
tpl_saddr:       .byte 4, $85, .lobyte(saddr), $86, .lobyte(saddr)+1
tpl_peek:        .byte 8, $85, .lobyte(tmp1), $86, .lobyte(tmp1)+1, $A2, $00, $A1, .lobyte(tmp1)
tpl_poke:        .byte 4, $A2, $00, $81, .lobyte(saddr)
tpl_byte_peek_rest: .byte 7, $B9, $00, $00, $A2, $00, $A4, .lobyte(sptr)
tpl_avp_head:    .byte 2, $18, $6D
tpl_avp_mid:     .byte 4, $85, .lobyte(tmp1), $8A, $6D
tpl_avdp_tail:   .byte 12, $85, .lobyte(tmp1)+1, $A0, $01, $B1, .lobyte(tmp1), $AA, $88, $B1, .lobyte(tmp1), $A4, .lobyte(sptr)
tpl_avi_tail:    .byte 22, $85, .lobyte(tmp1)+1, $A0, $00, $B1, .lobyte(tmp1), $18, $69, $01, $91, .lobyte(tmp1), $90, $07, $C8, $B1, .lobyte(tmp1), $69, $00, $91, .lobyte(tmp1), $A4, .lobyte(sptr)
tpl_avd_tail:    .byte 22, $85, .lobyte(tmp1)+1, $A0, $00, $B1, .lobyte(tmp1), $18, $69, $FF, $91, .lobyte(tmp1), $B0, $07, $C8, $B1, .lobyte(tmp1), $69, $FF, $91, .lobyte(tmp1), $A4, .lobyte(sptr)
tpl_avp_tail:    .byte 6, $85, .lobyte(tmp1)+1, $A2, $00, $A1, .lobyte(tmp1)
tpl_avsaddr_head: .byte 2, $18, $6D
tpl_avsaddr_mid: .byte 4, $85, .lobyte(saddr), $8A, $6D
tpl_avsaddr_tail: .byte 5, $85, .lobyte(saddr)+1, $AA, $A5, .lobyte(saddr)
tpl_push:        .byte 10, $88, $99, .lobyte(stack_l), .hibyte(stack_l), $8A, $99, .lobyte(stack_h), .hibyte(stack_h), $84, .lobyte(sptr)
tpl_pop:         .byte 9, $B9, .lobyte(stack_l), .hibyte(stack_l), $BE, .lobyte(stack_h), .hibyte(stack_h), $C8, $84, .lobyte(sptr)
tpl_add:         .byte 14, $18, $79, .lobyte(stack_l), .hibyte(stack_l), $48, $8A, $79, .lobyte(stack_h), .hibyte(stack_h), $AA, $68, $C8, $84, .lobyte(sptr)
tpl_sub:         .byte 18, $38, $49, $FF, $79, .lobyte(stack_l), .hibyte(stack_l), $48, $8A, $49, $FF, $79, .lobyte(stack_h), .hibyte(stack_h), $AA, $68, $C8, $84, .lobyte(sptr)
tpl_add_const_head: .byte 2, $18, $69
tpl_add_const_mid:  .byte 3, $48, $8A, $69
tpl_add_const_tail: .byte 2, $AA, $68
tpl_add_var_head: .byte 2, $18, $6D
tpl_add_var_mid:  .byte 3, $48, $8A, $6D
tpl_sub_var_head: .byte 2, $38, $ED
tpl_sub_var_mid:  .byte 4, $85, .lobyte(tmp3), $8A, $ED
tpl_sub_var_tail: .byte 3, $AA, $A5, .lobyte(tmp3)
tpl_ushl:        .byte 8, $0A, $85, .lobyte(tmp1), $8A, $2A, $AA, $A5, .lobyte(tmp1)
tpl_neg:         .byte 13, $18, $49, $FF, $69, $01, $48, $8A, $49, $FF, $69, $00, $AA, $68
tpl_push_saddr:  .byte 6, $A5, .lobyte(saddr), $48, $A5, .lobyte(saddr)+1, $48
tpl_pop_saddr:   .byte 10, $85, .lobyte(tmp1), $68, $85, .lobyte(saddr)+1, $68, $85, .lobyte(saddr), $A5, .lobyte(tmp1)
tpl_cret_z:      .byte 12, $C9, $00, $D0, $04, $8A, $D0, $01, $60, $A9, $00, $A2, $00
tpl_cnret_z:     .byte 12, $C9, $00, $F0, $04, $8A, $F0, $01, $60, $A9, $00, $A2, $00
tpl_eq_byte_head: .byte 1, $C9
tpl_eq_byte_rest: .byte 15, $D0, $04, $E0, $00, $F0, $05, $A9, $00, $AA, $F0, $04, $A9, $01, $A2, $00
tpl_l_and:       .byte 6, $39, .lobyte(stack_l), .hibyte(stack_l), $C8, $84, .lobyte(sptr)
tpl_l_or:        .byte 6, $19, .lobyte(stack_l), .hibyte(stack_l), $C8, $84, .lobyte(sptr)
tpl_bit_and:     .byte 13, $39, .lobyte(stack_l), .hibyte(stack_l), $48, $8A, $39, .lobyte(stack_h), .hibyte(stack_h), $AA, $68, $C8, $84, .lobyte(sptr)
tpl_bit_or:      .byte 13, $19, .lobyte(stack_l), .hibyte(stack_l), $48, $8A, $19, .lobyte(stack_h), .hibyte(stack_h), $AA, $68, $C8, $84, .lobyte(sptr)
tpl_bit_exor:    .byte 13, $59, .lobyte(stack_l), .hibyte(stack_l), $48, $8A, $59, .lobyte(stack_h), .hibyte(stack_h), $AA, $68, $C8, $84, .lobyte(sptr)
tpl_shl8:        .byte 3, $AA, $A9, $00
tpl_inc:         .byte 24, $85, .lobyte(tmp1), $86, .lobyte(tmp1)+1, $A0, $00, $B1, .lobyte(tmp1), $18, $69, $01, $91, .lobyte(tmp1), $90, $07, $C8, $B1, .lobyte(tmp1), $69, $00, $91, .lobyte(tmp1), $A4, .lobyte(sptr)
tpl_dec:         .byte 24, $85, .lobyte(tmp1), $86, .lobyte(tmp1)+1, $A0, $00, $B1, .lobyte(tmp1), $18, $69, $FF, $91, .lobyte(tmp1), $B0, $07, $C8, $B1, .lobyte(tmp1), $69, $FF, $91, .lobyte(tmp1), $A4, .lobyte(sptr)
tpl_comp_0:      .byte 11, $C9, $00, $D0, $03, $8A, $F0, $04, $A9, $01, $A2, $00
tpl_l_not:       .byte 2, $49, $01
tpl_cret:        .byte 4, $4A, $B0, $01, $60
tpl_cnret:       .byte 4, $4A, $90, $01, $60
tpl_usr_param:   .byte 3, $48, $8A, $48
tpl_for_exit:    .byte 8, $E6, .lobyte(sptr), $E6, .lobyte(sptr), $E6, .lobyte(sptr), $A4, .lobyte(sptr)
tpl_gt:          .byte 27, $D9, .lobyte(stack_l), .hibyte(stack_l), $8A, $F9, .lobyte(stack_h), .hibyte(stack_h), $50, $04, $30, $04, $10, $07, $30, $05, $A9, $00, $AA, $F0, $04, $A9, $01, $A2, $00, $C8, $84, .lobyte(sptr)
tpl_lt:          .byte 28, $18, $F9, .lobyte(stack_l), .hibyte(stack_l), $8A, $F9, .lobyte(stack_h), .hibyte(stack_h), $50, $04, $30, $04, $10, $08, $30, $06, $A9, $01, $A2, $00, $F0, $03, $A9, $00, $AA, $C8, $84, .lobyte(sptr)
tpl_eq:          .byte 22, $D9, .lobyte(stack_l), .hibyte(stack_l), $D0, $0A, $8A, $59, .lobyte(stack_h), .hibyte(stack_h), $D0, $04, $A9, $01, $D0, $02, $A9, $00, $A2, $00, $C8, $84, .lobyte(sptr)
tpl_neq:         .byte 18, $D9, .lobyte(stack_l), .hibyte(stack_l), $D0, $06, $8A, $59, .lobyte(stack_h), .hibyte(stack_h), $F0, $02, $A9, $01, $A2, $00, $C8, $84, .lobyte(sptr)
tpl_svs_head:    .byte 2, $38, $ED
tpl_svs_mid:     .byte 2, $8A, $ED
tpl_avs_head:    .byte 2, $18, $6D
tpl_vfc_ad1:     .byte 1, $AD
tpl_vfc_bmi_neg: .byte 2, $30, $16
tpl_vfc_bmi_neg_v: .byte 2, $30, $18
tpl_vfc_a9:      .byte 1, $A9
tpl_vfc_a2:      .byte 1, $A2
tpl_vfc_ad:      .byte 1, $AD
tpl_vfc_ae:      .byte 1, $AE
tpl_vfc_cmp:     .byte 1, $CD
tpl_vfc_txa:     .byte 1, $8A
tpl_vfc_sbc:     .byte 1, $ED
tpl_vfc_bvc:     .byte 2, $50, $05
tpl_vfc_bmi_body: .byte 2, $30, $1C
tpl_vfc_bmi_body_v: .byte 2, $30, $1E
tpl_vfc_jmp:     .byte 1, $4C
tpl_vfc_bmi_back: .byte 2, $30, $FB
tpl_vfc_bpl_body: .byte 2, $10, $15
tpl_vfc_bpl_body_v: .byte 2, $10, $17
tpl_vfc_clc:     .byte 1, $18
tpl_vfc_bpl_ndone: .byte 2, $10, $05
tpl_vfc_bpl_back: .byte 2, $10, $FB
tpl_avs_sta:     .byte 1, $8D
tpl_avs_mid:     .byte 2, $8A, $6D
tpl_cmpv_save:   .byte 4, $85, .lobyte(tmp1), $86, .lobyte(tmp1)+1
tpl_cmpv_load:   .byte 1, $AD
tpl_cmpv_loadx:  .byte 1, $AE
tpl_cmpv_gt_tail: .byte 5, $C5, .lobyte(tmp1), $8A, $E5, .lobyte(tmp1)+1
tpl_cmpv_lt_tail: .byte 6, $18, $E5, .lobyte(tmp1), $8A, $E5, .lobyte(tmp1)+1
tpl_cjump:       .byte 4, $4A, $B0, $03, $4C
tpl_cnjump:      .byte 4, $4A, $90, $03, $4C
tpl_cjump_z:     .byte 8, $C9, $00, $D0, $06, $8A, $D0, $03, $4C
tpl_cjump_nz:    .byte 8, $C9, $00, $D0, $03, $8A, $F0, $03, $4C
tpl_cjump_byte_z:  .byte 5, $C9, $00, $D0, $03, $4C
tpl_cjump_byte_nz: .byte 5, $C9, $00, $F0, $03, $4C
tpl_eq_byte_tail: .byte 7, $D0, $04, $E0, $00, $F0, $03, $4C
tpl_ne_byte_tail: .byte 7, $D0, $07, $E0, $00, $D0, $03, $4C
tpl_eq_v_head:   .byte 1, $CD
tpl_eq_v_mid:    .byte 4, $D0, $06, $8A, $CD
tpl_eq_v_tail:   .byte 3, $F0, $03, $4C
tpl_ne_v_mid:    .byte 4, $D0, $09, $8A, $CD
tpl_ne_v_tail:   .byte 3, $D0, $03, $4C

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
