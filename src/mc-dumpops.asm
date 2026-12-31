; mc-dumpops.asm: print operands of the current MC IR token
; --------------------------------------------------------
;
; Linked into the full dump compiler variant.  Prints each operand as :XX;
; label operands print as :L and DATA bodies as :?.

        .import         putc
        .importzp       move_source
        .import         dbg_print_hex8
        .include        "mc-walker.inc"
        .import         mc_tok_class_get, mc_lay_size, mc_lay_label

        .export         mc_dump_operands

        .segment "BSS"
mc_dump_i:      .res    1
mc_dump_size:   .res    1
mc_dump_lab:    .res    1

        .segment "MCGEN"

; Print the current token's operands as :XX, with :L for label operands.
mc_dump_operands:
        lda     mc_w_ptr
        sta     move_source
        lda     mc_w_ptr+1
        sta     move_source+1
        ldx     mc_w_tok
        jsr     mc_tok_class_get
        lda     mc_lay_size,y
        cmp     #$FF
        beq     dump_ops_string
        cmp     #$FE
        beq     dump_ops_data
        sbc     #0
        sta     mc_dump_size
        lda     mc_lay_label,y
        sta     mc_dump_lab
        lda     #0
        sta     mc_dump_i
dump_ops_loop:
        lda     mc_dump_i
        cmp     mc_dump_size
        beq     dump_ops_done
        cmp     mc_dump_lab
        bne     dump_ops_byte
        lda     #':'
        jsr     putc
        lda     #'L'
        jsr     putc
        lda     mc_dump_i
        clc
        adc     #2
        sta     mc_dump_i
        jmp     dump_ops_loop
dump_ops_byte:
        lda     #':'
        jsr     putc
        ldy     mc_dump_i
        iny
        lda     (move_source),y
        jsr     dbg_print_hex8
        inc     mc_dump_i
        jmp     dump_ops_loop
dump_ops_string:
        lda     #':'
        jsr     putc
        ldy     #1
        lda     (move_source),y
        sta     mc_dump_size
        jsr     dbg_print_hex8
        lda     #2
        sta     mc_dump_i
dump_ops_str_loop:
        lda     mc_dump_size
        beq     dump_ops_done
        lda     #':'
        jsr     putc
        ldy     mc_dump_i
        lda     (move_source),y
        jsr     dbg_print_hex8
        inc     mc_dump_i
        dec     mc_dump_size
        jmp     dump_ops_str_loop
dump_ops_data:
        lda     #':'
        jsr     putc
        lda     #'?'
        jmp     putc
dump_ops_done:
        rts

; vi:syntax=asm_ca65
