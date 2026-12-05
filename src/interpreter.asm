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
; with this program.  If not, see <http://www.gnu.org/licenses/>.
;
; In addition to the permissions given in the GNU General Public License,
; the authors give you unlimited permission to link the compiled version of
; this file into combinations with other programs, and to distribute those
; combinations without restriction coming from the use of this file.
;

; The bytecode opcode dispatcher
; ------------------------------
;
; Shared runtime state, initialization, and the ZP move helper live in
; runtime.asm.  MC builds do not need this dispatcher.

.ifndef FB_MC
        .exportzp       sptr, cptr
        .exportzp       next_ins_incsp, next_instruction
        .import         __JUMPTAB_RUN__

        .include        "target.inc"

        ; Code in ZP: (16 bytes)
        .segment "INTERP": zeropage
.proc   interpreter
nxt_incsp:
        inc     z:sptr
nxtins:
cload:  ldy     $1234           ;4
        inc     z:cload+1       ;5
        bne     adj             ;2
        inc     z:cload+2       ;1 * 255 + 5 * 1 = 1280, carry every 256
adj:    sty     z:jump+1        ;3
ldsptr: ldy     #0              ;2
jump:    jmp     (__JUMPTAB_RUN__);5 = 27 cycles per call
.endproc

sptr                    =       interpreter::ldsptr+1
cptr                    =       interpreter::cload+1
next_instruction        =       interpreter::nxtins
next_ins_incsp          =       interpreter::nxt_incsp

        ; Manually define TOK_END to ensure it is token 0
        .segment "JUMPTAB"
        .exportzp TOK_END
        .import   EXE_END

TOK_END = <(* - __JUMPTAB_RUN__)
         .word   EXE_END
.endif

; vi:syntax=asm_ca65
