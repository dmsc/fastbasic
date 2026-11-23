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
