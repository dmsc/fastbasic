; Direct tests for MC peephole rewrite application and table movement.

        .import         mc_apply_rule
        .importzp       mc_m_end, mc_m_new_len
        .import         mc_new_ir
        .importzp       end_ptr, mc_ir_end
mc_m_start = end_ptr
        .importzp       mc_ref_base, mc_label_order_base, mc_tables_end
        .importzp       mc_ref_count, mc_label_order_count
        .include        "mc-walker.inc"
        .importzp       label_count
        .importzp       TOK_NUM, TOK_0, TOK_1, TOK_END
        .importzp       tmp1
        .import         __HEAP_RUN__
        .importzp       mc_ir_page
        .include        "mc-unit.inc"

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init
        jsr     setup_state
        jsr     test_grow
        jsr     setup_state
        jsr     test_shrink
        jsr     setup_state
        jsr     test_grow_page_cross
        jsr     setup_state
        jsr     test_grow_memtop_reject
        jmp     mc_test_pass

; Initial layout:
; IR 0..7, targets 8..16, refs 17..22, order 23..25, end 26.
setup_state:
        lda     #>__HEAP_RUN__
        sta     mc_ir_page
        lda     #TOK_NUM
        sta     __HEAP_RUN__
        lda     #$11
        sta     __HEAP_RUN__+1
        lda     #$22
        sta     __HEAP_RUN__+2
        lda     #TOK_0
        sta     __HEAP_RUN__+3
        lda     #TOK_NUM
        sta     __HEAP_RUN__+4
        lda     #$33
        sta     __HEAP_RUN__+5
        lda     #$44
        sta     __HEAP_RUN__+6
        lda     #TOK_END
        sta     __HEAP_RUN__+7

        ; Targets: label 0 -> 0, label 1 -> 3, label 2 -> 7.
        lda     #0
        sta     __HEAP_RUN__+8
        sta     __HEAP_RUN__+9
        sta     __HEAP_RUN__+10
        lda     #3
        sta     __HEAP_RUN__+11
        lda     #0
        sta     __HEAP_RUN__+12
        sta     __HEAP_RUN__+13
        lda     #7
        sta     __HEAP_RUN__+14
        lda     #0
        sta     __HEAP_RUN__+15
        sta     __HEAP_RUN__+16

        ; Refs: (patch 1 -> label 0), (patch 4 -> label 1).
        lda     #1
        sta     __HEAP_RUN__+17
        lda     #0
        sta     __HEAP_RUN__+18
        sta     __HEAP_RUN__+19
        lda     #4
        sta     __HEAP_RUN__+20
        lda     #0
        sta     __HEAP_RUN__+21
        lda     #1
        sta     __HEAP_RUN__+22
        lda     #0
        sta     __HEAP_RUN__+23
        lda     #1
        sta     __HEAP_RUN__+24
        lda     #2
        sta     __HEAP_RUN__+25

        lda     #<(__HEAP_RUN__+8)
        sta     mc_ir_end
        lda     #>__HEAP_RUN__
        sta     mc_ir_end+1
        lda     #<(__HEAP_RUN__+17)
        sta     mc_ref_base
        lda     #>__HEAP_RUN__
        sta     mc_ref_base+1
        lda     #<(__HEAP_RUN__+23)
        sta     mc_label_order_base
        lda     #>__HEAP_RUN__
        sta     mc_label_order_base+1
        lda     #<(__HEAP_RUN__+26)
        sta     mc_tables_end
        lda     #>__HEAP_RUN__
        sta     mc_tables_end+1

        lda     #3
        sta     label_count
        sta     mc_label_order_count
        lda     #2
        sta     mc_ref_count
        lda     #8
        sta     mc_w_ir_len
        lda     #0
        sta     mc_w_ir_len+1
        rts

test_grow:
        lda     #0
        sta     mc_m_start
        sta     mc_m_start+1
        lda     #3
        sta     mc_m_end
        lda     #0
        sta     mc_m_end+1
        lda     #4
        sta     mc_m_new_len
        lda     #TOK_0
        sta     mc_new_ir
        lda     #TOK_1
        sta     mc_new_ir+1
        lda     #TOK_0
        sta     mc_new_ir+2
        lda     #TOK_END
        sta     mc_new_ir+3
        jsr     mc_apply_rule
        bcs     grow_carry_ok
        lda     #$10
        sta     mc_test_id
        jmp     mc_test_fail
grow_carry_ok:
        lda     #$11
        sta     mc_test_id
        lda     mc_ir_end
        cmp     #<(__HEAP_RUN__+9)
        beq     :+
        jmp     grow_fail
:
        lda     mc_ir_end+1
        cmp     #>__HEAP_RUN__
        beq     :+
        jmp     grow_fail
:
        lda     #$12
        sta     mc_test_id
        lda     mc_ref_base
        cmp     #<(__HEAP_RUN__+18)
        beq     :+
        jmp     grow_fail
:
        lda     mc_ref_base+1
        cmp     #>__HEAP_RUN__
        beq     :+
        jmp     grow_fail
:
        lda     #$13
        sta     mc_test_id
        lda     mc_label_order_base
        cmp     #<(__HEAP_RUN__+24)
        beq     :+
        jmp     grow_fail
:
        lda     mc_label_order_base+1
        cmp     #>__HEAP_RUN__
        beq     :+
        jmp     grow_fail
:
        lda     #$14
        sta     mc_test_id
        lda     mc_tables_end
        cmp     #<(__HEAP_RUN__+27)
        beq     :+
        jmp     grow_fail
:
        lda     mc_tables_end+1
        cmp     #>__HEAP_RUN__
        beq     :+
        jmp     grow_fail
:
        lda     #$15
        sta     mc_test_id
        lda     mc_w_ir_len
        cmp     #9
        beq     :+
        jmp     grow_fail
:
        lda     mc_w_ir_len+1
        beq     :+
        jmp     grow_fail
:

        ; New IR and moved tail.
        lda     #$16
        sta     mc_test_id
        lda     __HEAP_RUN__
        cmp     #TOK_0
        beq     :+
        jmp     grow_fail
:
        lda     __HEAP_RUN__+1
        cmp     #TOK_1
        beq     :+
        jmp     grow_fail
:
        lda     __HEAP_RUN__+2
        cmp     #TOK_0
        beq     :+
        jmp     grow_fail
:
        lda     __HEAP_RUN__+3
        cmp     #TOK_END
        beq     :+
        jmp     grow_fail
:
        lda     __HEAP_RUN__+4
        cmp     #TOK_0
        beq     :+
        jmp     grow_fail
:
        lda     __HEAP_RUN__+8
        cmp     #TOK_END
        beq     :+
        jmp     grow_fail
:

        ; Shifted target offsets: 0, 4, 8.
        lda     #$17
        sta     mc_test_id
        lda     mc_ir_end
        sta     tmp1
        lda     mc_ir_end+1
        sta     tmp1+1
        ldy     #0
        lda     #0
        jsr     expect_byte
        ldy     #3
        lda     #4
        jsr     expect_byte
        ldy     #6
        lda     #8
        jsr     expect_byte

        ; Refs and order list moved intact.
        lda     #$18
        sta     mc_test_id
        lda     mc_ref_base
        sta     tmp1
        lda     mc_ref_base+1
        sta     tmp1+1
        ldy     #0
        lda     #1
        jsr     expect_byte
        ldy     #3
        lda     #4
        jsr     expect_byte
        ldy     #5
        lda     #1
        jsr     expect_byte
        lda     mc_label_order_base
        sta     tmp1
        lda     mc_label_order_base+1
        sta     tmp1+1
        ldy     #0
        lda     #0
        jsr     expect_byte
        ldy     #1
        lda     #1
        jsr     expect_byte
        ldy     #2
        lda     #2
        jsr     expect_byte
        rts

test_shrink:
        lda     #0
        sta     mc_m_start
        sta     mc_m_start+1
        lda     #4
        sta     mc_m_end
        lda     #0
        sta     mc_m_end+1
        lda     #3
        sta     mc_m_new_len
        lda     #TOK_0
        sta     mc_new_ir
        lda     #TOK_1
        sta     mc_new_ir+1
        lda     #TOK_END
        sta     mc_new_ir+2
        jsr     mc_apply_rule
        bcs     shrink_carry_ok
        lda     #$30
        sta     mc_test_id
        jmp     mc_test_fail
shrink_carry_ok:
        lda     #$31
        sta     mc_test_id
        lda     mc_ir_end
        cmp     #<(__HEAP_RUN__+7)
        beq     :+
        jmp     shrink_fail
:
        lda     mc_ir_end+1
        cmp     #>__HEAP_RUN__
        beq     :+
        jmp     shrink_fail
:
        lda     #$32
        sta     mc_test_id
        lda     mc_ref_base
        cmp     #<(__HEAP_RUN__+16)
        beq     :+
        jmp     shrink_fail
:
        lda     mc_ref_base+1
        cmp     #>__HEAP_RUN__
        beq     :+
        jmp     shrink_fail
:
        lda     #$33
        sta     mc_test_id
        lda     mc_label_order_base
        cmp     #<(__HEAP_RUN__+22)
        beq     :+
        jmp     shrink_fail
:
        lda     mc_label_order_base+1
        cmp     #>__HEAP_RUN__
        beq     :+
        jmp     shrink_fail
:
        lda     #$34
        sta     mc_test_id
        lda     mc_tables_end
        cmp     #<(__HEAP_RUN__+25)
        beq     :+
        jmp     shrink_fail
:
        lda     mc_tables_end+1
        cmp     #>__HEAP_RUN__
        beq     :+
        jmp     shrink_fail
:
        lda     #$35
        sta     mc_test_id
        lda     mc_w_ir_len
        cmp     #7
        beq     :+
        jmp     shrink_fail
:
        lda     mc_w_ir_len+1
        beq     :+
        jmp     shrink_fail
:

        lda     #$36
        sta     mc_test_id
        lda     __HEAP_RUN__
        cmp     #TOK_0
        beq     :+
        jmp     shrink_fail
:
        lda     __HEAP_RUN__+1
        cmp     #TOK_1
        beq     :+
        jmp     shrink_fail
:
        lda     __HEAP_RUN__+2
        cmp     #TOK_END
        beq     :+
        jmp     shrink_fail
:
        lda     __HEAP_RUN__+3
        cmp     #TOK_NUM
        beq     :+
        jmp     shrink_fail
:
        lda     __HEAP_RUN__+6
        cmp     #TOK_END
        beq     :+
        jmp     shrink_fail
:

        ; Shifted target offsets: 0, 3, 6.
        lda     #$37
        sta     mc_test_id
        lda     mc_ir_end
        sta     tmp1
        lda     mc_ir_end+1
        sta     tmp1+1
        ldy     #0
        lda     #0
        jsr     expect_byte
        ldy     #3
        lda     #3
        jsr     expect_byte
        ldy     #6
        lda     #6
        jsr     expect_byte

        ; Refs and order list moved intact.
        lda     #$38
        sta     mc_test_id
        lda     mc_ref_base
        sta     tmp1
        lda     mc_ref_base+1
        sta     tmp1+1
        ldy     #0
        lda     #1
        jsr     expect_byte
        ldy     #3
        lda     #4
        jsr     expect_byte
        ldy     #5
        lda     #1
        jsr     expect_byte
        lda     mc_label_order_base
        sta     tmp1
        lda     mc_label_order_base+1
        sta     tmp1+1
        ldy     #0
        lda     #0
        jsr     expect_byte
        ldy     #1
        lda     #1
        jsr     expect_byte
        ldy     #2
        lda     #2
        jsr     expect_byte
        rts

; Growth from $xxFF to $xx00 is allowed when MEMTOP is one byte higher.
test_grow_page_cross:
        lda     #<(__HEAP_RUN__+$101)
        sta     MEMTOP
        lda     #>(__HEAP_RUN__+$101)
        sta     MEMTOP+1
        lda     #<(__HEAP_RUN__+$FF)
        sta     mc_tables_end
        lda     #>(__HEAP_RUN__+$FF)
        sta     mc_tables_end+1
        lda     #0
        sta     mc_m_start
        sta     mc_m_start+1
        lda     #1
        sta     mc_m_end
        lda     #0
        sta     mc_m_end+1
        lda     #2
        sta     mc_m_new_len
        lda     #TOK_0
        sta     mc_new_ir
        lda     #TOK_1
        sta     mc_new_ir+1
        jsr     mc_apply_rule
        bcc     grow_mem_fail
        lda     #$50
        sta     mc_test_id
        lda     mc_tables_end
        cmp     #<(__HEAP_RUN__+$100)
        beq     :+
        jmp     grow_mem_fail
:       lda     mc_tables_end+1
        cmp     #>(__HEAP_RUN__+$100)
        beq     :+
        jmp     grow_mem_fail
:       rts

; Growth that would end exactly at MEMTOP must be rejected without changes.
test_grow_memtop_reject:
        lda     #<(__HEAP_RUN__+$100)
        sta     MEMTOP
        lda     #>(__HEAP_RUN__+$100)
        sta     MEMTOP+1
        lda     #<(__HEAP_RUN__+$FF)
        sta     mc_tables_end
        lda     #>(__HEAP_RUN__+$FF)
        sta     mc_tables_end+1
        lda     #0
        sta     mc_m_start
        sta     mc_m_start+1
        lda     #1
        sta     mc_m_end
        lda     #0
        sta     mc_m_end+1
        lda     #2
        sta     mc_m_new_len
        lda     #TOK_0
        sta     mc_new_ir
        lda     #TOK_1
        sta     mc_new_ir+1
        jsr     mc_apply_rule
        bcs     grow_mem_fail
        lda     #$51
        sta     mc_test_id
        lda     mc_tables_end
        cmp     #<(__HEAP_RUN__+$FF)
        beq     :+
        jmp     grow_mem_fail
:       lda     mc_tables_end+1
        cmp     #>(__HEAP_RUN__+$FF)
        beq     :+
        jmp     grow_mem_fail
:       lda     __HEAP_RUN__
        cmp     #TOK_NUM
        beq     :+
        jmp     grow_mem_fail
:       rts

grow_mem_fail:
        jmp     mc_test_fail

grow_fail:
        jmp     mc_test_fail
shrink_fail:
        jmp     mc_test_fail

; A = expected byte, tmp1 = base pointer, Y = offset.
expect_byte:
        cmp     (tmp1),y
        bne     apply_fail
        rts
apply_fail:
        jmp     mc_test_fail

; vi:syntax=asm_ca65
