' MC: INC/DEC on variable-indexed array elements.
DIM A(4)
FOR I=0 TO 4
  A(I)=I
NEXT
K = A(2)
INC A(K)
K = A(4)
DEC A(K)
K = A(0)
DEC A(K)
? A(2)
? A(4)
? A(0)
