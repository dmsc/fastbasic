' Rules 11, 13, 37, 143 and 144 only update optimizer state; they never
' rewrite the token stream.  Rules 133 and 134 are guard markers for
' conditional RETURN; the visible rewrite is done by the later branch and
' return rules.  This test checks the resulting output and colors.
GR.1
DIM C
DIM R
C = 64

' Constant color, dynamic color, then short strings.
? #6, COLOR(32) "AB"; COLOR(C) "CD"; "EF"

' A PROC call resets the tracked I/O channel and color state.
PROC Nop
ENDPROC
? #6, COLOR(32) "GH";
EXEC Nop
? #6, "IJ"

' Conditional return forms.
PROC Bare
  IF R THEN RETURN
  ? "bare-fall"
ENDPROC
PROC Zero
  IF R THEN RETURN 0
  RETURN 1
ENDPROC
R = 0 : EXEC Bare : ? @Zero()
R = 1 : EXEC Bare : ? @Zero()
? "done"
