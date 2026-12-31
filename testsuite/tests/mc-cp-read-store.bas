' A plain read directly before a store must not be mistaken for one of the
' constant value tokens (TOK_NUM, TOK_BYTE, TOK_0 or TOK_1).
a=127
b=5
dim dv
x=dv
dv=9
? x
