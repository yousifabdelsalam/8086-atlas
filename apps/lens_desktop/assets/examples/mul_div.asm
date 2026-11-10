; MUL and DIV · products land in AX (or DX:AX), quotients in AL/AX
#make_COM#
ORG 100h
        MOV AL, 25
        MOV BL, 12
        MUL BL          ; AX = 25 * 12 = 300 (012Ch), CF = OF = 1
        MOV BX, 1000
        MUL BX          ; DX:AX = 300 * 1000 = 300000 (0004:93E0h)
        MOV CX, 7
        DIV CX          ; AX = 42857 (A769h), DX = 1
        MOV AX, 100
        MOV BL, 7
        DIV BL          ; AL = 14 (quotient), AH = 2 (remainder)
        RET
