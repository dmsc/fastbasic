; ----------------------------------------------------------------------
; ZX02 decompressor for fbhelp (ca65 version)
; ----------------------------------------------------------------------
;
; Based on dmsc/zx02 6502/zx02-optim.asm (MADS syntax), translated
; to ca65.  Code under MIT license, see the zx02 repository LICENSE.

        .zeropage

offset_hi:      .res  1
; zx0_src aliases buf_ptr, zx0_dst aliases tmp_ptr and pntr aliases str_ptr,
; set before decoding (str_ptr/tmp_ptr are dead across reads and decoding).
bitr:           .res  1

        .code

; Entry from load_fbh: zx0_src/zx0_dst are set and Z=0 (the high byte of
; chunk_table_base is nonzero), so skip the fixed-buffer setup below.
zx02_decompress_at:
        bne     init_decode

; Regular entry: zx0_src (buf_ptr) is already set to the input; initialize
; the fixed chunk output pointer.
zx02_decompress:
        lda     #<chunk_buf
        sta     zx0_dst
        lda     #>chunk_buf
        sta     zx0_dst+1

init_decode:
        ldx     #0
        stx     offset_hi
        lda     #$80
        sta     bitr
        lda     #$ff
        sta     pntr

decode_literal:
        inx
        jsr     get_elias

cop0:
        lda     (zx0_src), y
        inc     zx0_src
        bne     :+
        inc     zx0_src+1
:       sta     (zx0_dst), y
        inc     zx0_dst
        bne     :+
        inc     zx0_dst+1
:       dex
        bne     cop0

        asl     bitr
        bcs     dzx0s_new_offset

        inx
        jsr     get_elias

dzx0s_copy:
        lda     zx0_dst+1
        sbc     offset_hi
        sta     pntr+1

cop1:
        ldy     zx0_dst
        lda     (pntr), y
        ldy     #0
        sta     (zx0_dst), y
        inc     zx0_dst
        bne     :+
        inc     zx0_dst+1
        inc     pntr+1
:       dex
        bne     cop1

        asl     bitr
        bcc     decode_literal

dzx0s_new_offset:
        inx
        jsr     get_elias
        beq     zx02_exit
        dex
        txa
        lsr     A
        sta     offset_hi

        lda     (zx0_src), y
        inc     zx0_src
        bne     :+
        inc     zx0_src+1
:       ror     A
        eor     #$ff
        sta     pntr

        ldx     #1
        jsr     elias_skip1
        inx
        bcc     dzx0s_copy

elias_get:
        asl     bitr
        rol     A
        tax

get_elias:
        asl     bitr
        bne     elias_skip1
        lda     (zx0_src), y
        inc     zx0_src
        bne     :+
        inc     zx0_src+1
:       rol     A
        sta     bitr

elias_skip1:
        txa
        bcs     elias_get
zx02_exit:
        rts
