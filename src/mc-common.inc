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

; mc-common.inc: shared MC compiler definitions
; -----------------------------------------------
;
; Included by both the file front end and the streaming front end.

        .export         mc_next_line, mc_compiler_start
        .import         parser_start, parser_alloc_init
        .import         putc, EXE_END
        .import         EXE_PRINT_STR, EXE_INT_STR
        .import         __HEAP_RUN__
        .importzp       buf_ptr, end_ptr, saved_cpu_stack
        .importzp       opos, var_count, label_count, linenum, bpos, bmax, prog_ptr
        .importzp       var_buf, var_ptr, label_buf, laddr_buf, mem_end, reloc_addr
        .importzp       TOK_DATA, TOK_CSTRING
        .import         mc_sort_label_order
        .import         mc_convert_labels, mc_add_local_labels, mc_reloc_copy
.ifdef MC_WRITE_XEX
        .import         bytecode_start
        .import         mc_write_xex
        .import         mc_move_ir_to_top, mc_extract_data, mc_patch_data
        .import         mc_move_ir_to_data_end, mc_move_ir_to_top_final
        .import         mc_extract_cstrings
        .import         mc_gen_code, mc_finish_layout
        .import         start, compiled_var_page, compiled_num_vars
        .import         compiled_code_lo, compiled_code_hi
        .import         compiled_entry_lo, compiled_entry_hi
        .import         __RUNTIME_LOAD__
        .import         __DATA_RUN__, __DATA_SIZE__
        .import         __INTERP_RUN__, __INTERP_SIZE__
        .import         __CODE_RUN__, __CODE_SIZE__
        .import         __MCTPL_RUN__, __MCTPL_SIZE__
        .import         __MCGEN_RUN__, __MCGEN_SIZE__
        .import         __BSS_RUN__, __BSS_SIZE__


.assert bytecode_start = __CODE_RUN__, lderror, "bytecode_start must start CODE"
.assert __MCTPL_RUN__ + __MCTPL_SIZE__ <= __MCGEN_RUN__, lderror, "MCGEN must follow MCTPL"
.assert __MCGEN_RUN__ + __MCGEN_SIZE__ <= __BSS_RUN__, lderror, "BSS must follow MCGEN"
.assert __BSS_RUN__ + __BSS_SIZE__ <= __CODE_RUN__, lderror, "CODE must follow BSS"
.assert __CODE_RUN__ + __CODE_SIZE__ <= __HEAP_RUN__, lderror, "HEAP must follow CODE"
.assert __HEAP_RUN__ >= __BSS_RUN__ + __BSS_SIZE__, lderror, "HEAP overlaps BSS"
.assert <__HEAP_RUN__ = 0, lderror, "IR heap must be page aligned"
.assert <MC_LABEL_SIZE = 0, lderror, "label scratch must be page aligned"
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
        .import         mc_tok_tab_l, mc_tok_tab_h
        .importzp       TOK_USR_ADDR, TOK_USR_CALL
.ifdef FASTBASIC_FP
        .importzp       TOK_FLOAT
        .import         mc_fp_const
.endif
        .import         mc_repl_tab_l, mc_repl_tab_h
        .importzp       sptr, saddr, move_dest
        .import         move_up, move_dwn
        .import         mc_walk_first, mc_walk_next
        .importzp       mc_w_tok, mc_w_ptr
        .importzp       mc_w_label
        .importzp       mc_w_off
        .include        "mc-walker.inc"
.endif
        .import         mc_tok_class, mc_lay_size, mc_lay_label
        .import         mc_peep_run, mc_rebuild_refs, mc_remove_unused_labels
        .import         mc_const_prop, mc_remove_saddr_saves
        .import         mc_for_rewrite
.ifdef MC_DEBUG
        .import         mc_debug_convert, mc_debug_after_passes
.endif
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest

        .include        "atari.inc"
        .include        "mc-scratch.inc"
        .include        "mc-defs.inc"
        .include        "mc-state.inc"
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

        .segment "MCGEN"
