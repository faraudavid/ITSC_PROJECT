; Instruction word addresses are hexadecimal.
000   MOV X, 3
001   NOT         ; A=0xFFFF, N set
002   .word 0x1C00 ; reserved opcode 0x07
003   HLT
