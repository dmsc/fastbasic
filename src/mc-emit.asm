; mc-emit.asm: low-level machine-code emitter
; -------------------------------------------------
;
; Emits bytes and operands into the staging buffer, expands token templates,
; and implements the operand replacement callbacks used by the generated
; template tables.

.ifdef MC_WRITE_XEX
.include "mc-defs.inc"
.include "mc-walker.inc"

        .importzp       mc_code_ptr, mc_err_kind

        .import         mc_tok_tab_l, mc_tok_tab_h
        .import         mc_repl_tab_l, mc_repl_tab_h
        .import         bytecode_start
        .importzp       TOK_USR_ADDR, TOK_USR_CALL
.ifdef FASTBASIC_FP
        .importzp       TOK_FLOAT
        .import         mc_fp_const
.endif
        .importzp       sptr, saddr
        .import         move_up, move_dwn
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest

        .export         mc_emit_code, mc_emit_code_2, mc_emit_template
        .export         mc_label_code_ptr
        .export         mc_repl_byte, mc_repl_lo, mc_repl_hi, mc_repl_word
        .export         mc_repl_lo_reloc, mc_repl_hi_reloc, mc_repl_word_reloc
        .export         mc_repl_label
        .export         mc_repl_var_lo, mc_repl_var_hi, mc_repl_var_lo_p1
        .export         mc_repl_var_addr, mc_repl_var_addr_p1
        .import         mc_add_fix
        .importzp       mc_code_end, mc_label_code
        .importzp       mc_heap_page
        .export         mc_err_too_large

        .segment "MCZP_EXT": zeropage
mc_repl_arg:    .res    1

        .segment "MCGEN"

mc_emit_code_2:
        jsr     mc_emit_code
        txa

mc_emit_code:
        ldy     mc_err_kind
        bne     mc_emit_full_done
        ; Check mc_code_ptr >= mc_code_end before storing.
        ldy     mc_code_ptr+1
        cpy     mc_code_end+1
        bcc     mc_emit_store
        bne     mc_emit_full
        ldy     mc_code_ptr
        cpy     mc_code_end
        bcs     mc_emit_full
mc_emit_store:
        ldy     #0
        sta     (mc_code_ptr),y
        inc     mc_code_ptr
        bne     :+
        inc     mc_code_ptr+1
:       rts
mc_emit_full:
        lda     #MC_ERR_TOO_LARGE
        sta     mc_err_kind
mc_emit_full_done:
        rts

; A = label number; tmp1 = address of its 2-byte code offset.
mc_label_code_ptr:
        asl
        sta     tmp1
        lda     #0
        rol
        sta     tmp2
        ;clc    C=0 from above
        lda     mc_label_code
        adc     tmp1
        sta     tmp1
        lda     mc_label_code+1
        adc     tmp2
        sta     tmp1+1
        rts

; Emit a template.  A/X = address; the first byte is the data length and the
; following bytes are emitted in order.
; Emit a generated template.  A/X = template address.  The format is a
; sequence of literal runs and replacement items:
;   length (1..127), literal bytes
;   $80|replacement, operand offset
;   $80 = end
mc_emit_template:
        sta     move_source
        stx     move_source+1
mc_tpl_loop:
        jsr     mc_tpl_next_byte
        cmp     #$80
        beq     mc_tpl_done
        bcs     mc_tpl_repl
        tax
mc_tpl_literal:
        jsr     mc_tpl_next_byte
        jsr     mc_emit_code
        dex
        bne     mc_tpl_literal
        jmp     mc_tpl_loop
mc_tpl_repl:
        and     #$7F
        tax
        dex
        lda     mc_repl_tab_l,x
        sta     tmp1
        lda     mc_repl_tab_h,x
        sta     tmp1+1
        jsr     mc_tpl_next_byte
        sta     mc_repl_arg
        jsr     mc_tpl_call_repl
        jmp     mc_tpl_loop
mc_tpl_done:
        rts
mc_tpl_call_repl:
        jmp     (tmp1)
mc_tpl_next_byte:
        ldy     #0
        lda     (move_source),y
        inc     move_source
        bne     :+
        inc     move_source+1
:       rts

; Template replacement routines.  mc_repl_arg is the operand byte offset
; relative to the token byte.
mc_repl_byte:
mc_repl_lo:
        ldy     mc_repl_arg
        jmp     mc_emit_code_operand

mc_repl_word:
        ldy     mc_repl_arg
        jsr     mc_emit_code_operand

mc_repl_hi:
        ldy     mc_repl_arg
        iny
mc_emit_code_operand:
        lda     (mc_w_ptr),y
        jmp     mc_emit_code

; Read the word operand at mc_repl_arg and relocate it if it points into DATA.
mc_repl_lo_reloc:
        ldy     mc_repl_arg
        lda     (mc_w_ptr),y
        jmp     mc_emit_code
mc_repl_hi_reloc:
        ldy     mc_repl_arg
        iny
        lda     (mc_w_ptr),y
        jmp     mc_emit_code
mc_repl_word_reloc:
        ldy     mc_repl_arg
        iny
        lda     (mc_w_ptr),y
        tax
        dey
        lda     (mc_w_ptr),y
        jmp     mc_emit_code_2

mc_repl_label:
        ; Label operands are stored as a number with an explicitly zero high
        ; byte by conversion and local-label creation.
        ldy     mc_repl_arg
        lda     (mc_w_ptr),y
        jmp     mc_add_fix

mc_repl_var_lo:
        ldy     mc_repl_arg
        lda     (mc_w_ptr),y
        asl     ; low var addr
        jmp     mc_emit_code
mc_repl_var_hi:
        ldy     mc_repl_arg
        lda     (mc_w_ptr),y
        jmp     mc_emit_var_hi
mc_repl_var_lo_p1:
        ldy     mc_repl_arg
        lda     (mc_w_ptr),y
        asl     ; low var addr + 1
        clc
        adc     #1
        jmp     mc_emit_code
mc_repl_var_addr:
        ldy     mc_repl_arg
        lda     (mc_w_ptr),y
        pha
        asl     ; low var addr
        jsr     mc_emit_code
        pla
        jmp     mc_emit_var_hi
mc_repl_var_addr_p1:
        ldy     mc_repl_arg
        lda     (mc_w_ptr),y
        pha
        asl     ; low var addr + 1
        clc
        adc     #1
        jsr     mc_emit_code
        pla
        ; fall through

; Emit the high byte of a variable address.  The first pass emits only the
; page carry and is discarded; the final pass adds the heap page directly.
mc_emit_var_hi:
        asl
        lda     #0
        rol     a
        adc     mc_heap_page
        jmp     mc_emit_code
        .export         mc_err_too_large
mc_err_too_large:
        lda     #MC_ERR_TOO_LARGE
        sta     mc_err_kind
        rts

.endif
