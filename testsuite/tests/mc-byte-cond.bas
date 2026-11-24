' MC byte value conditions: PEEK leaves X = 0
DIM A(4) BYTE
A(0)=0
A(1)=5
IF A(0)
 ? 1
ELSE
 ? 0
ENDIF
IF A(1)
 ? 1
ELSE
 ? 0
ENDIF
IF NOT A(0)
 ? 1
ELSE
 ? 0
ENDIF
IF NOT A(1)
 ? 1
ELSE
 ? 0
ENDIF
