; 80386 real-mode lesson: registers, flags and scaled addressing.
ORG 100h

start:
    MOV EAX, 7FFFFFFFh
    ADD EAX, 1                ; signed overflow: EAX = 80000000h
    MOV AL, 80h               ; keep the upper 24 bits
    MOVSX ECX, AL             ; ECX = FFFFFF80h
    MOVZX EDX, AL             ; EDX = 00000080h

    MOV EBX, OFFSET words
    MOV ESI, 1
    MOV EDI, [EBX+ESI*4]      ; read four little-endian bytes
    SHL EDI, 4
    MOV [EBX+ESI*4], EDI
    RET

words DD 01020304h, 11223344h
