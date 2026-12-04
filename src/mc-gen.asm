; mc-gen.asm: walk the IR and generate machine code
; -------------------------------------------------
;
; Expands each IR token through the generated token table/actions, emits
; program code, and computes the final variable heap page.

.ifdef MC_WRITE_XEX
.include "mc-defs.inc"
.include "mc-state.inc"
.include "mc-walker.inc"

        .import         mc_tok_tab_l, mc_tok_tab_h
        .import         bytecode_start
        .importzp       TOK_USR_ADDR, TOK_USR_CALL
        .importzp       sptr, usr_vec
.ifdef FASTBASIC_FP
        .importzp       TOK_FLOAT
        .import         mc_fp_const
.endif
        .importzp       TOK_CSTRING, label_count
        .import         mc_walk_first, mc_walk_next
        .importzp       mc_w_tok, mc_w_ptr
        .importzp       mc_w_label
        .importzp       tmp1, tmp2, tmp3, move_source, move_dest
        .import         mc_emit_code, mc_emit_code_addr, mc_emit_template
        .import         mc_label_code_ptr, mc_code_operand, mc_code_addr
        .import         mc_err_too_large

        .export         mc_gen_code, mc_finish_layout, mc_gen_cstring
        .export         mc_var_addr
.ifdef FASTBASIC_FP
        .export         mc_gen_float
.endif
        .export         mc_gen_usr_addr, mc_gen_usr_call, mc_add_fix

        .segment "MCGEN"


mc_gen_code:
        clc
        lda     #<bytecode_start
        adc     mc_data_len
        sta     mc_code_ptr
        lda     #>bytecode_start
        adc     mc_data_len+1
        sta     mc_code_ptr+1
        clc
        lda     #<MC_FINAL_DATA
        adc     mc_data_len
        sta     mc_code_base
        lda     #>MC_FINAL_DATA
        adc     mc_data_len+1
        sta     mc_code_base+1
        lda     #0
        sta     mc_gen_err
        sta     mc_err_kind
        lda     mc_cstr_start
        sta     mc_str_addr
        lda     mc_cstr_start+1
        sta     mc_str_addr+1
        ; Pass 1 starts from unknown labels and records their offsets.  Pass 2
        ; reuses those offsets so forward references can be emitted directly.
        ; Both passes emit the same number of bytes for every item; only
        ; operand values differ.
        lda     mc_final_pass
        bne     mc_gen_init_done
        ldx     #0
mc_gen_init_loop:
        cpx     label_count
        beq     mc_gen_init_done
        txa
        jsr     mc_label_code_ptr
        ldy     #0
        lda     #$FF
        sta     (tmp1),y
        iny
        sta     (tmp1),y
        inx
        jmp     mc_gen_init_loop
mc_gen_init_done:
        jsr     mc_walk_first
; TOKEN falls through; LABEL takes the long jump to its handler.
mc_gen_loop:
        bne     :+
        jmp     mc_gen_done
:       bpl     :+
        jmp     mc_gen_label
:
mc_gen_token:
        ldx     mc_w_tok
        lda     mc_tok_tab_l,x
        sta     tmp1
        lda     mc_tok_tab_h,x
        sta     tmp1+1
        lda     tmp1
        ora     tmp1+1
        beq     mc_gen_bad_token
        cpx     #TOK_CSTRING
        beq     mc_gen_action
        cpx     #TOK_USR_ADDR
        beq     mc_gen_action
        cpx     #TOK_USR_CALL
        beq     mc_gen_action
.ifdef FASTBASIC_FP
        cpx     #TOK_FLOAT
        beq     mc_gen_action
.endif
        ; Template: A/X = table entry.
        lda     tmp1
        ldx     tmp1+1
        jsr     mc_emit_template
        jmp     mc_gen_next
mc_gen_action:
        jmp     (tmp1)
mc_gen_bad_token:
        lda     #1
        sta     mc_err_kind
        sta     mc_gen_err
        rts
mc_gen_usr_addr:
        ; Store the routine address, then JSR to the argument code following
        ; the JMP below.  The JSR return address is the JMP instruction, so
        ; after the routine pops its arguments, RTS returns here and jumps to
        ; the continuation.
        lda     #$85            ; STA zp
        jsr     mc_emit_code
        lda     #<usr_vec
        jsr     mc_emit_code
        lda     #$86            ; STX zp
        jsr     mc_emit_code
        lda     #<(usr_vec+1)
        jsr     mc_emit_code
        ; JSR target = this instruction + 6 (the JSR and the JMP below).
        clc
        lda     mc_code_ptr
        adc     #<(MC_FINAL_DELTA + 6)
        sta     tmp1
        lda     mc_code_ptr+1
        adc     #>(MC_FINAL_DELTA + 6)
        sta     tmp2
        lda     #$20            ; JSR abs
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code
        lda     #$4C            ; JMP abs, patched at USR_CALL
        jsr     mc_emit_code
        lda     mc_code_ptr
        sta     mc_usr_fix_lo
        lda     mc_code_ptr+1
        sta     mc_usr_fix_hi
        lda     #0
        jsr     mc_emit_code
        lda     #0
        jsr     mc_emit_code
        jmp     mc_gen_next
mc_gen_usr_call:
        ; Call the routine through usr_vec.  The continuation starts right
        ; after this JMP.
        lda     #$6C            ; JMP (abs)
        jsr     mc_emit_code
        lda     #<usr_vec
        jsr     mc_emit_code
        lda     #>usr_vec
        jsr     mc_emit_code
        lda     mc_gen_err
        bne     mc_gen_usr_call_done
        ; Patch the JMP emitted by USR_ADDR.  The continuation is the next
        ; instruction, which is loaded at mc_code_ptr + MC_FINAL_DELTA.
        clc
        lda     mc_code_ptr
        adc     #<MC_FINAL_DELTA
        sta     tmp1
        lda     mc_code_ptr+1
        adc     #>MC_FINAL_DELTA
        sta     tmp2
        lda     mc_usr_fix_lo
        sta     move_dest
        lda     mc_usr_fix_hi
        sta     move_dest+1
        ldy     #0
        lda     tmp1
        sta     (move_dest),y
        iny
        lda     tmp2
        sta     (move_dest),y
mc_gen_usr_call_done:
        lda     #$A4            ; LDY zp
        jsr     mc_emit_code
        lda     #<sptr
        jsr     mc_emit_code
        jmp     mc_gen_next
.ifdef FASTBASIC_FP
mc_gen_float:
        ; JSR mc_fp_const followed by the six encoded FP bytes in the IR.
        lda     #$20
        jsr     mc_emit_code
        lda     #<mc_fp_const
        jsr     mc_emit_code
        lda     #>mc_fp_const
        jsr     mc_emit_code
        ldx     #1
mc_gen_float_loop:
        txa
        tay
        jsr     mc_code_operand
        jsr     mc_emit_code
        inx
        cpx     #7
        bne     mc_gen_float_loop
        jmp     mc_gen_next
.endif
mc_var_addr:
        asl
        sta     tmp1
        lda     #0
        rol     a
        sta     tmp2
        rts

; Emit a 2-byte label address.  Input: A = label number.  Pass 1 writes
; placeholders; pass 2 uses the offsets collected by pass 1, so no fixup list
; is needed.
mc_add_fix:
        tax
        lda     mc_final_pass
        bne     add_fix_final
        lda     #0
        jsr     mc_emit_code
        jmp     mc_emit_code
add_fix_final:
        txa
        jsr     mc_label_code_ptr
        ldy     #0
        lda     (tmp1),y
        sta     tmp2
        iny
        lda     (tmp1),y
        sta     tmp3
        and     tmp2
        cmp     #$FF
        bne     :+
        lda     #1
        sta     mc_gen_err
        sta     mc_err_kind
        rts
:       lda     tmp2
        jsr     mc_emit_code
        lda     tmp3
        jmp     mc_emit_code

mc_gen_label:
        lda     mc_w_label
        jsr     mc_label_code_ptr
        ; Store the final loaded address.  Staging is at CODE; final DATA/code
        ; starts after the runtime.
        clc
        lda     mc_code_ptr
        adc     #<MC_FINAL_DELTA
        ldy     #0
        sta     (tmp1),y
        iny
        lda     mc_code_ptr+1
        adc     #>MC_FINAL_DELTA
        sta     (tmp1),y
        jmp     mc_gen_next

mc_gen_cstring:
        ; Address of the pre-extracted string after the runtime.
        clc
        lda     #<MC_FINAL_DATA
        adc     mc_str_addr
        sta     tmp1
        lda     #>MC_FINAL_DATA
        adc     mc_str_addr+1
        sta     tmp2

        lda     #$A9
        jsr     mc_emit_code
        lda     tmp1
        jsr     mc_emit_code
        lda     #$A2
        jsr     mc_emit_code
        lda     tmp2
        jsr     mc_emit_code

        ; Advance by one length byte plus the characters.
        ldy     #1
        lda     (mc_w_ptr),y
        clc
        adc     #1
        adc     mc_str_addr
        sta     mc_str_addr
        bcc     mc_gen_next
        inc     mc_str_addr+1
mc_gen_next:
        lda     mc_gen_err
        bne     mc_gen_done
        jsr     mc_walk_next
        jmp     mc_gen_loop
mc_gen_done:
        rts


; Compute the page-aligned variable heap after the generated code.
mc_finish_layout:
        ; Final code end = staging pointer + staging/final delta.
        clc
        lda     mc_code_ptr
        adc     #<MC_FINAL_DELTA
        sta     tmp1
        lda     mc_code_ptr+1
        adc     #>MC_FINAL_DELTA
        sta     tmp2
        lda     tmp2
        sta     mc_heap_page
        lda     tmp1
        beq     :+
        inc     mc_heap_page
:       rts

.endif
