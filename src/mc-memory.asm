; MC compiler memory placeholders.
;
; BYTECODE is the output staging segment.  bytecode_start itself is defined by
; mc-start.asm at the start of CODE.  HEAP defines __HEAP_RUN__/__HEAP_SIZE__
; and is aligned to a page by the linker configuration.
        .segment "BYTECODE"
        .byte   0

        .segment "HEAP"
        .res    1
