' MC test: constant byte stores through a computed address.
DIM A(7) BYTE

FOR I=0 TO 7
  A(I)=1
NEXT I
? A(0)
? A(7)

A(3)=0
? A(3)

K=5
A(K)=9
? A(5)
