; mc-dumpops-stub.asm: compact token dump without operands
; ---------------------------------------------------------
;
; Linked instead of mc-dumpops.asm by the compact fbcimc-dump tool.

        .export         mc_dump_operands

        .segment "MCGEN"
mc_dump_operands:
        rts

; vi:syntax=asm_ca65
