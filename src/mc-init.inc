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

; mc-init.inc: common compiler setup
; ----------------------------------

        ; Keep the DOS return stack; parser_start overwrites saved_cpu_stack.
        lda     saved_cpu_stack
        sta     mc_return_stack

        lda     #0
        sta     mc_num_reloc_labels
        ldx     #5
:       sta     mc_len,x
        dex
        bpl     :-

        ; The linker addresses the IR at __HEAP_RUN__, so labels are stored
        ; relative to that base.  The command-line compiler uses reloc_addr;
        ; the MC compiler keeps it zero.
        sta     reloc_addr
        sta     reloc_addr+1
        ; Reserve the top 512 bytes for the E_LABEL relocation list.  The
        ; parser must not grow into it, so lower the memory top while parsing.
        ldx     MEMTOP
        stx     mc_reloc_old_top
        lda     MEMTOP+1
        sta     mc_reloc_old_top+1
        sec
        sbc     #2
        sta     mc_reloc_base+1
        stx     mc_reloc_base
        cmp     #>__HEAP_RUN__
        bcc     mc_nomem_jmp
        bne     :+
        cpx     #<__HEAP_RUN__
        bcc     mc_nomem_jmp
:       sta     MEMTOP+1

        ; Parser memory starts at the page-aligned HEAP segment.
        lda     #<__HEAP_RUN__
        ldy     #>__HEAP_RUN__
        sty     mc_ir_page
        jsr     parser_alloc_init
