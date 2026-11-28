; Smoke test for the MC unit-test harness.

        .include        "mc-unit.inc"

        .segment "RUNTIME"
        .export         mc_test_start
mc_test_start:
        jsr     mc_test_init
        jmp     mc_test_pass

; vi:syntax=asm_ca65
