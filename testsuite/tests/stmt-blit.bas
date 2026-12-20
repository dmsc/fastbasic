' Test statements "BLIT"
DIM S(63) BYTE
DIM D(127) BYTE
FOR I=0 TO 63 : S(I)=I : NEXT
FOR I=0 TO 127 : D(I)=255 : NEXT

' Copy 3 bytes x 4 rows, pitches 4 and 8
BLIT ADR(S), ADR(D), 3, 4, 4, 8
FOR I=0 TO 31
  ? D(I);",";
NEXT
?

' Zero width or rows copies nothing
BL. ADR(S), ADR(D), 0, 4, 4, 8
BL. ADR(S), ADR(D), 3, 0, 4, 8
? D(0);",";D(8);",";D(16);",";D(24)

' MOVE still works after BLIT
MOVE ADR(S)+1, ADR(D), 3
? D(0);",";D(1);",";D(2)

' Pitches crossing page boundaries exercise the pointer high-byte carry.
DIM P(639) BYTE
DIM Q(639) BYTE
FOR I=0 TO 639 : P(I)=I&255 : NEXT
BLIT ADR(P)+200, ADR(Q)+210, 5, 4, 100, 100
? Q(210);",";Q(310);",";Q(410);",";Q(510)
