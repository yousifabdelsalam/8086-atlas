; Lectures 4-5, the 64-bit forms (x86-64 mode, Settings > Processor).
ORG 100h

start:
; MUL / DIV with 64-bit operands use RDX:RAX (Chapter 5)
    MOV RAX, 0FFFFFFFFFFFFFFFFh
    MOV RCX, 2
    MUL RCX                     ; RDX:RAX = 1:FFFFFFFFFFFFFFFE
    MOV RAX, 1000
    XOR EDX, EDX
    MOV RBX, 7
    DIV RBX                     ; RAX = 142 (quotient), RDX = 6
    MOV RAX, -100
    CQO                         ; RDX:RAX = -100
    IDIV RBX                    ; RAX = -14, RDX = -2

; Shifts: "SHL RAX,50" from the shift table (Chapter 5)
    MOV RAX, 1
    SHL RAX, 50                 ; RAX = 0004000000000000h
    SAR RAX, 2
    ROL RAX, 4

; Sign and zero extension
    MOV EAX, -5
    CDQE                        ; RAX = FFFFFFFFFFFFFFFB
    MOVSXD R11, EAX
    MOVZX R12, BYTE PTR [b]

; XADD (80486 and later)
    MOV RAX, 10
    MOV RBX, 3
    XADD RAX, RBX               ; RAX = 13, RBX = 10

; IN / OUT stay 8, 16 or 32 bits: there is no IN RAX (the slide's RAX
; is not a real form).
    MOV DX, 60h
    IN AL, DX
    RET

b DB 0F0h
