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
        .import         compiled_entry_lo, compiled_entry_hi
        .import         __RUNTIME_LOAD__, __INTERP_RUN__, __INTERP_SIZE__
        .import         __CODE_RUN__, __CODE_SIZE__
.ifdef MC_FILE_IO
        .import         mc_open_output, mc_close_output
.endif
        .importzp       tmp1, tmp2, tmp3

        .export         mc_write_xex

; XEX writer chunk counter.
mc_xex_end = tmp1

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
        cmp     #6
        beq     xex_error_nested_usr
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
        jmp     xex_error_msg
xex_error_nested_usr:
        lda     #<xex_nested_usr
        ldx     #>xex_nested_usr
xex_error_msg:
        jmp     EXE_PRINT_STR

; AX -> four-byte start/end address pair.
xex_write_header:
        ldy     #3
        sta     tmp1
        stx     tmp1+1
:       lda     (tmp1),y
        jsr     putc
        dey
        bpl     :-
        rts

xex_write_start:
.ifdef MC_FILE_IO
        jsr     mc_open_output
.endif

; Apply the output-only runtime values once, before the main chunk is copied.
; The patched routines are not used again by the compiler after codegen.
        lda     mc_heap_page
        sta     compiled_var_page
        lda     var_count
        sta     compiled_num_vars
        lda     mc_code_base
        sta     compiled_entry_lo
        lda     mc_code_base+1
        sta     compiled_entry_hi

        ; Main chunk: runtime followed by the contiguous output buffer.  The
        ; output buffer is staged at CODE but loads at MC_FINAL_DATA.
        lda     #<xex_main_header
        ldx     #>xex_main_header
        jsr     xex_write_header

        clc
        lda     mc_code_ptr
        adc     #<(MC_FINAL_DATA-bytecode_start-1)
        php
        jsr     putc
        plp
        lda     mc_code_ptr+1
        adc     #>(MC_FINAL_DATA-bytecode_start-1)
        jsr     putc

        ; Runtime image, including its DATA segment.
        lda     #>__RUNTIME_LOAD__
        sta     move_source+1
        ldy     #<__RUNTIME_LOAD__
        ldx     #<MC_FINAL_DATA
        lda     #>MC_FINAL_DATA
        jsr     xex_write_bytes

        ; DATA, CSTRINGs and generated code in one block.
        lda     #>bytecode_start
        sta     move_source+1
        ldy     #<bytecode_start
        ldx     mc_code_ptr
        lda     mc_code_ptr+1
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

; Copy from move_source to mc_xex_end.  Y stays zero; putc preserves Y.
xex_write_bytes:
        stx     mc_xex_end
        sta     mc_xex_end+1
        lda     #0
        sta     move_source
xex_bytes_loop:
        lda     (move_source),y
        jsr     putc
        iny
        bne     :+
        inc     move_source+1
:       cpy     mc_xex_end
        bne     xex_bytes_loop
        lda     move_source+1
        cmp     mc_xex_end+1
        bne     xex_bytes_loop
        rts

; Code-generation error messages in runtime counted-string format.
xex_internal:  .byte 15, "internal error", $9B
xex_too_large: .byte 18, "program too large", $9B
xex_fix_full:  .byte 23, "too many branch fixups", $9B
xex_nested_usr: .byte 24, "nested USR not supported", $9B

; Main and interpreter chunk headers.  DATA is part of the main chunk.
; This bytes are reversed to simplify writing
xex_main_header:   .dbyt __RUNTIME_LOAD__, $FFFF
xex_interp_header: .dbyt __INTERP_RUN__ + __INTERP_SIZE__ - 1, __INTERP_RUN__

.endif
