; mc-debug-stub.asm: no-op debug hook for stream tools without a dumper
; ----------------------------------------------------------------
;
; The parse tool links this instead of mc-debug.asm.  Returning carry clear
; lets the stream front end continue to its parser-state report.

        .export         mc_debug_after_passes

        .segment "MCGEN"
mc_debug_after_passes:
        clc
        rts

; vi:syntax=asm_ca65
