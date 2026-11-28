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

; Production MC compiler diagnostics.  Debug dump modules use these same
; primitives through their dbg_* wrappers.

        .export         mc_report_str, mc_report_dec8, mc_report_dec16
        .export         mc_report_hex8, mc_report_hex16
        .import         putc
        .importzp       tmp1, tmp2

        .segment "MCGEN"

; Print a null-terminated string at AY.  putc preserves Y.
mc_report_str:
        sta     tmp1
        sty     tmp1+1
        ldy     #0
:       lda     (tmp1),y
        beq     :+
        jsr     putc
        iny
        bne     :-
:       rts

; Print A as an unsigned decimal number.
mc_report_dec8:
        ldx     #0
        ; Fall through

; Print A (low) and X (high) as an unsigned decimal number.
mc_report_dec16:
        sta     tmp1
        stx     tmp1+1
        ldy     #0
report_dec_div:
        lda     #0
        sta     tmp2
        ldx     #16
:       asl     tmp1
        rol     tmp1+1
        rol     tmp2
        lda     tmp2
        cmp     #10
        bcc     :+
        sbc     #10
        sta     tmp2
        inc     tmp1
:       dex
        bne     :--
        lda     tmp2
        pha
        iny
        lda     tmp1
        ora     tmp1+1
        bne     report_dec_div
report_dec_print:
        pla
        clc
        adc     #'0'
        jsr     putc
        dey
        bne     report_dec_print
        rts

; Print one byte as two hex digits.
mc_report_hex8:
        pha
        lsr
        lsr
        lsr
        lsr
        jsr     report_nibble
        pla
        and     #$0F
        jsr     report_nibble
        rts

; Print A (low) and X (high) as four hex digits.
mc_report_hex16:
        pha
        txa
        jsr     mc_report_hex8
        pla
        jsr     mc_report_hex8
        rts

report_nibble:
        clc
        adc     #$30
        cmp     #$3A
        bcc     :+
        adc     #$06
:       jmp     putc

; vi:syntax=asm_ca65
