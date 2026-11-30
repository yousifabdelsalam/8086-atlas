; Arithmetic and logic: use the Result and Flags beats to follow each operation.
ORG 100h

    MOV AL, 69h
    AND AL, D6h           ; Mask bits 0, 3 and 5. AL = 40h.
    OR AL, 16h
    XOR AL, 17h
    NOT AL
    NEG AL

    MOV AX, 0FFFFh
    MOV DX, 0
    ADD AX, 1
    ADC DX, 0             ; Add the carry to the high word.
    SUB AX, 1
    SBB DX, 0             ; Subtract the borrow from the high word.
    INC AX
    DEC AX
    CMP AX, 0FFFFh

    MOV AX, 25
    MOV BL, 12
    MUL BL                ; AX = 300.
    MOV BL, 7
    DIV BL                ; AL = 42 and AH = 6.

    MOV AX, 891Ah
    MOV CL, 2
    SAR AX, CL            ; The 8086 uses CL for counts greater than one.
    SHL AX, 1
    SHR AX, 1
    ROL AL, 1
    ROR AL, 1
    STC
    RCL AL, 1
    RCR AL, 1
    HLT
END
