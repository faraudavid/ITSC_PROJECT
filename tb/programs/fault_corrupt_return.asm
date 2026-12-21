; Instruction word addresses are hexadecimal.
000   JMP callee
001   HLT
callee:
002   MOV X, -1
003   STS X, 0    ; overwrite the real return address with 0xFFFF
004   RET         ; commits PC, then invalid fetch faults
