# Native compiler state map

This is a lifetime map for the state used by the Atari-hosted MC compiler
(`FBC.COM`/`FBCI.COM`).  It is a planning aid for finding reusable zero-page
and BSS locations; it is not a linker map.  The host compiler keeps its state
in C++ objects and is not covered here.

The phase codes below are used in the lifetime tables.  A range such as
`L..G` includes every phase from `L` through `G`.

| Code | Phase | Main routines |
|:--|:--|:--|
| `P` | Parse | `parser_start`, `mc_next_line` |
| `R` | Relocation copy | `mc_reloc_copy` |
| `L` | Label conversion | `mc_convert_labels`, `mc_add_local_labels`, `mc_sort_label_order` |
| `D` | DATA layout | `mc_move_ir_to_top`, `mc_extract_data`, `mc_patch_data`, `mc_move_ir_to_data_end` |
| `C` | Constant propagation | `mc_const_prop` |
| `H` | Peephole | `mc_peep_run` |
| `S` | SADDR removal | `mc_remove_saddr_saves` |
| `F` | FOR rewrite | `mc_for_rewrite` |
| `B` | Label/ref cleanup | `mc_rebuild_refs`, `mc_remove_unused_labels` |
| `T` | CSTRING extraction | `mc_extract_cstrings` |
| `G` | Code generation | `mc_gen_code` (both passes), `mc_finish_layout` |
| `X` | XEX output | `mc_write_xex` |

`R`, `D`, `T`, `G`, and `X` are part of the native XEX path; `R` and `D`
also run in the streaming parse/dump tools.  `B` and the whole native
pipeline are Atari-hosted-compiler specific.

The live ranges are conservative: a range also covers helpers that use a
pointer indirectly.  When in doubt, check the routines listed in the phase
table before reusing a location.

## Zero-page areas

Current native-compiler layout:

| Area | Addresses | Contents |
|:--|:--|:--|
| `RTZP` | `$008A-$009F` | runtime state and aliases |
| `MCZP` | `$00A0-$00BB` | walker and shared pass state |
| `IDEZP` | `$00BC-$00D2` | parser state |
| `MCZP_FOR` | `$00D3` | FOR-pass value token |
| `ZPEXT` (`MCZP_EXT`) | `$00D4-$00F1` | post-parse state |
| `ZPEXT2` (`MCZP_EXT2`) | `$00F5-$00FF` | post-parse state |

`$00F2-$00F4` is reserved for the parser: `CIX` and `INBUFF`.

Do not put parser-live state in `$00D4-$00FF`.  FP builds call `AFP` while
parsing floating-point literals, and the Atari math pack uses the same
registers (`FR0`, `FRE`, `FR1`, `FR2`, and the temporary/pointer bytes).
Only state whose lifetime starts after the parse is safe there.

## Front end and parser state

| State | Storage | Live | Notes |
|:--|:--|:--|:--|
| `mc_buf` source-line buffer | `MCSCRATCH_CP+$200` | `P` | Overlaps the DATA table; parsing finishes before DATA extraction. |
| `mc_io_error` (= `mc_w_tok`) | MCZP | `P` | Source-reader I/O error flag; overlaid with the walker token in `D..G`. |
| `name`, `var`, `len`, `search_count`, `save_x` | `IDEZP` | `P` | Parser name search.  Overlaid by pass state in `C..F`. |
| `pptr`, `pptr_hi` | `IDEZP` | `P` | Parser byte pointer.  Overlaid by `mc_m_last` in `H`. |
| `loop_sp`, `var_sp` | `IDEZP` | `P` | Parser stacks.  Overlaid by COLOR state in `H`. |
| `laddr_search_num` | `IDEZP` | `P` | Parser label search.  Overlaid by `mc_sv_next` in `H`. |
| `mc_parser_reloc` | `IDEZP` | `H` | Two-byte parser scratch slot reserved in MC builds (the `reloc_addr` slot in bytecode builds); holds IOCH state in `H`. |
| `buf_ptr` | `IDEZP` | `P`, `H`, `S` | Source buffer pointer; `m_ptr` in `H`, SADDR counters in `S`. |
| `bmax`, `parse_err` | `IDEZP` | `P`, `S` | `bmax` is also kept for the error column. |
| `end_ptr` .. `mem_end` | RTZP tail | `P`, `L` | Parser pointers; label conversion resets them. |
| `mc_laddr_start` | BSS | `P`, `L` | Saved start of the parser label-address table. |
| `mc_num_reloc_labels` | BSS | `P`, `D` | Number of `E_LABEL` relocation words. |
| `mc_reloc_base`, `mc_reloc_old_top` | BSS | `P`, `R` | Relocation-list source and saved memory top. |

## Labels, tables, and layout

| State | Storage | Live | Notes |
|:--|:--|:--|:--|
| `mc_ir_page` | MCZP | `P`, `D..G` | Page of the current IR base; initialized before parsing. |
| `mc_ir_end`, `mc_target_base`, `mc_ref_base` | MCZP | `L..G` | IR and table boundaries. |
| `mc_label_order_base`, `mc_tables_end` | MCZP | `L..G` | Label-order and end-of-tables pointers. |
| `mc_ref_limit` | `MCZP_EXT` | `L..B` | Reference-table limit. |
| `mc_ref_count` | MCZP | `H..B` | Current reference count during rebuild/cleanup. |
| `mc_patch` | `MCZP_EXT` | `L` | Patch cursor used while converting labels. |
| `mc_label_order_count` | MCZP | `L..B` | Number of entries in the label-order list. |
| `mc_scan_target` | `MCZP_EXT` | `L` | Current target-table scan pointer. |
| `mc_total_bytes` | `MCZP_EXT2` | `L` | Size of the converted tables. |
| `mc_sort_i` | MCZP | `L`, `D` | Insertion-sort index; reused as the DATA map count in `D`. |
| `mc_sort_j` | MCZP | `L` | Insertion-sort scratch slot; comparison temp uses `tmp2`. |
| `mc_data_copy_len` | `MCZP_EXT` | `D` | Size moved with the IR. |
| `mc_out_max` | `MCZP_EXT2` | `D` | Output limit. |
| `mc_ir_delta_pages` | `MCZP_EXT` | `D` | IR page delta. |
| `mc_code_end`, `mc_label_code` | `MCZP_EXT` | `D..G` | Final code limits and code-offset table. |
| `mc_reloc_label_lo/hi`, `mc_data_src_*`, `mc_data_final_*` | `MCSCRATCH_LTAB` | `R`, `D` | Relocation list and DATA address tables. |
| `mc_err_kind` | MCZP | `D..G` | Data-extraction and code-generation errors. |
| `mc_parser_zp` as CSTRING start | IDEZP | `T..G` | Start of the extracted CSTRING area; parser/peephole state is dead after the passes. |
| `mc_str_addr` | `MCZP_EXT2` | `T..G` | Current CSTRING offset. |
| `mc_global_labels` | BSS | `L` | Saved by label conversion for the stream report. |

## Analysis-pass state

| State | Storage | Live | Notes |
|:--|:--|:--|:--|
| `mc_m_op`, `mc_m_op_hi` | MCZP | `C`, `H` | Constant-propagation prefix/previous token and peephole matcher pointer. |
| `mc_m_op`, `mc_m_op_hi` as `mc_ref_patch` | MCZP | `B` | Rebuild-refs patch offset. |
| `mc_m_op`, `mc_m_op_hi` as `mc_heap_page`, `mc_usr_depth` | MCZP | `G` (`mc_heap_page` also `X`) | Reused for code generation after the peephole pass. |
| `mc_sort_i`, `mc_sort_j` as `mc_m_caps`, `mc_m_rep_left` | MCZP | `H` | Label-order sort scratch, dead after DATA extraction. |
| `mc_code_ptr` as `mc_m_old_end` | RTZP | `H` | Code-generation pointer reused by apply-rule. |
| `mc_final_pass` as `mc_phase_changed` | MCZP | `H` | Pass selector reused during peephole. |
| `mc_total_bytes` as `mc_ret_label`, `mc_ret_new` | `MCZP_EXT2` | `H` | Conversion size reused by retarget helpers. |
| `mc_scan_target` as `mc_main_phase`, `mc_phase` | `MCZP_EXT` | `H` | Conversion scan pointer reused for phase state. |
| `mc_patch` as `mc_m_span_term`, `mc_m_span_pending`, `mc_group_changed` | `MCZP_EXT` | `H` | Patch cursor reused for span/group state. |
| `mc_ref_count` as `mc_bucket_end` | MCZP | `H` | Current rule-bucket end pointer during peephole; rebuild-refs reinitializes the word. |
| `mc_m_end`, `mc_m_new_len` | parser scratch | `C..F` | Replacement span bounds. |
| `mc_new_ir` | `mc-peep` BSS | `C..F` | Replacement byte buffer. |
| `mc_m_pat`, `mc_m_rule`, `mc_m_flags`, `mc_m_tmp` | parser scratch | `H` | Matcher state. |
| `mc_m_last`, `mc_sv_next` | parser scratch | `H` | Walker save/restore state. |
| `mc_state_color*`, `mc_state_ioch*` | parser scratch | `H` | Statement-local COLOR/IOCH tracking; IOCH is four bytes above COLOR and shares update tails. |
| Peephole arrays | `mc-peep` BSS | `H` | Capture kind/length and the rewrite buffer. |
| FOR pass aliases | MCZP/RTZP | `F` | `marker`=`mc_scan_target`, `next_off`=`mc_patch`, `test_off`=`mc_ref_count`, `exit_off`=`mc_sort_i/j`, `exit_label`=`mc_final_pass`. |
| `mc_cap_lo`, `mc_cap_hi` | `MCZP_EXT` | `H` | Captured operand low/high bytes. |
| `mc_m_span_start`, `mc_m_span_end`, `mc_m_delta` | `MCZP_EXT2` | `H` | Captured span bounds and rewrite delta. |
| CP flags/values | `MCSCRATCH_CP` | `C` | 3 x 256 bytes. |
| SADDR deletion/live stacks | `MCSCRATCH_SADDR` | `S` | 256 + 128 bytes. |
| FOR cleanup/rewrite state | parser ZP + `MCSCRATCH_FOR` | `F` | Per-candidate scalars reuse dead parser bytes (BC..C1, C5); only the 64-byte cleanup offset list is in `MCSCRATCH_FOR`; `mc_for_value_tok` is in `MCZP_FOR` (`$D3`). |
| `mc_for_value_tok` | `MCZP_FOR` (`$D3`) | `F` | Init value token saved before the rewrite. |

## Code generation and output

| State | Storage | Live | Notes |
|:--|:--|:--|:--|
| Walker state `mc_w_*` | MCZP | `D..G` | Token stream position and current item. |
| `mc_data_len` (`mem_end`) | RTZP tail | `D..G`, `X` | DATA/CSTRING staging length; reinitialized in `D`; also gives the generated code load address. |
| `mc_code_ptr` (`saddr`) | RTZP | `G`, `X` | Staging output pointer. |
| `mc_final_pass` | MCZP | `G` | Selects first or final generation pass. |

## Overlaid locations

All `MCSCRATCH_*` memory areas start at `$0400`; the linker keeps the
segments overlapping and rejects a segment that exceeds its area.

| Location | Live use | Reused by |
|:--|:--|:--|
| `MCSCRATCH_LTAB` `$0400-$06FF` | `R`, `D` | `MCSCRATCH_CP` in `C`, `MCSCRATCH_SADDR` in `S`, `MCSCRATCH_FOR` in `F` |
| `$0600-$06FF` (`MCSCRATCH_LTAB+$200`) | `mc_buf` in `P` | DATA address table in `D` |
| `IDEZP` `name..save_x` | parser name search in `P` | `mc_m_end`/`mc_m_new_len`/`mc_m_pat` state in `C..F` |
| `IDEZP` `pptr`, `pptr_hi` | parser pointer in `P` | `mc_m_last` in `H` |
| `IDEZP` `loop_sp`, `var_sp` | parser stacks in `P` | COLOR state in `H` |
| `IDEZP` `mc_parser_reloc`, `laddr_search_num` | reserved parser scratch and label search | IOCH/`mc_sv_next` state in `H` |
| `IDEZP` `buf_ptr` | source reader in `P` | `m_ptr` in `H`, SADDR state in `S` |
| `IDEZP` `bmax`, `parse_err` | parser state in `P` | SADDR overflow/live state in `S` |
| MCZP `mc_m_op`, `mc_m_op_hi` | `C`, `H` | `mc_ref_patch` in `B`; `mc_heap_page`, `mc_usr_depth` in `G` |
| MCZP `mc_w_tok` | `mc_io_error` in `P` | walker token in `D..G` |
| MCZP `mc_sort_i`, `mc_sort_j` | `L`, `D`, `B` | `mc_m_caps`, `mc_m_rep_left` in `H`; FOR `exit_off` in `F` |
| RTZP `mc_code_ptr` | `G`, `X` | `mc_m_old_end` in `H` |
| MCZP `mc_final_pass` | `G` | `mc_phase_changed` in `H`; FOR `exit_label` in `F` |
| `MCZP_EXT2` `mc_total_bytes` | `L` | `mc_ret_label`, `mc_ret_new` in `H` |
| `MCZP_EXT` `mc_scan_target` | `L` | `mc_main_phase`, `mc_phase` in `H`; FOR `marker` in `F` |
| `MCZP_EXT` `mc_patch` | `L` | `mc_m_span_term`, `mc_m_span_pending`, `mc_group_changed` in `H`; FOR `next_off` in `F` |
| MCZP `mc_ref_count` | `H..B` | FOR `test_off` in `F` |
| `$D4-$F1` (`MCZP_EXT`) | post-parse passes | `mc_mul3_tmp`, capture arrays, conversion/layout limits, `mc_scan_target` |
| `$F5-$FF` (`MCZP_EXT2`) | post-parse passes | span/delta, conversion size, CSTRING offset, output limit |
| RTZP `mem_end` | parser memory end in `P`, `L` | `mc_data_len` in `D..G` |
| RTZP `saddr` | runtime scratch | `mc_code_ptr` in `G`, `X` |

When adding new state, prefer module-local BSS if only one phase or one module
uses it.  For hot shared state, look for a location above that is dead for the
entire new lifetime, and keep the corresponding phase table updated.
