; MC compiler memory placeholder.
;
; The native compiler does not use the BYTECODE segment; it is optional and
; provided by generated MC programs.
;
; HEAP must exist so the linker defines __HEAP_RUN__/__HEAP_SIZE__.  The
; compiler has no variables of its own, so an empty segment is enough; the
; parser uses the page-aligned HEAP start as its IR heap.
;
        .include "mc-defs.inc"

; Emits the label/data-table storage only in this object.
        .segment "MCSCRATCH_LTAB"
mc_reloc_label_lo:      .res    $100
mc_reloc_label_hi:      .res    $100
mc_data_src_lo:         .res    $40
mc_data_src_hi:         .res    $40
mc_data_final_lo:       .res    $40
mc_data_final_hi:       .res    $40

        .segment "HEAP"
