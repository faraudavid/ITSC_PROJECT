; Instruction word addresses are hexadecimal.
000   BRA last
      .org 0x3FF
last:
3FF   INC         ; executes at 1023; next fetch faults at 1024
