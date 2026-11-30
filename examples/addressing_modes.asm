; Based-indexed addressing: MOV CX, [BX+SI], PUSH, CALL and INT 10h
#make_COM#
ORG 100h
start:  MOV AX, 1234h
        MOV BX, OFFSET arr
        MOV SI, 2
        MOV CX, [BX+SI]
        ADD AX, CX
        PUSH AX
        CALL show
        POP AX
        RET
show:   MOV AH, 0Eh
        MOV AL, 'A'
        INT 10h
        RET
arr     DW 0011h, 00FFh, 0A0Bh
