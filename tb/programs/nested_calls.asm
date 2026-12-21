; Instruction word addresses are hexadecimal.
; main calls outer(7), which returns inner(7, 9) + 1 = 17.
000   MOV X, 0
001   PUSH X      ; outer return slot
002   MOV X, 7
003   PUSH X      ; outer arg1
004   MOV X, 42   ; live caller values, not procedure arguments
005   MOV Y, 84
006   JMP outer
007   POP X       ; discard outer arg1 after X/Y have been restored
008   POP X       ; retrieve outer result from the stack
009   MOV A, X
00A   HLT
outer:
00B   PUSH X
00C   PUSH Y
00D   MOV X, 0
00E   PUSH X      ; inner return slot
00F   MOV Y, 9
010   PUSH Y      ; inner arg2 (push right to left)
011   LDS X, 5    ; outer arg1, accounting for the two inner pushes
012   PUSH X      ; inner arg1
013   MOV X, 70   ; live outer values, distinct from inner's arguments
014   MOV Y, 90
015   JMP inner
016   POP X       ; discard inner arg1 after X/Y have been restored
017   POP X       ; discard inner arg2
018   POP X       ; retrieve inner result (16)
019   MOV A, X
01A   INC
01B   MOV X, A
01C   STS X, 4    ; outer return slot, now that the inner frame is gone
01D   POP Y
01E   POP X       ; restore main's registers
01F   RET
inner:
020   PUSH X
021   PUSH Y
022   LDS X, 3    ; inner arg1 = 7
023   LDS Y, 4    ; inner arg2 = 9
024   MOV A, X
025   ADD Y
026   MOV X, A
027   STS X, 5    ; inner return slot = 16
028   POP Y
029   POP X       ; restore outer's registers
02A   RET
