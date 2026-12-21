; Instruction word addresses are hexadecimal.
000   MOV X, 5
001   MOV Y, 8
002   MOV A, X
003   CMP Y       ; N and C, A remains 5
004   TST Y       ; Z, A remains 5
005   HLT
