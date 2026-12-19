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

; Common support for MC debug dump modules.  This file is linked only into
; explicit dump compiler variants.

        .export         mc_debug_after_passes
        .export         dbg_print_str, dbg_print_hex8, dbg_print_hex16
        .import         putc, EXE_PRINT_STR
        .import         mc_dump_items

        .segment "MCGEN"

; Debug strings use the runtime counted-string format.  Hexadecimal formatting
; stays local to the dump tools so production does not link a report module.
dbg_print_str:
        jmp     EXE_PRINT_STR

dbg_print_hex8:
        pha
        lsr
        lsr
        lsr
        lsr
        jsr     dbg_print_nibble
        pla
        and     #$0F
        jmp     dbg_print_nibble

dbg_print_hex16:
        pha
        txa
        jsr     dbg_print_hex8
        pla
        jmp     dbg_print_hex8

dbg_print_nibble:
        clc
        adc     #'0'
        cmp     #':'
        bcc     :+
        adc     #6
:       jmp     putc

; Returns carry set when the IR dump consumed the normal success path.
mc_debug_after_passes:
        jsr     mc_dump_items
        sec
        rts

; vi:syntax=asm_ca65
