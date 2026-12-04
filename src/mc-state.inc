; Shared MC compiler state imports.
        .import         mc_num_reloc_labels
        .import         mc_reloc_base
        .import         mc_reloc_old_top
        .import         mc_laddr_start
        .import         mc_ref_count
        .import         mc_ref_limit
        .import         mc_label_limit
        .import         mc_extra_labels
        .import         mc_scan_end
        .import         mc_scan_target
        .import         mc_scan_patch
        .import         mc_scan_label
        .import         mc_scan_off
        .import         mc_ir_page
        .import         mc_ir_end
        .import         mc_target_base
        .import         mc_ref_base
        .import         mc_label_order_base
        .import         mc_tables_end
        .import         mc_total_bytes
        .import         mc_patch
        .import         mc_label_order_count
        .import         mc_global_labels
        .import         mc_code_ptr
        .import         mc_code_base
        .import         mc_code_end
        .import         mc_out_max
        .import         mc_label_code
        .import         mc_ir_delta_pages
        .import         mc_final_pass
        .import         mc_cstr_start
        .import         mc_heap_page
        .import         mc_gen_err
        .import         mc_data_len
        .import         mc_data_map_count
        .import         mc_data_copy_len
        .import         mc_data_orig_len
        .import         mc_reloc_idx
        .import         mc_str_addr
        .import         mc_repl_arg
        .import         mc_err_kind
        .import         mc_usr_fix_lo
        .import         mc_usr_fix_hi

; Conversion-only target size; mc_scan_end is not live until add_local_labels.
mc_target_bytes = mc_scan_end
