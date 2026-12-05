; Shared MC compiler definitions and low-memory layout.
; Included by the compiler driver and the compiler modules.
.ifndef MC_DEFS_INC
MC_DEFS_INC = 1

        .import         __DATA_RUN__, __DATA_SIZE__
        .import         bytecode_start
        .importzp       tmp1

; Generated DATA/CSTRING/code is staged at CODE, but loaded directly after the
; runtime.  The difference between staging and final addresses is constant.
MC_FINAL_DATA  = __DATA_RUN__ + __DATA_SIZE__
MC_FINAL_DELTA = MC_FINAL_DATA - bytecode_start

; Heap scratch below the moved IR: one code-offset word per label.
MC_LABEL_SIZE  = 512

        .include        "mc-scratch.inc"

; After parsing, the low scratch area holds the E_LABEL relocation list
; followed by the DATA address table.  While parsing, E_LABEL writes the list
; at the top of memory so no fixed BSS is needed.
mc_reloc_label_lo = MC_SCRATCH_BASE
mc_reloc_label_hi = MC_SCRATCH_BASE + 256
MC_DATA_TABLE     = MC_SCRATCH_BASE + 512
mc_data_src_lo    = MC_DATA_TABLE
mc_data_src_hi    = MC_DATA_TABLE + 64
mc_data_final_lo  = MC_DATA_TABLE + 128
mc_data_final_hi  = MC_DATA_TABLE + 192
.assert MC_DATA_TABLE + 256 = MC_SCRATCH_BASE + MC_SCRATCH_SIZE, lderror, "DATA table scratch size mismatch"

; Error messages for the compiler
MC_ERR_INTERNAL = 1
MC_ERR_TOO_LARGE = 3
MC_ERR_NESTED_USR = 6

.endif
