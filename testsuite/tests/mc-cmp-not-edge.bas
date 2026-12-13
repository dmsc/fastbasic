' MC comparison negation edge cases.
A=32637
? NOT (A>32637)
? NOT (A>32767)
? NOT (A<32637)
? NOT (A<-32768)

A=32638
? NOT (A>32637)
? NOT (A>32767)

A=-32768
? NOT (A<-32768)
? NOT (A>-32768)
? NOT (A<32767)

A=32767
? NOT (A>32637)
? NOT (A>32767)
? NOT (A<32767)
