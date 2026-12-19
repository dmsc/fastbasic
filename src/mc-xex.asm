; mc-xex.asm: write the generated program as an XEX file
; ------------------------------------------------------
;
; The runtime image is written first, followed by the contiguous
; DATA/CSTRING/generated-code block, then the small interpreter chunk at $0080.

.ifdef MC_WRITE_XEX
.include "mc-defs.inc"

        .importzp       mc_code_ptr, mc_data_len
        .importzp       IOERROR

        .importzp       var_count
        .import         compiled_var_page, compiled_num_vars
        .import         compiled_entry_lo, compiled_entry_hi
        .import         __RUNTIME_LOAD__, __INTERP_RUN__, __INTERP_SIZE__
        .import         mc_open_output, mc_close_output
        .importzp       mc_heap_page

        .export         mc_write_xex

        .include "atari.inc"
        .segment "MCGEN"

        .assert __RUNTIME_LOAD__ = $2000, error, "MC runtime must start at $2000"
        .assert MC_FINAL_DATA <= bytecode_start, error, "MC runtime data overlaps code"

; Main and interpreter chunk headers.  DATA is part of the main chunk.
xex_main_header:   .word $FFFF, __RUNTIME_LOAD__, 0
xex_interp_header: .word __INTERP_RUN__, __INTERP_RUN__ + __INTERP_SIZE__ - 1

; Write the runtime chunk and the generated code chunk through one bulk CIOV
; PUTCHR per XEX chunk.
mc_write_xex:
        jsr     mc_open_output

; Apply the output-only runtime values once, before the main chunk is copied.
; The patched routines are not used again by the compiler after codegen.
        lda     mc_heap_page
        sta     compiled_var_page
        lda     var_count
        sta     compiled_num_vars
        clc
        lda     mc_data_len
        adc     #<MC_FINAL_DATA
        sta     compiled_entry_lo
        lda     mc_data_len+1
        adc     #>MC_FINAL_DATA
        sta     compiled_entry_hi

        ; Main chunk: runtime followed by the contiguous output buffer.  The
        ; output buffer is staged at CODE but loads at MC_FINAL_DATA.
        clc
        lda     mc_code_ptr
        adc     #<(MC_FINAL_DATA-bytecode_start-1)
        sta     xex_main_header+4
        lda     mc_code_ptr+1
        adc     #>(MC_FINAL_DATA-bytecode_start-1)
        sta     xex_main_header+5

        ; DATA, CSTRINGs and generated code in one block: patch its length.
        sec
        lda     mc_code_ptr
        sbc     #<bytecode_start
        sta     xex_len_lo+2
        lda     mc_code_ptr+1
        sbc     #>bytecode_start
        sta     xex_len_hi+2

        ; mc_open_output leaves X=$10 for IOCB #1; CIOV preserves it and
        ; returns the write status in Y.
        lda     #PUTCHR
        sta     ICCOM+$10
        ldy     #5
xex_chunk_loop:
        tya
        pha
        lda     xex_start_lo-1,y
        sta     ICBAL+$10
        lda     xex_start_hi-1,y
        sta     ICBAH+$10
        lda     xex_len_lo-1,y
        sta     ICBLL+$10
        lda     xex_len_hi-1,y
        sta     ICBLH+$10
        jsr     CIOV
        sty     IOERROR
        pla
        tay
        dey
        bne     xex_chunk_loop
        jmp     mc_close_output

; Chunk descriptors in reverse write order, Y counts down from 5.
xex_start_lo:
        .byte <__INTERP_RUN__, <xex_interp_header, <bytecode_start
        .byte <__RUNTIME_LOAD__, <xex_main_header
xex_start_hi:
        .byte >__INTERP_RUN__, >xex_interp_header, >bytecode_start
        .byte >__RUNTIME_LOAD__, >xex_main_header
xex_len_lo:
        .byte <__INTERP_SIZE__, 4, 0
        .byte <(MC_FINAL_DATA - __RUNTIME_LOAD__), 6
xex_len_hi:
        .byte >__INTERP_SIZE__, 0, 0
        .byte >(MC_FINAL_DATA - __RUNTIME_LOAD__), 0

.endif
