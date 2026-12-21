; Instruction word addresses are hexadecimal.
000   MOV X, 5     ; counter, decreasing from 5 to 1
001   MOV Y, 0     ; running sum
loop:
002   MOV A, Y
003   ADD X
004   MOV Y, A
005   MOV A, X
006   DEC
007   MOV X, A
008   BRZ done
009   BRA loop
done:
00A   MOV A, Y
00B   HLT
