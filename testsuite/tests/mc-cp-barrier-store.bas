' A store after a control-flow barrier must not become a constant, even
' when the condition does not read a variable that CP could fold first.
IF PEEK(0)=123 THEN X=5
? X
