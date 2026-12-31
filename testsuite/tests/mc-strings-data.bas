' MC test: strings, string arrays and DATA
DIM S$(5), T$
S$(0)="abc"
S$(1)=S$(0)
S$(1)=+"def"
T$="A""B"
DATA D() BYTE = 72,105
? S$(1)
? T$
? CHR$(D(0));CHR$(D(1))
