; Instruction word addresses are hexadecimal.
000   MOV X, 90
001   TST X       ; A stays 0, Z set
fill:
002   PUSH X      ; 512 successful writes; push 513 must fault
003   BRA fill
004   HLT
