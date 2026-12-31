' DATA label addresses must move with their extracted block.
DATA Target() BYTE = 1,2,3,4
DATA Ptr() BYTE = Target,99,100

? DPEEK(ADR(Ptr)) = ADR(Target)
? Ptr(2);",";Ptr(3)
