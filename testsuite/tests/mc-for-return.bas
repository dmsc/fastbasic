' RETURN inside rewritten FOR loops must remove only that loop's FOR_EXIT
' cleanup tokens, matching the innermost-first nesting order.
? "nested"
proc f n
 for i=1 to 3
  for j=1 to 3
   if i*10+j=n then return i*10+j
  next
 next
 return 0
endproc
? @f(12)
? @f(33)
? @f(99)
? "outer_fast"
proc h n
 z=3
 for i=1 to 2
  for j=1 to z
   z=1
   if i*10+j=n then return i*10+j
  next
 next
 return 0
endproc
? @h(11)
? @h(22)
? @h(99)
? "inner_fast"
proc k n
 y=2
 for i=1 to y
  for j=1 to 2
   if i*10+j=n then return i*10+j
  next
  y=0
 next
 return 0
endproc
? @k(11)
? @k(22)
? @k(99)
? "after_inner"
proc m n
 for i=1 to 3
  for j=1 to 3
   q=i*10+j
  next
  if i*10=n then return i
 next
 return 0
endproc
? @m(20)
? @m(99)
? "two_returns"
proc r n
 for i=1 to 5
  if i=n+2 then return i*10
  if i=n then return i
 next
 return 0
endproc
? @r(0)
? @r(5)
