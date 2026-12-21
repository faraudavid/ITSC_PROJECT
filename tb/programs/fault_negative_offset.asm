; Instruction word addresses are hexadecimal.
000   MOV X, 7
001   MOV Y, 42
002   PUSH X
003   STS Y, -1   ; 1022 is in the stack region but below SP
004   HLT
