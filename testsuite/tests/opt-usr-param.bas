' Check host-only USR parameter reuse peephole.
NPTR = PEEK(0)
A = 0
PTR = NPTR
NPTR = USR(@USR_ECHO, PTR)
? NPTR
