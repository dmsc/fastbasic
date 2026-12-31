' Direct coverage for MC peephole rules 41, 56, 63, 64, 66, 119 and 120.
' The rule numbers are the global indices used by the generated rule table.
DIM V(1)
DIM D
DIM B
DIM C

' Rule 41: symbolic byte address with a computed value.
V(0) = 2
POKE @@TMPCHR, V(0) * 5
? PEEK(@@TMPCHR)

' Rule 56: INC through a variable address.
B = 1
INC B
? B

' Rule 63: CALL followed by RET becomes a tail jump.
PROC Tail
  ? "tail"
ENDPROC
PROC Caller
  EXEC Tail
  RETURN
ENDPROC
EXEC Caller

' Rule 64: NOT + conditional branch.
B = 0
IF NOT B THEN ? "not"

' Rule 66: De Morgan on NOT A AND B.
D = 0
B = 1
C = 2
IF D = 0 AND B <> C THEN ? "dm"

' Rule 119: constant equality branch.
B = 5
IF B = 5 THEN ? "eq"

' Rule 120: constant inequality branch.
IF B <> 6 THEN ? "ne"
