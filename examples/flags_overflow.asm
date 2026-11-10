; Flags · the same bits, two meanings
#make_COM#
ORG 100h
        MOV AL, 7Fh     ; +127, the largest signed byte
        ADD AL, 1       ; 80h: OF = 1 (signed overflow), SF = 1, CF = 0, AF = 1
        MOV AL, 0FFh    ; 255 unsigned, -1 signed
        ADD AL, 1       ; 00h: CF = 1 (unsigned carry), ZF = 1, OF = 0
        MOV AL, 5
        CMP AL, 7       ; 5 - 7: CF = 1 (5 < 7 unsigned), SF = 1
        RET
