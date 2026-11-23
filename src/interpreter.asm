;
; FastBasic - Fast basic interpreter for the Atari 8-bit computers
; Copyright (C) 2017-2025 Daniel Serpell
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
; with this program.  If not, see <http://www.gnu.org/licenses/>
;
; In addition to the permissions in the GNU General Public License, the
; authors give you unlimited permission to link the compiled version of
; this file into combinations with other programs, and to distribute those
; combinations without any restriction coming from the use of this file.
; (The General Public License restrictions do apply in other respects; for
; example, they cover modification of the file, and distribution when not
; linked into a combine executable.)


; The opcode interpreter
; ----------------------

        .export         start
        .export         interpreter_run, stack_l, stack_h
        .export         pushAX, stack_end

        .exportzp       interpreter_cptr, sptr, cptr
        .exportzp       next_ins_incsp, next_instruction
        .exportzp       IOCHN, IOERROR, tmp1, tmp2, tmp3, divmod_sign
        .exportzp       PRINT_COLOR
        .exportzp       move_source
        .exportzp       move_dest
        .exportzp       move_ins, move_loop
.ifdef FB_MC
        .exportzp       mc_a, mc_x, mc_vec
.endif

        ; From clearmem.asm
        .import         clear_data
        .importzp       saved_cpu_stack

        ; From jumptab.asm
.ifndef FB_MC
        .import         __JUMPTAB_RUN__
.endif

        ; From soundoff.asm
        .import         SOUND_OFF

        .include "target.inc"

        .zeropage
tmp1:   .res    2
tmp2:   .res    2
tmp3:   .res    2
.ifdef NO_SMCODE
        .exportzp       tmp4
tmp4:   .res    2
.endif
divmod_sign:
        .res    1
IOCHN:  .res    1
IOERROR:.res    1
PRINT_COLOR:
        .res    1
.ifdef FB_MC
        ; MC runtime zero-page state
sptr:   .res    1
cptr:   .res    2
mc_a:   .res    1
mc_x:   .res    1
mc_vec: .res    2
.endif


        ; Integer stack, 40 * 2 = 80 bytes
.define STACK_SIZE      40

        ; TODO: this should be in a header or configuration file:
.ifdef __ATARI5200__
        .data
        .import stack_start
.else
stack_start = $480
.endif

        ; Our execution stack 64 words max, aligned for maximum speed
stack_l =       stack_start
stack_h =       stack_start + STACK_SIZE
stack_end =     stack_h + STACK_SIZE

;----------------------------------------------------------------------

; This is the main threaded interpreter, jumps to the next
; execution opcode from the opcode-stream.
;
; To execute faster, the code is run from page zero, using 16 bytes
; that include the pointer (at the "cload: LDY" instruction). The A
; and X registers are preserved across calls, and store the top of
; the 16bit stack. The Y register is loaded with the stack pointer
; (sptr).
;
; All the execution routines jump back to the next_instruction label,
; so the minimum time for an opcode is 30 cycles, this means we could
; execute at up to 58k opcodes per second.
;
        ; Code in ZP: (16 bytes)
        .segment "INTERP": zeropage
.ifdef FB_MC
        ; Interim dispatch trampolines.  They let the existing runtime
        ; routines keep their "jmp next_instruction" endings while the MC
        ; emitter is being brought up.  Stage 5 replaces these with the
        ; NEXT/NEXT_INCSP macros so that no token pays a JMP at the end.
next_ins_incsp:
        inc     sptr
next_instruction:
        ldy     sptr
        rts
.else
.proc   interpreter
nxt_incsp:
        inc     z:sptr
nxtins:
cload:  ldy     $1234           ;4
        inc     z:cload+1       ;5
        bne     adj             ;2
        inc     z:cload+2       ;1 (1 * 255 + 5 * 1) / 256 = 1.016
adj:    sty     z:jump+1        ;3
ldsptr: ldy     #0              ;2
jump:   jmp     (__JUMPTAB_RUN__);5 = 27 cycles per call

.endproc

sptr                    =       interpreter::ldsptr+1
cptr                    =       interpreter::cload+1
next_instruction        =       interpreter::nxtins
next_ins_incsp          =       interpreter::nxt_incsp
.endif
interpreter_cptr        =       cptr

        ; MOVE routine - in ZP to make code smaller
        ; at preparing pointers
.proc   move_loop
        ; 14/15 cycles / iteration:
src:    lda     $FF00,y
dst:    sta     $FF00,y
ins:    dey
        bne     move_loop
        rts
.endproc
move_source     =       move_loop::src+1
move_dest       =       move_loop::dst+1
move_ins        =       move_loop::ins


        ; Define our data segment, so it is always present
        .data

        ; Rest of interpreter is in runtime segment
        .segment        "RUNTIME"
        .import bytecode_start
        ; Main start for a compiled program, runs the
        ; bytecode from the bytecode segment.
start:
        lda     #<bytecode_start
        ldx     #>bytecode_start

        ; Main interpreter call
        ;  AX : address of code start
.proc   interpreter_run

        ; Init code pointer
        sta     cptr
        stx     cptr+1

.ifdef FB_MC
        ; Initialize the integer stack pointer before clear_data so that
        ; the memory-error path can use the normal print-string routine.
        lda     #STACK_SIZE
        sta     sptr
.endif

        ; Get memory for all variables and clear the values
        jsr     clear_data

.ifdef __ATARI5200__
        lda     #0
.else
        ; Close al I/O channels
        lda     #$70
:       tax
        lda     #CLOSE
        sta     ICCOM, x
        jsr     CIOV
        txa
        sec
        sbc     #$10
        bne     :-

        ; Clear TAB position, IO channel and IO error
        ;
        ; lda     #0  ; A == 0 from above
        sta     IOCHN
        sta     IOERROR
.endif
        ; Clears PRINT_COLOR and location 0 to allow a null-pointer representation
        ; for an empty string (length = 0).
        sta     PRINT_COLOR
        sta     0

.ifdef FASTBASIC_FP
        .importzp       DEGFLAG
        sta     DEGFLAG
.endif ; FASTBASIC_FP

        ; Sound off
        jsr     SOUND_OFF

        ; Store current stack position to rewind on error
        tsx
        stx     saved_cpu_stack

        ; Init stack-pointer
.ifndef FB_MC
        lda     #STACK_SIZE
        sta     sptr
.endif
.ifdef FASTBASIC_FP
        .importzp       fptr, FPSTK_SIZE
        lda     #FPSTK_SIZE
        sta     fptr
.endif ; FASTBASIC_FP

.ifdef FB_MC
        ; Run the machine-code program with the register contract already
        ; established (Y = sptr).
        ldy     sptr
        jmp     bytecode_start
.else
        ; Interpret opcodes
        jmp     next_instruction
.endif
.endproc

        ; Stores AX into stack, at return Y is the stack pointer.
.proc   pushAX
        sta     stack_l-1, y
        txa
        sta     stack_h-1, y
        dec     sptr            ; Note: PUSH_0 depends on return with Z flag not set!
        rts
.endproc

;.proc   EXE_DUP
;        jsr     pushAX
;        lda     stack_l-1, y
;        ldx     stack_h-1, y
;        jmp     next_instruction
;.endproc


        ; Manually define TOK_END to ensure it is token 0
.ifndef FB_MC
        .segment "JUMPTAB"
        .exportzp TOK_END
        .import   EXE_END
        .import   __JUMPTAB_RUN__

TOK_END = <(* - __JUMPTAB_RUN__)
         .word   EXE_END
.endif

; vi:syntax=asm_ca65
