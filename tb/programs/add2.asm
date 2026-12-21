; Instruction word addresses are hexadecimal.
000   MOV X, 0     ; reserve return slot
001   PUSH X
002   MOV X, 20    ; arg2
003   PUSH X
004   MOV X, 10    ; arg1
005   PUSH X
006   JMP add2
007   POP X       ; discard arg1
008   POP X       ; discard arg2
009   POP X       ; result
00A   HLT
add2:
00B   PUSH X      ; save caller registers
00C   PUSH Y
00D   LDS X, 3    ; arg1
00E   LDS Y, 4    ; arg2
00F   MOV A, X
010   ADD Y
011   MOV X, A
012   STS X, 5    ; return slot
013   POP Y
014   POP X
015   RET
