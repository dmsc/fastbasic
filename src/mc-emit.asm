; mc-emit.asm: low-level machine-code emitter
; -------------------------------------------------
;
; Emits bytes and operands into the staging buffer, expands token templates,
; and implements the operand replacement callbacks used by the generated
; template tables.

.ifdef MC_WRITE_XEX
.include "mc-defs.inc"
.include "mc-state.inc"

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
        .import         mc_walk_first, mc_walk_next
        .importzp       mc_w_tok, mc_w_ptr
        .importzp       mc_w_label
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest

        .export         mc_emit_code, mc_emit_code_addr, mc_emit_template
        .export         mc_label_code_ptr, mc_code_operand, mc_code_addr
        .export         mc_repl_byte, mc_repl_lo, mc_repl_hi, mc_repl_word
        .export         mc_repl_lo_reloc, mc_repl_hi_reloc, mc_repl_word_reloc
        .export         mc_repl_label
        .export         mc_repl_var_lo, mc_repl_var_hi, mc_repl_var_lo_p1
        .export         mc_repl_var_addr, mc_repl_var_addr_p1
        .import         mc_var_addr
        .import         mc_add_fix
        .export         mc_err_too_large

        .segment "MCGEN"

; Temporary Phase 5 bring-up: compile the small supported token subset into a
; runnable XEX.  The runtime image is copied from the compiler at the same
; output addresses; the program code is expanded in the IR heap and loaded at
; mc_code_base.
;
; Supported IR: END, NUM, BYTE, 0, 1, INT_STR, PRINT_STR, BYTE_PUT.
; Other tokens are reported as unsupported.

mc_emit_code:
        pha
        lda     mc_gen_err
        bne     mc_emit_full_done
        ; Check mc_code_ptr >= mc_code_end before storing.
        lda     mc_code_ptr+1
        cmp     mc_code_end+1
        bcc     mc_emit_store
        bne     mc_emit_full
        lda     mc_code_ptr
        cmp     mc_code_end
        bcs     mc_emit_full
mc_emit_store:
        lda     mc_code_ptr
        sta     move_dest
        lda     mc_code_ptr+1
        sta     move_dest+1
        ldy     #0
        pla
        sta     (move_dest),y
        inc     mc_code_ptr
        bne     :+
        inc     mc_code_ptr+1
:       rts
mc_emit_full:
        lda     #1
        sta     mc_gen_err
        lda     #3
        sta     mc_err_kind
mc_emit_full_done:
        pla
        rts

; A = label number; tmp1 = address of its 2-byte code offset.
mc_label_code_ptr:
        asl
        sta     tmp1
        lda     #0
        rol
        sta     tmp2
        clc
        lda     mc_label_code
        adc     tmp1
        sta     tmp1
        lda     mc_label_code+1
        adc     tmp2
        sta     tmp1+1
        rts

mc_code_operand:
        tay
        lda     (mc_w_ptr),y
        rts

; A = offset after mc_code_base.  Returns low in A and high in X.
mc_code_addr:
        clc
        adc     mc_code_base
        pha
        lda     mc_code_base+1
        adc     #0
        tax
        pla
        rts

; Emit both bytes of a relocated code address.
mc_emit_code_addr:
        jsr     mc_code_addr
        jsr     mc_emit_code
        txa
        jmp     mc_emit_code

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
        lda     mc_repl_arg
        jsr     mc_code_operand
        jmp     mc_emit_code

mc_repl_hi:
        lda     mc_repl_arg
        clc
        adc     #1
        jsr     mc_code_operand
        jmp     mc_emit_code

mc_repl_word:
        ldx     mc_repl_arg
        txa
        jsr     mc_code_operand
        jsr     mc_emit_code
        inx
        txa
        jsr     mc_code_operand
        jmp     mc_emit_code

; Read the word operand at mc_repl_arg and relocate it if it points into DATA.
mc_repl_read_word:
        lda     mc_repl_arg
        jsr     mc_code_operand
        sta     tmp2
        lda     mc_repl_arg
        clc
        adc     #1
        jsr     mc_code_operand
        sta     tmp3
        rts

mc_repl_lo_reloc:
        jsr     mc_repl_read_word
        lda     tmp2
        jmp     mc_emit_code
mc_repl_hi_reloc:
        jsr     mc_repl_read_word
        lda     tmp3
        jmp     mc_emit_code
mc_repl_word_reloc:
        jsr     mc_repl_read_word
        lda     tmp2
        jsr     mc_emit_code
        lda     tmp3
        jmp     mc_emit_code

mc_repl_label:
        ; Label operands are stored as a number with an explicitly zero high
        ; byte by conversion and local-label creation.
        lda     mc_repl_arg
        jsr     mc_code_operand
        jmp     mc_add_fix

mc_repl_var_lo:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     tmp1
        jmp     mc_emit_code
mc_repl_var_hi:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jsr     mc_var_addr
        jmp     mc_emit_var_hi
mc_repl_var_lo_p1:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jsr     mc_var_addr_p1
        lda     tmp1
        jmp     mc_emit_code
mc_repl_var_addr:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jsr     mc_var_addr
        lda     tmp1
        jsr     mc_emit_code
        jmp     mc_emit_var_hi
mc_repl_var_addr_p1:
        lda     mc_repl_arg
        jsr     mc_code_operand
        jsr     mc_var_addr_p1
        lda     tmp1
        jsr     mc_emit_code
        jmp     mc_emit_var_hi
mc_var_addr_p1:
        jsr     mc_var_addr
        inc     tmp1        ; the low byte is even, so it cannot wrap here
        rts

; Emit the high byte of a variable address.  The first pass emits only the
; page carry and is discarded; the final pass adds the heap page directly.
mc_emit_var_hi:
        lda     tmp2
        ldx     mc_final_pass
        beq     :+
        clc
        adc     mc_heap_page
:       jmp     mc_emit_code
        .export         mc_err_too_large
mc_err_too_large:
        lda     #1
        sta     mc_gen_err
        lda     #3
        sta     mc_err_kind
        rts

.endif
