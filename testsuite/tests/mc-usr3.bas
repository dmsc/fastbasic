' MC test: USR with three parameters, returns the first one
data ml() byte = $68,$68,$68,$68,$68,$AA,$68,$60
? usr(adr(ml),11,22,33)
? usr(adr(ml),44,55,66)
