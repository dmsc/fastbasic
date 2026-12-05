' Constant-limit/step FOR loops, rewritten by the MC backend.
' Single-assignment constant used by the loops below.
cq=127
' Two stores: not a constant.
cc=5
' DIM creates the variable, but the read is before the only store.
dim dv
x=dv
dv=9
' Address taken by INC: not a constant.
v=5
inc v
' Read from a PROC body: still a constant.
k=7
' Constant step.
cs=2

? "pos"
for i=1 to 3
 ? i
next
? i
? "neg"
for i=3 to 1 step -1
 ? i
next
? i
? "zero"
for i=0 to 0
 ? i
next
? i
? "norun+"
for i=1 to 0
 ? 999
next
? i
? "norun-"
for i=0 to 1 step -1
 ? 999
next
? i
? "step2"
for i=0 to 6 step 2
 ? i
next
? i
? "stepm2"
for i=6 to 0 step -2
 ? i
next
? i
? "neginit"
for i=-3 to 3 step 3
 ? i
next
? i
? "exit"
for i=1 to 10
 if i=4 then exit
 ? i
next
? i
? "varinit"
a=2
for i=a to 4
 ? i
next
? i
? "nested"
for i=1 to 2
 for j=1 to 3
  ? i*10+j
 next
next
? i
? j
? "large"
for i=250 to 260
 ? i
next
? i
? "wrapneg"
for i=-32760 to -32750 step 2
 ? i
next
? i
? "ret"
proc f n
 for i=1 to 5
  if i=n then return i
 next
 return 0
endproc
? @f(3)
? @f(9)

? "constvar"
s=0
for i=0 to cq
 s=s+i
next
? s
? i
? "constexpr"
s=0
for i=1 to cq-1
 s=s+i
next
? s
? i
? "conststep"
s=0
for i=cq to cq-2 step -1
 s=s+i
next
? s
? i
? "conststepvar"
s=0
for i=0 to 10 step cs
 s=s+i
next
? s
? i
? "notconst"
if cq>0 then cc=7
s=0
for i=0 to cc
 s=s+i
next
? s
? i
? "readfirst"
? x
s=0
for i=0 to dv
 s=s+i
next
? s
? i
? "twostores"
proc setq
 q=3
endproc
q=9
exec setq
s=0
for i=0 to q
 s=s+i
next
? s
? i
? "incvar"
s=0
for i=0 to v
 s=s+i
next
? s
? i
? "proc_read"
proc showk
 ? k>0
 ? k
endproc
exec showk
