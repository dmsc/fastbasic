' MC call-argument optimization: 3/2/0 parameters, nested and tail calls
PROC Show A B C
  ? A;B;C
ENDPROC

PROC Add X Y
  RETURN X + Y
ENDPROC

PROC Zero
  RETURN 0
ENDPROC

PROC Tail A B
  ? A+B
  EXEC Show 1,2,3
ENDPROC

EXEC Show 4,5,6
? @Add(1, @Add(2, 3))
? @Zero() + 1
EXEC Tail 7,8
