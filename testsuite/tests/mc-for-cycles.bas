' The native MC compiler must use the specialized FOR loop rewrite.
' Falling back to the generic FOR runtime is correct but much slower.
FOR I=1 TO 20000
NEXT
? I
