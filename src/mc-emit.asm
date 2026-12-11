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
        .import         mc_repl_tab_l, mc_repl_tab_h, mc_tpl_lit_tab
        .import         mc_tpl_seq_tab
        .import         mc_tail_off, mc_tail_0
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
        .export         mc_repl_label
        .export         mc_repl_var_lo, mc_repl_var_hi
        .export         mc_repl_var_addr, mc_repl_var_addr_p1
        .import         mc_add_fix
        .importzp       mc_code_end, mc_label_code
        .importzp       mc_heap_page
        .export         mc_err_too_large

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
mc_err_too_large:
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
;   length (1..63, bit 6 = final run), literal bytes
;   $80|replacement<<3|operand offset
;   $40 = final run with no literal bytes
mc_emit_template:
        sta     move_source
        stx     move_source+1
mc_tpl_loop:
        jsr     mc_tpl_next_byte
        bmi     mc_tpl_repl
        cmp     #$40            ; zero-length final run
        beq     mc_tpl_done
        pha                     ; keep the run length and end bit
        and     #$3F
        tax
mc_tpl_literal:
        jsr     mc_tpl_next_byte
        jsr     mc_emit_code
        dex
        bne     mc_tpl_literal
        pla
        and     #$40
        beq     mc_tpl_loop
mc_tpl_done:
        rts
mc_tpl_repl:
        ; Bits 6..3 hold the zero-based callback and bits 2..0 the offset.
        tax
        and     #$07
        tay
        txa
        and     #$78
        lsr
        lsr
        lsr
        tax
        cpx     #9
        beq     mc_tpl_lit
        cpx     #10
        bcc     mc_tpl_repl_tab
        beq     mc_tpl_seq
; ID 11 selects a shared final literal run.  The offset indexes the tail
; pointer table; the run itself carries the end marker.
mc_tpl_tail:
        lda     mc_tail_off,y
        ; The ID range test above leaves carry set, so subtract one from the
        ; immediate instead of clearing it.
        adc     #<(mc_tail_0 - 1)
        sta     move_source
        lda     #>mc_tail_0
        adc     #0
        sta     move_source+1
        jmp     mc_tpl_loop
mc_tpl_repl_tab:
        lda     mc_repl_tab_l,x
        sta     tmp1
        lda     mc_repl_tab_h,x
        sta     tmp1+1
        jsr     mc_tpl_call_repl
        jmp     mc_tpl_loop
mc_tpl_lit:
        lda     mc_tpl_lit_tab,y
        jsr     mc_emit_code
        jmp     mc_tpl_loop
mc_tpl_seq:
        lda     mc_tpl_seq_tab+8,y
        tax
        lda     mc_tpl_seq_tab,y
        jsr     mc_emit_code_2
        jmp     mc_tpl_loop
mc_tpl_call_repl:
        jmp     (tmp1)
mc_tpl_next_byte:
        ldy     #0
        lda     (move_source),y
        inc     move_source
        bne     :+
        inc     move_source+1
:       ora     #0              ; return N/Z from the loaded byte
        rts

; Template replacement routines.  Y is the operand byte offset relative to
; the token byte.
mc_repl_byte:
mc_repl_lo:
        jmp     mc_emit_code_operand

mc_repl_word:
        tya
        pha
        jsr     mc_emit_code_operand
        pla
        tay
mc_repl_hi:
        iny
mc_emit_code_operand:
        lda     (mc_w_ptr),y
        jmp     mc_emit_code

mc_repl_label:
        ; Label operands are stored as a number with an explicitly zero high
        ; byte by conversion and local-label creation.
        lda     (mc_w_ptr),y
        jmp     mc_add_fix

mc_repl_var_lo:
        lda     (mc_w_ptr),y
        asl     ; low var addr
        jmp     mc_emit_code
mc_repl_var_hi:
        lda     (mc_w_ptr),y
        jmp     mc_emit_var_hi
mc_repl_var_addr:
        lda     (mc_w_ptr),y
        pha
        asl     ; low var addr
        jsr     mc_emit_code
        pla
        jmp     mc_emit_var_hi
mc_repl_var_addr_p1:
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

.endif
