; Instruction word addresses are hexadecimal.
000   MOV X, 0x5A
001   MOV Y, 0x3C
002   MOV A, X
003   AND Y       ; 0x0018
004   OR Y        ; 0x003C
005   XOR X       ; 0x0066
006   NOT         ; 0xFF99
007   LSR 1       ; 0x7FCC
008   LSL 1       ; 0xFF98
009   RSR 4       ; 0x8FF9
00A   RSL 4       ; 0xFF98
00B   HLT
