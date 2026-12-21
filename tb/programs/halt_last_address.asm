; Instruction word addresses are hexadecimal.
000   BRA last
      .org 0x3FF
last:
3FF   HLT         ; normal halt with already advanced PC=1024
