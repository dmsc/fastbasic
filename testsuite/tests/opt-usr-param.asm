; USR routine for opt-usr-param: discard one parameter and return 42.
        .segment        "CODE"
        .export         USR_ECHO
USR_ECHO:
        pla
        pla
        lda     #42
        ldx     #0
        rts
