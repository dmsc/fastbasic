;
; FastBasic - Fast basic interpreter for the Atari 8-bit computers
; Copyright (C) 2017-2026 Daniel Serpell
;
; This program is free software; you can redistribute it and/or modify
; it under the terms of the GNU General Public License as published by
; the Free Software Foundation, either version 2 of the License, or
; (at your option) any later version.
;
; This program is distributed in the hope that it will be useful,
; but WITHOUT ANY WARRANTY; without even the implied warranty of
; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
; GNU General Public License for more details.
;
; You should have received a copy of the GNU General Public License along
; with this program; if not, write to the Free Software Foundation, Inc.,
; 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
;

; fbcimc.asm: Atari-hosted MC compiler front end
; ----------------------------------------------
;
; Reads BASIC source from IOCB #0 through a 512-byte buffer, feeds the
; existing parser one line at a time, and exits.  No XEX writer yet.

        .export         bytecode_start, mc_next_line
        .import         parser_start, parser_alloc_init
        .import         putc, EXE_END
        .import         __HEAP_RUN__
        .importzp       buf_ptr, end_ptr, saved_cpu_stack
        .importzp       opos, var_count, label_count, linenum, bpos, prog_ptr
        .importzp       tmp1, tmp2, move_source, move_dest

        .include        "atari.inc"

        .segment "BSS"
mc_buf:         .res    512
mc_len:         .res    2
mc_have_line:   .res    1
mc_eof:         .res    1

        .code
; Entry point from the MC runtime startup.  The runtime has already opened
; IOCB #0 (it closes channels 7..1 only) and cleared the zero page state.
bytecode_start:
        ; Keep the DOS return stack; parser_start overwrites saved_cpu_stack.
        lda     saved_cpu_stack
        pha

        lda     #0
        sta     mc_len
        sta     mc_len+1
        sta     mc_have_line
        sta     mc_eof

        ; Parser memory starts at the page-aligned HEAP segment.
        lda     #<__HEAP_RUN__
        ldy     #>__HEAP_RUN__
        jsr     parser_alloc_init

        jsr     parser_start
        bcs     mc_error

        ; Success: report the parser state for the conformance harness.
        lda     #<ok_msg
        ldy     #>ok_msg
        jsr     print_str
        lda     opos
        jsr     print_hex8
        lda     #<ok_ir
        ldy     #>ok_ir
        jsr     print_str
        lda     prog_ptr
        sec
        sbc     #<__HEAP_RUN__
        sta     tmp1
        lda     prog_ptr+1
        sbc     #>__HEAP_RUN__
        sta     tmp2
        clc
        lda     tmp1
        adc     opos
        sta     tmp1
        lda     tmp2
        adc     #0
        sta     tmp2
        lda     tmp1
        ldx     tmp2
        jsr     print_hex16
        lda     #<ok_vars
        ldy     #>ok_vars
        jsr     print_str
        lda     var_count
        jsr     print_hex8
        lda     #<ok_labels
        ldy     #>ok_labels
        jsr     print_str
        lda     label_count
        jsr     print_hex8
        lda     #$9B
        jsr     putc
        jmp     mc_exit

mc_error:
        lda     #<err_line
        ldy     #>err_line
        jsr     print_str
        lda     linenum
        ldx     linenum+1
        jsr     print_hex16
        lda     #<err_pos
        ldy     #>err_pos
        jsr     print_str
        lda     bpos
        jsr     print_hex8
        lda     #$9B
        jsr     putc
mc_exit:
        pla
        sta     saved_cpu_stack
        jmp     EXE_END

ok_msg:    .byte "OK opos=", 0
ok_ir:     .byte " ir=", 0
ok_vars:   .byte " vars=", 0
ok_labels: .byte " labels=", 0
err_line:  .byte " at line ", 0
err_pos:   .byte " pos ", 0

; Print a null-terminated string at AY.  putc preserves Y.
print_str:
        sta     tmp1
        sty     tmp1+1
        ldy     #0
:       lda     (tmp1), y
        beq     :+
        jsr     putc
        iny
        bne     :-
:       rts

; Print one byte as two hex digits.
print_hex8:
        pha
        lsr
        lsr
        lsr
        lsr
        jsr     print_nibble
        pla
        and     #$0F
        jsr     print_nibble
        rts

; Print A (low) and X (high) as four hex digits.
print_hex16:
        pha
        txa
        jsr     print_hex8
        pla
        jsr     print_hex8
        rts

print_nibble:
        clc
        adc     #$30
        cmp     #$3A
        bcc     :+
        adc     #$06
:       jmp     putc

;----------------------------------------------------------------------
; mc_next_line: present the next source line to the parser.
;
; Returns carry clear with buf_ptr/end_ptr set to one line, or carry set
; at EOF.  The line buffer is compacted after the parser advances buf_ptr.
;----------------------------------------------------------------------
mc_next_line:
        lda     mc_have_line
        bne     :+
        jmp     mc_scan
:

        ; consumed = buf_ptr - mc_buf
        lda     buf_ptr
        sec
        sbc     #<mc_buf
        sta     tmp1
        lda     buf_ptr+1
        sbc     #>mc_buf
        sta     tmp1+1

        ; remaining = mc_len - consumed
        lda     mc_len
        sec
        sbc     tmp1
        sta     tmp2
        lda     mc_len+1
        sbc     tmp1+1
        sta     tmp2+1

        ; Move the unprocessed bytes to the front.  Copy forwards: the
        ; destination is below the source, so a forward copy cannot overwrite
        ; unread bytes.
        lda     tmp2
        sta     mc_len
        lda     tmp2+1
        sta     mc_len+1
        lda     tmp2
        ora     tmp2+1
        beq     mc_compacted
        lda     #<mc_buf
        clc
        adc     tmp1
        sta     move_source
        lda     #>mc_buf
        adc     tmp1+1
        sta     move_source+1
        lda     #<mc_buf
        sta     move_dest
        lda     #>mc_buf
        sta     move_dest+1

        lda     tmp2
        sta     tmp1
        lda     tmp2+1
        sta     tmp1+1
        ldy     #0
mc_copy_loop:
        lda     (move_source), y
        sta     (move_dest), y
        iny
        bne     :+
        inc     move_source+1
        inc     move_dest+1
:       lda     tmp1
        bne     :+
        dec     tmp1+1
:       dec     tmp1
        lda     tmp1
        ora     tmp1+1
        bne     mc_copy_loop
mc_compacted:
        lda     #0
        sta     mc_have_line

; Scan the buffered bytes for an end of line.
mc_scan:
        lda     #<mc_buf
        sta     tmp1
        lda     #>mc_buf
        sta     tmp1+1
        lda     mc_len
        sta     tmp2
        lda     mc_len+1
        sta     tmp2+1
mc_scan_loop:
        lda     tmp2
        ora     tmp2+1
        beq     mc_no_line
        ldy     #0
        lda     (tmp1), y
        cmp     #$9B
        beq     mc_found
        inc     tmp1
        bne     :+
        inc     tmp1+1
:       lda     tmp2
        bne     :+
        dec     tmp2+1
:       dec     tmp2
        jmp     mc_scan_loop

mc_found:
        lda     tmp1
        clc
        adc     #1
        sta     end_ptr
        lda     tmp1+1
        adc     #0
        sta     end_ptr+1
        lda     #<mc_buf
        sta     buf_ptr
        lda     #>mc_buf
        sta     buf_ptr+1
        lda     #1
        sta     mc_have_line
        clc
        rts

mc_no_line:
        lda     mc_eof
        bne     mc_eof_line
        lda     mc_len+1
        bne     mc_long_line
        jmp     mc_read

mc_eof_line:
        lda     mc_len
        ora     mc_len+1
        bne     mc_final_line
        sec
        rts

mc_final_line:
        ; Append an EOL to the final unterminated line.
        lda     #<mc_buf
        clc
        adc     mc_len
        sta     tmp1
        lda     #>mc_buf
        adc     mc_len+1
        sta     tmp1+1
        ldy     #0
        lda     #$9B
        sta     (tmp1), y
        inc     mc_len
        bne     mc_found
        inc     mc_len+1
        jmp     mc_found

mc_long_line:
        ; No EOL in 256 bytes: hand the first 256 bytes to the parser, which
        ; reports the normal "line too long" error.
        lda     #<mc_buf
        sta     buf_ptr
        lda     #>mc_buf
        sta     buf_ptr+1
        lda     #<(mc_buf+256)
        sta     end_ptr
        lda     #>(mc_buf+256)
        sta     end_ptr+1
        lda     #1
        sta     mc_have_line
        clc
        rts

mc_read:
        ; CIO GETCHR on IOCB #0, length 256, into mc_buf + mc_len.
        lda     #<mc_buf
        clc
        adc     mc_len
        sta     ICBAL
        lda     #>mc_buf
        adc     mc_len+1
        sta     ICBAH
        lda     #0
        sta     ICBLL
        lda     #1
        sta     ICBLH
        lda     #GETCHR
        sta     ICCOM
        ldx     #0
        jsr     CIOV

        lda     ICBLL
        ora     ICBLH
        bne     mc_read_got
        lda     #1
        sta     mc_eof
        jmp     mc_scan
mc_read_got:
        clc
        lda     mc_len
        adc     ICBLL
        sta     mc_len
        lda     mc_len+1
        adc     ICBLH
        sta     mc_len+1
        jmp     mc_scan

; The compiler's IR/variable heap.  The parser grows it up to MEMTOP; the
; one reserved byte only defines __HEAP_RUN__/__HEAP_SIZE__ for the linker.
        .segment "BYTECODE"
        .byte   0

        .segment "HEAP"
        .res    1

; vi:syntax=asm_ca65
