; Instruction word addresses are hexadecimal.
000   MOV X, 1
001   MOV A, X
002   INC         ; FLAGS = 0
003   BRZ fail    ; not taken
004   BRN fail    ; not taken
005   BRC fail    ; not taken
006   BRO fail    ; not taken
007   MOV A, X
008   CMP X       ; Z only
009   BRZ zero    ; taken
00A   BRA fail
zero:
00B   DEC         ; A=0, Z
00C   DEC         ; A=-1, C and N
00D   BRN negative ; taken
00E   BRA fail
negative:
00F   BRC borrow  ; taken
010   BRA fail
borrow:
011   MOV A, X
012   LSL 15      ; A=0x8000
013   DEC         ; A=0x7FFF, O only
014   BRO overflow ; taken
015   BRA fail
overflow:
016   BRA done    ; skips failure marker
fail:
017   MOV X, -1
done:
018   HLT
