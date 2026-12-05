' USR_CALL must keep a watched-variable FOR loop generic.
DATA ret() BYTE = $60
v=3
s=0
for i=0 to v
  x=USR(ADR(ret))
  s=s+i
next
? s;",";i
