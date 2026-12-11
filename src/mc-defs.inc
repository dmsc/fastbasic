; Shared MC compiler definitions and low-memory layout.
; Included by the compiler driver and the compiler modules.
.ifndef MC_DEFS_INC
MC_DEFS_INC = 1

        .import         __DATA_RUN__, __DATA_SIZE__
        .import         bytecode_start

; Generated DATA/CSTRING/code is staged at CODE, but loaded directly after the
; runtime.  The difference between staging and final addresses is constant.
MC_FINAL_DATA  = __DATA_RUN__ + __DATA_SIZE__
MC_FINAL_DELTA = MC_FINAL_DATA - bytecode_start

; Heap scratch below the moved IR: one code-offset word per label.
MC_LABEL_SIZE  = 512

; After parsing, the low scratch area holds the E_LABEL relocation list
; followed by the DATA address table.  All MCSCRATCH areas overlap at the
; same start; mc-memory.asm emits this storage once and the other modules
; import it.
        .global         mc_reloc_label_lo, mc_reloc_label_hi
        .global         mc_data_src_lo, mc_data_src_hi
        .global         mc_data_final_lo, mc_data_final_hi

; Error messages for the compiler
MC_ERR_INTERNAL = 1
MC_ERR_TOO_LARGE = 3
MC_ERR_NESTED_USR = 6

.endif
