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

; Shared runtime support
; ----------------------
;
; This file contains the zero-page state, move helper, and standard program
; initialization used by both the bytecode interpreter and the MC compiler.
; The bytecode dispatcher itself remains in interpreter.asm.

        .export         start, interpreter_run, pushAX
        .export         compiled_code_lo, compiled_code_hi
        .export         stack_l, stack_h, stack_end

        .exportzp       interpreter_cptr
        .exportzp       IOCHN, IOERROR, tmp1, tmp2, tmp3, divmod_sign
        .exportzp       PRINT_COLOR
        .exportzp       move_source, move_dest, move_ins, move_loop
.ifdef FB_MC
        .exportzp       sptr, cptr, next_ins_incsp, next_instruction
        .exportzp       mc_a, mc_x, mc_vec
        .export         compiled_entry_lo, compiled_entry_hi
.else
        .importzp       sptr, cptr, next_instruction
.endif

        ; From clearmem.asm
        .import         clear_data
        .importzp       saved_cpu_stack

        ; From soundoff.asm
        .import         SOUND_OFF

        .include        "target.inc"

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
IOERROR:
        .res    1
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

interpreter_cptr = cptr

        ; Integer stack, 40 * 2 = 80 bytes
.define STACK_SIZE      40

        ; TODO: this should be in a header or configuration file:
.ifdef __ATARI5200__
        .data
        .import stack_start
.else
stack_start = $480
.endif

stack_l =       stack_start
stack_h =       stack_start + STACK_SIZE
stack_end =     stack_h + STACK_SIZE

        ; Code in zero page!
        .segment "INTERP": zeropage
.ifdef FB_MC
        ; Compatibility dispatch trampolines for runtime objects that still
        ; import these names.  Current MC tokens return directly via NEXT.
next_ins_incsp:
        inc     sptr
next_instruction:
        ldy     sptr
        rts
.endif

        ; MOVE routine - in ZP to make code smaller at preparing pointers
.proc   move_loop
        ; 14/15 cycles per iteration:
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

        ; Rest of runtime is in runtime segment
        .segment        "RUNTIME"
        .import         bytecode_start

        ; Main start for a compiled program, runs the bytecode/MC code.
start:
        lda     #<bytecode_start
::compiled_code_lo = * - 1
        ldx     #>bytecode_start
::compiled_code_hi = * - 1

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
        ; Close all I/O channels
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
        sta     IOCHN
        sta     IOERROR
.endif
        ; Clear PRINT_COLOR and location 0 to allow a null-pointer
        ; representation for an empty string (length = 0).
        sta     PRINT_COLOR
        sta     0

.ifdef FASTBASIC_FP
        .importzp       DEGFLAG
        sta     DEGFLAG
.endif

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
.endif

.ifdef FB_MC
        ; Run the machine-code program with the register contract already
        ; established (Y = sptr).
        ldy     sptr
        jmp     bytecode_start
::compiled_entry_lo = * - 2
::compiled_entry_hi = * - 1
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

; vi:syntax=asm_ca65
