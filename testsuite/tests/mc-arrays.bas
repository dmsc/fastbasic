' MC test: arrays and strings
DIM A(5), B(5) BYTE, S$(3)
FOR I=0 TO 5
  A(I)=I*I
  B(I)=I+10
NEXT I
S$(0)="abc"
S$(1)="def"
? A(5)
? B(5)
? S$(0);S$(1)
' An array-lvalue FOR keeps using the generic loop path, but its initial
' store needs the computed element address preserved across SADDR.
FOR A(1)=1 TO 3
  ? A(1)
NEXT
? A(1)
