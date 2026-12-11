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

        .export         start, pushAX
        .export         stack_l, stack_h, stack_end

        .exportzp       IOCHN, IOERROR, tmp1, tmp2, tmp3, divmod_sign
        .exportzp       PRINT_COLOR, COLOR, saddr, array_ptr, BASIC_TOP
        .exportzp       usr_vec, saved_cpu_stack
        .exportzp       move_source, move_dest, move_ins, move_loop
.ifdef FB_MC
        .exportzp       sptr
        .export         compiled_entry_lo, compiled_entry_hi
.else
        .importzp       sptr, cptr, next_instruction
.endif
        .exportzp       fptr, DEGFLAG

        ; From clearmem.asm
        .import         clear_data

        ; From soundoff.asm
        .import         SOUND_OFF

        .include        "target.inc"

        ; Here we have all the ZP usage for the runtime
        .segment        "RTZP": zeropage

tmp1:           .res    2
tmp2:           .res    2
tmp3:           .res    2
saved_cpu_stack:.res    1
IOCHN:          .res    1
IOERROR:        .res    1
PRINT_COLOR:    .res    1

        ; Runtime tail used by the compiler parser overlays.  Keep this order:
        ; the 2-byte pairs are aliased as the parser pointer block.
COLOR:          .res    1       ; First two should be preserved over parser + MC optimizer
DEGFLAG:        .res    1
divmod_sign:    .res    1
saddr:          .res    2
usr_vec:        .res    2
fptr:           .res    1
rtzp_pad:       .res    2       ; Padding, we need 2 extra ZP locations for the parser
array_ptr:      .res    2
BASIC_TOP = array_ptr

        ; With no self-modifying code, we need 2 more ZP locations
.ifdef NO_SMCODE
        .exportzp       tmp4
tmp4 = rtzp_pad
.endif

        ; MC needs the stack pointer
.ifdef FB_MC
 .ifdef NO_SMCODE
sptr:           .res    1
 .else
sptr = rtzp_pad
 .endif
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

stack_l =       stack_start
stack_h =       stack_start + STACK_SIZE
stack_end =     stack_h + STACK_SIZE

        ; Code in zero page!
        .segment "INTERP": zeropage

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

        ; Bytecode Compiled program initialization
.ifndef FB_MC
        .export         interpreter_run
        .exportzp       interpreter_cptr
        .export         compiled_code_lo, compiled_code_hi
interpreter_cptr = cptr

        lda     #<bytecode_start
::compiled_code_lo = * - 1
        ldx     #>bytecode_start
::compiled_code_hi = * - 1

        ; Main interpreter call
        ;  AX : address of code start
interpreter_run:

        ; Init code pointer
        sta     cptr
        stx     cptr+1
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
        sta     DEGFLAG
.endif

        ; Sound off
        jsr     SOUND_OFF

        ; Store current stack position to rewind on error
        tsx
        stx     saved_cpu_stack

        ; Init stack-pointer
        ldy     #STACK_SIZE
        sty     sptr

.ifdef FASTBASIC_FP
        .importzp       FPSTK_SIZE
        lda     #FPSTK_SIZE
        sta     fptr
.endif

.ifdef FB_MC
        ; Run the machine-code program with the register contract already
        ; established (Y = sptr).
        .import mc_compiler_start
        jmp     mc_compiler_start
::compiled_entry_lo = * - 2
::compiled_entry_hi = * - 1
.else
        ; Interpret opcodes
        jmp     next_instruction
.endif

        ; Stores AX into stack, at return Y is the stack pointer.
.proc   pushAX
        sta     stack_l-1, y
        txa
        sta     stack_h-1, y
        dec     sptr            ; Note: PUSH_0 depends on return with Z flag not set!
        rts
.endproc

.ifdef FB_MC
        ; Compatibility helper for MC runtime objects.  Generated MC code
        ; returns directly with RTS macros, so this does not belong in ZP.
        .export         next_ins_incsp
next_ins_incsp:
        inc     sptr
        ldy     sptr
        rts
.endif

; vi:syntax=asm_ca65
