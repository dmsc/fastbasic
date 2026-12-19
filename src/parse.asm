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

; Parser state machine interpreter
; --------------------------------

        .export         parser_start, parser_error, parser_skipws, parser_emit_byte, parser_inc_opos
        ; Parser state
        .exportzp       bptr, bpos, bmax, linenum, buf_ptr
        .exportzp       loop_sp, var_sp, parse_err
.ifdef FB_MC
        .exportzp       mc_parser_tail, mc_parser_loop
        .exportzp       mc_parser_reloc
.endif
        ; Output state
        .exportzp       opos
        ; From actions.asm
        .importzp       VT_WORD, VT_STRING, VT_FLOAT, VT_UNDEF
        .importzp       VT_ARRAY_WORD, VT_ARRAY_BYTE, VT_ARRAY_STRING, VT_ARRAY_FLOAT
        .importzp       LT_PROC_DATA, LT_PROC_2, LT_DO_LOOP, LT_REPEAT, LT_WHILE_1
        .importzp       LT_WHILE_2, LT_FOR_1,LT_FOR_2, LT_EXIT, LT_IF, LT_ELSE, LT_ELIF
        ; From alloc.asm
        .import         alloc_prog
        .importzp       prog_ptr, end_ptr, BASIC_TOP
        ; From vars.asm
        .exportzp       var_count, label_count
        ; From runtime.asm
        .importzp       COLOR, IOERROR, PRINT_COLOR, PRINT_RTAB_ARG
        .import         putc
        ; From interpreter.asm
        .importzp       DEGFLAG, DEGFLAG_DEG, DEGFLAG_RAD, saved_cpu_stack
        .import         EXE_END, PMGMODE, PMGBASE
        ; Interpreted commands
        .import         CLEAR_DATA, SOUND_OFF
.ifdef FASTBASIC_FP
        ; FujiNet commands
        .import         FUJI_NOPEN, FUJI_NOPEN_CONST, FUJI_COMMON
.endif
        ; From errors.asm
        .import         error_msg_list
        .importzp       ERR_PARSE, ERR_NO_ELOOP, ERR_LABEL, ERR_TOO_LONG

.ifdef FB_MC
        ; Streaming source reader (fbcimc-stream.asm)
        .import         mc_next_line
.endif

        .segment "IDEZP": zeropage
buf_ptr:.res 2
bmax:   .res 1
parse_err:      .res 1  ; Error to report if the statement does not parse
pptr:   .res 1

; This variables are cleared in one loop:
zp_clear_start:
pptr_hi:.res 1
opos:           .res 1
linenum:        .res 2
loop_sp:        .res 1
var_sp:         .res 1
label_count:    .res 1
var_count:      .res 1
zp_clear_end:

.ifdef FB_MC
; Parser-only scratch, dead after parse.  Exported as blocks so later
; compiler passes can overlay their own zero-page state.
mc_parser_tail = pptr
mc_parser_loop = loop_sp
.assert pptr_hi = pptr + 1, lderror, "parser scratch layout"
.assert var_sp = loop_sp + 1, lderror, "parser scratch layout"
; The MC compiler has no bytecode relocation amount; reserve the same
; two-byte parser scratch slot for peephole state.
mc_parser_reloc:.res 2
.assert mc_parser_reloc = mc_parser_loop + 4, lderror, "parser scratch layout"
.endif

        .code
        .include "atari.inc"

; Use LBUFF as line buffer
; line_buf        = LBUFF

; Use (INBUFF)+CIX as our parser pointer
bptr    = INBUFF
bpos    = CIX
; And some math-pack routines not exported
INTLBUF = $DA51
SKBLANK = $DBA1
parser_skipws   = SKBLANK

;; Parser SM commands:
SM_EXIT =       0
SM_RET  =       1
SM_ERET =       2

; Emit opcodes 2..31 encode 1..15 bytes: n = opcode >> 1.
; Low bit 1 continues after emitting, low bit 0 returns after emitting.
SM_ERET_1 =     2
SM_EMIT_1 =     3
SM_ERET_2 =     4
SM_EMIT_2 =     5
SM_ERET_3 =     6
SM_EMIT_3 =     7
SM_ERET_4 =     8
SM_EMIT_4 =     9
SM_ERET_5 =     10
SM_EMIT_5 =     11
SM_ERET_6 =     12
SM_EMIT_6 =     13
SM_ERET_7 =     14
SM_EMIT_7 =     15
SM_ERET_8 =     16
SM_EMIT_8 =     17
SM_ERET_9 =     18
SM_EMIT_9 =     19
SM_ERET_10=     20
SM_EMIT_10=     21
SM_ERET_11=     22
SM_EMIT_11=     23
SM_ERET_12=     24
SM_EMIT_12=     25
SM_ERET_13=     26
SM_EMIT_13=     27
SM_ERET_14=     28
SM_EMIT_14=     29
SM_ERET_15=     30
SM_EMIT_15=     31
SM_EMIT_N=      32

; Combined terminators: "RET + EXIT", "RET + RET" and "EMIT one byte +
; RET + EXIT".  These replace common trailing pairs in the generated state
; tables, saving one byte each.  Values above the largest literal character
; used in the syntax files.
SM_RET_END =    $7A
SM_RET_RET =    $7B
SM_ERET_END =   $7C

        .include "basic.inc"
        .include "basic.asm"

; Now, the rest of the code
        .code

        .importzp       laddr_ptr, laddr_buf

lbl_chk_nxt:
        lda     (laddr_buf), y
        beq     parser_error    ; unresolved label, return with Y=1 : ERR_LABEL

        ; Note: C = 0 from above!
        lda     laddr_buf
        adc     #4
        sta     laddr_buf
        bcc     :+
        inc     laddr_buf+1
:

; Check if all labels are defined
parse_eof:
        ldy     #1
        .assert ERR_LABEL = 1, error, "Parser depends on ERR_LABEL = 1"
        lda     laddr_buf
        cmp     laddr_ptr
        lda     laddr_buf+1
        sbc     laddr_ptr+1
        bne     lbl_chk_nxt

        ; Check if parser stack is empty
        ldy     #ERR_NO_ELOOP
        lda     loop_sp
        bne     parser_error

        ;lda     #TOK_END       ; Already A=0 from above
        .assert TOK_END = 0, error, "Parser depends on TOK_END = 0"
        clc
        bcc     emit_const      ; Exit after emit

.proc parser_fetch
        inc     pptr
        bne     :+
        inc     pptr+1
:       ldy     #0
        lda     (pptr),y
::rts1: rts
.endproc

emit_sub:
        jsr     parser_fetch
emit_const:
parser_emit_byte:
        ldy     opos
        sta     (prog_ptr),y
parser_inc_opos:
        inc     opos
        bne     rts1
too_long:
        ldy     #ERR_TOO_LONG
        ; Fall through

.proc parser_error
        ; Prints error message in Y
        ; Message is stored shifted, and bit 0 set for the last byte
ploop:  lda     error_msg_list, y
        iny
        lsr     ; Restore character, shift end bit to C
        php     ; Save C
        jsr     putc
        plp     ; Restore C
        bcc     ploop
        ; C is set at end, signaling error
        ; Exit restoring stack, allowing calls from depth into the parser
        jmp     EXE_END
.endproc


;       Parser start and initialization
parser_start:
        tsx
        stx     saved_cpu_stack
        lda     #0
        ldx     #zp_clear_end - zp_clear_start
zp_clear:
        sta     zp_clear_start, x
        dex
        bpl     zp_clear

parse_line:
        ldx     #0
        stx     bpos
        stx     bmax

.ifdef FB_MC
        jsr     mc_next_line
        bcs     parse_eof
.else
        lda     buf_ptr
        cmp     end_ptr
        lda     buf_ptr+1
        sbc     end_ptr+1
        bcs     parse_eof
.endif

        ; Reads a line
        inc     linenum
        bne     :+
        inc     linenum+1
:

.proc   ucase_line
        ; Point parsing buffer pointer to line buffer
        jsr     INTLBUF

        ; Convert to uppercase and copy to line buffer
        ;ldx     #0   ; X is 0 from above, assume INTLBUF does not overwrite X.
        ldy     #$FF
loop:
        iny
        lda     (buf_ptr), y
loop_redo:
        sta     (bptr), y
        cmp     #$9B
        beq     ucase_end       ; End upper-casing, C=1
        cpy     #$FF
        beq     too_long        ; Line longer than 255 characters

        cmp     #'"'
        bne     skip_str        ; Skip string constants
        txa
        eor     #1
        tax
skip_str:
        cpx     #1
        beq     loop
        sbc     #'a'-1
        cmp     #'z'-'a'+1
        bcs     loop
        adc     #'A'
        bcc     loop_redo

ucase_end:
.endproc

        ; C=1 always from above
        ; Point buf_ptr to next line
        tya
        adc     buf_ptr
        sta     buf_ptr
        bcc     :+
        inc     buf_ptr+1
:

parse_start:
        ; Parse statement, pptr+1=0 on input
        ldx     #ERR_PARSE
        stx     parse_err
        ldx     #<(PARSE_START-1)
        ldy     #>(PARSE_START-1)

        ; Parser sub
parser_sub:
        lda     pptr+1
        pha
        lda     pptr
        pha
        stx     pptr
        sty     pptr+1
        tsx
        cpx     #16
        bcc     too_long
        ; Always skip WS at start of new token
        jsr     parser_skipws

        ; Process one line of the parser definition
ploop_line:
        ; Store input and output position
        lda     bpos
        pha
        lda     opos
        pha

        ; Parser loop
ploop:
        ; Read next parser instruction
        jsr     parser_fetch
ploop_nofetch:
        bmi     pcall
        ; Combined RET+EXIT / RET+RET / EMIT+RET+EXIT terminators
        cmp     #SM_RET_END
        bcc     ploop_normal
        cmp     #SM_ERET_END
        bcc     pexit_ok
        beq     pemit_ret
ploop_normal:
        cmp     #SM_EMIT_N
ploop_tax:
        tax
        bcs     match_char
        .assert SM_EXIT = 0, error, "SM_EXIT must be 0"
        beq     pexit_err
        dex
        .assert SM_RET  = 1, error, "SM_RET must be 1"
        beq     pexit_ok
        ; Opcodes 2..31: emit n bytes, then return or continue.
        ; emit_sub preserves carry, which selects the tail.
        lsr
        tax
:       jsr     emit_sub
        dex
        bne     :-
        bcc     pexit_ok
        beq     ploop

        ; Character match
match_char:
        ldy     bpos
        cmp     #'a'
        bcc     match
        lda     #'.'
        cmp     (bptr),y
        beq     matched_dot
        txa
        eor     #32 ; To uppercase
match:
        cmp     (bptr),y
        bne     ploop_nextline
        inc     bpos
        bne     ploop

pcall:
        cmp     #SMB_STATE_START
        bcc     pcall_ext
        jmp     pcall_state
pcall_ext:
        asl
        tay
        lda     SM_TABLE_ADDR+1,y
        ldx     SM_TABLE_ADDR,y
pcall_ml:
        clc                     ; ML subs are called with carry clear
        jsr     call_ax1
        bcc     ploop
        bcs     ploop_nextline

pemit_ret:
        jsr     emit_sub

pexit_ok:
        pla
        pla
        pla
        sta     pptr
        pla
        sta     pptr+1
        bne     ploop

        ; Parser returned, alloc program space
        jsr     alloc_prog

        ; Check if we are at end of line
        ldy     bpos
        inc     bpos
        lda     (bptr), y
        eor     #':'            ; Colon: continue parsing line
        bne     :+
        jmp     parse_start
:

        ; Current syntax file always checks for EOL at the end of parsing,
        ; no need to check here
;        eor     #$9B^':'
;        bne     set_parse_error

        ; End parsing of current line
        jmp     parse_line

        ; Matched a dot (abbreviated statement), skips over all remaining chars
matched_dot:
        iny
        sty     bpos
skip_chars:
        jsr     parser_fetch
        bmi     ploop_nofetch
        cmp     #SM_RET_END
        bcs     ploop_nofetch
        cmp     #SM_EMIT_N
        bcs     skip_chars
        bcc     ploop_tax

call_ax1:
        pha
        txa
        pha
        rts

pexit_err:
        pla
        ; sta     opos  ; // Ignored
        pla
        ; sta     bpos  ; // Ignored
        pla
        sta     pptr
        pla
        beq     set_parse_error
        sta     pptr+1
        ; fall through

        ; Match failed, save position, unroll and go to next line or exit
ploop_nextline:
        ldy     bpos
        cpy     bmax
        bcc     :+
        sty     bmax
:
        pla
        sta     opos
        pla
        sta     bpos

        ldy     #0

skip_nextline:
        iny
        lda     (pptr),y
        cmp     #SM_RET_END
        bcc     skip_normal
        cmp     #SM_RET_RET
        beq     skip_ok
        cmp     #SM_ERET_END+1
        bcs     skip_normal
        ; RET_END or ERET_END: no more alternatives, fail this machine.
skip_fail:
        pha
        pha
        jmp     pexit_err
skip_ok:
        pha
        pha
        jmp     pexit_ok
skip_normal:
        cmp     #SM_EMIT_N      ; Note: comparisons sorted for faster skip
        bcs     skip_nextline
        tax
; When skipping, we can't find an SM_EXIT before a RET:
;        .assert SM_EXIT = 0, error, "SM_EXIT must be 0"
;        beq     pexit_err
        dex
        .assert SM_RET  = 1, error, "SM_RET must be 1"
        beq     go_ploop
        ; Emit length = opcode >> 1, carry = continue flag
        lsr
        tax
:       iny                     ; Skip emitted bytes
        dex
        bne     :-
        bcs     skip_nextline
go_ploop:
        tya
        ; clc                   ; C is 0 from above
        adc     pptr
        sta     pptr
        bcc     :+
        inc     pptr+1
:       jmp     ploop_line

set_parse_error:
        ldy     parse_err
        jmp     parser_error

        ; Internal table call: base address plus one-byte table offset
pcall_state:
        tay                     ; Y = call byte
        lsr                     ; Group index = call byte >> 4
        lsr
        lsr
        lsr
        tax
        lda     SM_STATE_BASE_LO - SM_STATE_GROUP0,x
        clc
        adc     SM_STATE_LO - SMB_STATE_START,y
        pha                     ; Save low byte
        lda     SM_STATE_BASE_HI - SM_STATE_GROUP0,x
        adc     #0
        tay
        pla
        tax
        jmp     parser_sub

; vi:syntax=asm_ca65
