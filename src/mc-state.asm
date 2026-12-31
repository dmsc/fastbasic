;
; Shared MC compiler state.
; ----------------------------------------------
;
; Keep the heap-table boundary words and cached IR length contiguous in this
; order: mc_ir_end, mc_ref_base, mc_label_order_base, mc_tables_end,
; mc_w_ir_len.

        .include        "mc-defs.inc"

        .export         mc_err_too_large
        .export         mc_num_reloc_labels
        .export         mc_reloc_base
        .export         mc_reloc_old_top
        .export         mc_laddr_start
        .exportzp       mc_ref_count
        .exportzp       mc_ref_limit
        .exportzp       mc_ir_page
        .exportzp       mc_ir_end
        .exportzp       mc_target_base
        .exportzp       mc_ref_base
        .exportzp       mc_label_order_base
        .exportzp       mc_tables_end, mc_w_ir_len
        .exportzp       mc_patch
        .exportzp       mc_label_order_count
        .export         mc_global_labels
        .exportzp       mc_code_ptr, mc_data_len
        .exportzp       mc_err_kind, mc_final_pass
        .exportzp       mc_code_end, mc_label_code

        .segment "BSS"
; Number of DATA address words recorded by E_LABEL, the list base while
; parsing, and the saved memory top.
mc_num_reloc_labels: .res 1
mc_reloc_base: .res 2
mc_reloc_old_top: .res 2

; Saved start of the parser label-address table.  parse_eof advances
; laddr_buf to the end of the table, so the reader saves the start at EOF.
mc_laddr_start: .res    2
mc_global_labels: .res 1
; Code generation state is defined by the codegen modules, so parse-only
; builds do not reserve it.

; Label conversion state, in the extended zero page.
        .segment "MCZP_EXT": zeropage
; Layout pointers, recomputed after the analysis passes.
mc_code_end:    .res    2
mc_label_code:  .res    2
; Converted label tables, laid out directly after the IR:
;   targets: 3 bytes per label, indexed by label number
;            [offset lo, offset hi, kind]
;   refs:    3 bytes per reference, sorted by patch offset
;            [patch lo, patch hi, target label]
mc_ref_limit:   .res    2
mc_patch:       .res    2

; Compiler-only hot state, in the free ZP area after the runtime block and
; before the parser block.  It follows the walker state in MCZP.
        .segment "MCZP": zeropage
; Keep the four heap-table boundary words contiguous and in this order.
mc_ir_end:      .res    2
mc_ref_base:    .res    2
mc_label_order_base: .res 2
mc_tables_end:  .res    2
mc_w_ir_len:    .res    2
mc_target_base = mc_ir_end
; Page of the current IR base.  The IR starts page-aligned and may be moved
; to the top of RAM before code generation.
mc_ir_page:     .res    1
mc_ref_count:   .res    2
mc_err_kind:    .res    1
mc_final_pass:  .res    1
mc_label_order_count: .res 1

; mc_code_ptr is the staging pointer.
        .importzp       saddr, mem_end
mc_code_ptr = saddr
; DATA length is live only after label conversion, when mem_end is dead.
mc_data_len = mem_end

        .segment "MCGEN"
mc_err_too_large:
        lda     #MC_ERR_TOO_LARGE
        sta     mc_err_kind
        rts
