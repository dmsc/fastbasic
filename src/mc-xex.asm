; mc-xex.asm: write the generated program as an XEX file
; ------------------------------------------------------
;
; The runtime image is written first, followed by the contiguous
; DATA/CSTRING/generated-code block, then the small interpreter chunk at $0080.

.ifdef MC_WRITE_XEX
.include "mc-defs.inc"
.include "mc-state.inc"

        .import         putc
        .import         EXE_PRINT_STR
        .importzp       var_count
        .importzp       move_source
        .import         compiled_var_page, compiled_num_vars
        .import         compiled_code_lo, compiled_code_hi
        .import         compiled_entry_lo, compiled_entry_hi
        .import         __RUNTIME_LOAD__, __INTERP_RUN__, __INTERP_SIZE__
        .import         __CODE_RUN__, __CODE_SIZE__
.ifdef MC_FILE_IO
        .import         mc_open_output, mc_close_output
.endif
        .importzp       tmp1, tmp2, tmp3

        .export         mc_write_xex

        .segment "MCGEN"

; Write the runtime chunk and the generated code chunk.
mc_write_xex:
        .assert __RUNTIME_LOAD__ = $2000, error, "MC runtime must start at $2000"
        .assert MC_FINAL_DATA <= bytecode_start, error, "MC runtime data overlaps code"
        lda     mc_gen_err
        beq     xex_write_start
        lda     mc_err_kind
        cmp     #1
        beq     xex_error_internal
        cmp     #5
        beq     xex_error_fixfull
        lda     #<xex_too_large
        ldx     #>xex_too_large
        jmp     xex_error_msg
xex_error_internal:
        lda     #<xex_internal
        ldx     #>xex_internal
        jmp     xex_error_msg
xex_error_fixfull:
        lda     #<xex_fix_full
        ldx     #>xex_fix_full
xex_error_msg:
        jmp     EXE_PRINT_STR

; AX -> four-byte start/end address pair.
xex_write_header:
        sta     tmp1
        stx     tmp1+1
        ldy     #0
:       lda     (tmp1),y
        jsr     putc
        iny
        cpy     #4
        bne     :-
        rts

; Apply the output-only runtime values once, before the main chunk is copied.
; The patched routines are not used again by the compiler after codegen.
xex_patch_runtime:
        lda     mc_heap_page
        sta     compiled_var_page
        lda     var_count
        sta     compiled_num_vars
        lda     mc_code_base
        sta     compiled_code_lo
        sta     compiled_entry_lo
        lda     mc_code_base+1
        sta     compiled_code_hi
        sta     compiled_entry_hi
        rts

xex_write_start:
.ifdef MC_FILE_IO
        jsr     mc_open_output
.endif
        jsr     xex_patch_runtime

        ; Only the first chunk needs the $FFFF separator.  The main chunk is
        ; first because the loader uses the first load address as run address.
        lda     #$FF
        jsr     putc
        lda     #$FF
        jsr     putc

        ; Main chunk: runtime followed by the contiguous output buffer.  The
        ; output buffer is staged at CODE but loads at MC_FINAL_DATA.
        sec
        lda     mc_code_ptr
        sbc     #<bytecode_start
        sta     tmp2
        lda     mc_code_ptr+1
        sbc     #>bytecode_start
        sta     tmp3
        clc
        lda     #<MC_FINAL_DATA
        adc     tmp2
        sta     xex_main_header+2
        lda     #>MC_FINAL_DATA
        adc     tmp3
        sta     xex_main_header+3
        lda     xex_main_header+2
        bne     :+
        dec     xex_main_header+3
:       dec     xex_main_header+2
        lda     #<xex_main_header
        ldx     #>xex_main_header
        jsr     xex_write_header

        ; Runtime image, including its DATA segment.
        lda     #<__RUNTIME_LOAD__
        sta     move_source
        lda     #>__RUNTIME_LOAD__
        sta     move_source+1
        lda     #<(MC_FINAL_DATA - __RUNTIME_LOAD__)
        sta     mc_xex_left
        lda     #>(MC_FINAL_DATA - __RUNTIME_LOAD__)
        sta     mc_xex_left+1
        jsr     xex_write_bytes

        ; DATA, CSTRINGs and generated code in one block.
        lda     #<bytecode_start
        sta     move_source
        lda     #>bytecode_start
        sta     move_source+1
        lda     tmp2
        sta     mc_xex_left
        lda     tmp3
        sta     mc_xex_left+1
        jsr     xex_write_bytes

        ; Interpreter chunk at $0080.
        lda     #<xex_interp_header
        ldx     #>xex_interp_header
        jsr     xex_write_header
        ldy     #0
xex_interp_loop:
        lda     __INTERP_RUN__,y
        jsr     putc
        iny
        cpy     #<__INTERP_SIZE__
        bne     xex_interp_loop

xex_done:
.ifdef MC_FILE_IO
        jmp     mc_close_output
.else
        rts
.endif

; Copy mc_xex_left bytes from move_source.  Y stays zero; putc preserves Y.
xex_write_bytes:
        ldy     #0
xex_bytes_loop:
        lda     (move_source),y
        jsr     putc
        inc     move_source
        bne     :+
        inc     move_source+1
:       lda     mc_xex_left
        bne     :+
        dec     mc_xex_left+1
:       dec     mc_xex_left
        lda     mc_xex_left
        ora     mc_xex_left+1
        bne     xex_bytes_loop
        rts

; Code-generation error messages in runtime counted-string format.
xex_internal:  .byte 15, "internal error", $9B
xex_too_large: .byte 18, "program too large", $9B
xex_fix_full:  .byte 23, "too many branch fixups", $9B

; Main and interpreter chunk headers.  DATA is part of the main chunk.
xex_main_header:   .word __RUNTIME_LOAD__, 0
xex_interp_header: .word __INTERP_RUN__, __INTERP_RUN__ + __INTERP_SIZE__ - 1

.endif
