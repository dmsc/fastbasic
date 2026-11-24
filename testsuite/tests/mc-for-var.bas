' FOR loops whose limit is a variable that is not written in the body.
? "pos"
n=5
for i=0 to n
 ? i
next
? i
? "neg"
m=3
for i=m to 0 step -1
 ? i
next
? i
? "norun"
z=0
for i=-1 to z step -1
 ? 99
next
? i
? "step2"
s=6
for i=0 to s step 2
 ? i
next
? i
? "exit"
e=10
for i=0 to e
 if i=3 then exit
 ? i
next
? i
? "read"
rv=2
for i=0 to rv
 ? rv
next
? i
? "self"
for i=0 to i
 ? i
 if i>2 then exit
next
? i
? "vneg"
lo=1
hi=3
for i=hi to lo step -1
 ? i
next
? i
? "addstore"
bv=5
for i=0 to bv
 bv=bv+2
 ? i
 if i>10 then exit
next
? i
? bv
? "substore"
av=5
for i=0 to av
 av=2-av
 ? i
next
? i
? av
? "write"
w=5
for i=0 to w
 w=0
 ? i
next
? i
? w
? "call"
proc clr
 c=0
endproc
c=5
for i=0 to c
 exec clr
 ? i
next
? i
? c
? "inc"
v=5
for i=0 to v
 dec v
 ? i
next
? i
? v
? "nested"
k=5
for i=0 to k
 for k=0 to 1
  ? i*10+k
 next
next
? i
? k
