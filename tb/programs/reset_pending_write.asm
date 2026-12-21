; Instruction word addresses are hexadecimal.
000   MOV X, 42
001   STORE X, 0   ; commits before reset
002   NOT          ; A=0xFFFF, N set
003   MOV Y, 7
004   STORE Y, 0   ; testbench resets before the write edge
005   HLT
