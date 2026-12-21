; Instruction word addresses are hexadecimal.
000   MOV X, 7
001   MOV Y, 42
002   PUSH X
003   STS Y, 1    ; effective 1024 must not alias DMEM[0]
004   HLT
