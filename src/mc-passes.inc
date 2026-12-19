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

; mc-passes.inc: shared analysis passes
; -----------------------------------------

        .importzp       mc_err_kind
.ifdef MC_WRITE_XEX
        .include        "mc-defs.inc"
        .import         mc_reloc_copy
        .import         mc_move_ir_to_top, mc_extract_data, mc_patch_data
        .import         mc_move_ir_to_data_end
.endif
.ifdef MC_DEBUG
        .import         mc_debug_convert
.endif
        .import         mc_convert_labels, mc_add_local_labels, mc_sort_label_order
        .import         mc_peep_run, mc_rebuild_refs, mc_remove_unused_labels
.ifdef MC_RUN_PASSES
        .import         mc_const_prop, mc_remove_saddr_saves, mc_for_rewrite
.endif

        ; Keep the DATA relocation list below the IR.
.ifdef MC_WRITE_XEX
        jsr     mc_reloc_copy
.endif

        ; Convert the parser's absolute label-address list into compact
        ; relative target/reference tables.
.ifdef MC_DEBUG
        jsr     mc_debug_convert
.endif
        jsr     mc_convert_labels
        bcs     mc_nomem_jmp
        jsr     mc_add_local_labels
        bcc     :+
mc_nomem_jmp:
        jmp     mc_nomem
:       jsr     mc_sort_label_order
.ifdef MC_WRITE_XEX
        ; Move the IR to the top first, then use the freed area below it as
        ; one contiguous DATA/CSTRING/code buffer.  DATA extraction and
        ; address patching must run before the FOR pass: NUM operands still
        ; hold absolute IR addresses and FOR can move DATA blocks.
        jsr     mc_move_ir_to_top
        bcs     move_ir_error
.ifdef MC_DEBUG_ZERO_CODE
        jsr     mc_debug_zero_code
.endif
        jsr     mc_extract_data
        lda     mc_err_kind
        bne     mc_data_error
        jsr     mc_patch_data
        ; Put the IR just after the extracted DATA; the space above it is
        ; available for peephole growth.
        jsr     mc_move_ir_to_data_end
        bcc     :+
move_ir_error:
        lda     #MC_ERR_TOO_LARGE
        sta     mc_err_kind
        bne     mc_data_error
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
        bcs     mc_nomem_jmp
        jsr     mc_remove_unused_labels

.ifdef MC_DEBUG_ZERO_CODE
        .import         __CODE_RUN__, __CODE_SIZE__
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
