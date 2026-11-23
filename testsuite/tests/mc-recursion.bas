' MC test: PROC/function recursion depth 20
PROC Sum N
  IF N=0 THEN RETURN 0
  RETURN N + @Sum(N-1)
ENDPROC

PROC Show N
  ? N
ENDPROC

? @Sum(20)
EXEC Show 7
