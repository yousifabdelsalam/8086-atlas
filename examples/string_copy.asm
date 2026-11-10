; Strings · copy a message with REP MOVSB, then print it
#make_COM#
ORG 100h
        CLD                     ; SI and DI move forward
        LEA SI, source
        LEA DI, target
        MOV CX, length_
        REP MOVSB               ; one byte per step until CX = 0
        LEA DX, target
        MOV AH, 09h             ; DOS: print '$'-terminated text
        INT 21h
        RET
source  DB 'Hello, 8086!$'
length_ EQU $ - source
target  DB 13 DUP(?)
