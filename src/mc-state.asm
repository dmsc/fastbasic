;
; Shared MC compiler state.
; ----------------------------------------------
;
; Keep the four heap-table boundary words contiguous and in this order:
; mc_ir_end, mc_ref_base, mc_label_order_base, mc_tables_end.

        .export         mc_num_reloc_labels
        .export         mc_reloc_base
        .export         mc_reloc_old_top
        .export         mc_laddr_start
        .export         mc_ref_count
        .export         mc_ref_limit
        .export         mc_label_limit
        .export         mc_extra_labels
        .export         mc_scan_end
        .export         mc_scan_target
        .export         mc_scan_patch
        .export         mc_scan_label
        .export         mc_scan_off
        .export         mc_ir_page
        .export         mc_ir_end
        .export         mc_target_base
        .export         mc_ref_base
        .export         mc_label_order_base
        .export         mc_tables_end
        .export         mc_total_bytes
        .export         mc_patch
        .export         mc_label_order_count
        .export         mc_global_labels
        .exportzp       mc_code_ptr
        .export         mc_code_base
        .export         mc_code_end
        .export         mc_out_max
        .export         mc_label_code
        .export         mc_ir_delta_pages
        .export         mc_final_pass
        .export         mc_cstr_start
        .export         mc_heap_page
        .export         mc_gen_err
        .export         mc_data_len
        .export         mc_data_map_count
        .export         mc_data_copy_len
        .export         mc_data_orig_len
        .export         mc_reloc_idx
        .export         mc_str_addr
        .export         mc_repl_arg
        .export         mc_err_kind
        .export         mc_usr_fix_lo
        .export         mc_usr_fix_hi

        .segment "BSS"
.ifdef FB_MC
; Number of DATA address words recorded by E_LABEL, the list base while
; parsing, and the saved memory top.
mc_num_reloc_labels: .res 1
mc_reloc_base: .res 2
mc_reloc_old_top: .res 2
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
mc_label_order_count: .res 1
.ifndef MC_WRITE_XEX
mc_global_labels: .res 1
.endif
; XEX generation state.  Kept unconditionally here; parse/dump builds simply
; do not use it.
mc_code_base:   .res    2
mc_code_end:    .res    2
mc_out_max:     .res    2
mc_label_code:  .res    2

mc_ir_delta_pages: .res 1
mc_final_pass:  .res    1
mc_cstr_start:  .res    2
mc_heap_page:   .res    1
mc_gen_err:     .res    1
mc_data_len:    .res    2
mc_data_map_count: .res 1
mc_data_copy_len: .res  2
mc_data_orig_len: .res  2
mc_reloc_idx:   .res    1
; Current CSTRING offset in the extracted data area; advanced in IR order.
mc_str_addr:    .res    2
mc_repl_arg:    .res    1
mc_err_kind:    .res    1
mc_usr_fix_lo:  .res    1
mc_usr_fix_hi:  .res    1

; mc_code_ptr is the staging pointer; mc_code_base is the final load address.
        .importzp       saddr
mc_code_ptr = saddr

