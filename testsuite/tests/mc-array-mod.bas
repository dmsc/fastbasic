' MC: INC/DEC on array elements use the fused address path
DIM A(4)
FOR I=0 TO 4
  A(I)=I
NEXT
INC A(2)
DEC A(4)
? A(2)
? A(4)
