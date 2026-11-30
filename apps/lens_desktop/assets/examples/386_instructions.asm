; 80386 instructions - choose the 80386 processor before loading.
ORG 100h

    MOV EAX, 0FFFFFFFFh
    MOV ECX, 2
    MUL ECX                ; EDX:EAX = 00000001:FFFFFFFE.
    DIV ECX                ; EAX = FFFFFFFF and EDX = 0.

    MOV EAX, -7
    MOV ECX, 3
    IMUL ECX               ; EDX:EAX = -21.
    IDIV ECX               ; EAX = -7 and EDX = 0.

    CMP EAX, 0
    SETL BL                ; Signed negative: BL = 1.
    SETGE BYTE PTR [result]
    MOV ECX, 10000h
    JCXZ only_cx_zero      ; The low 16 bits are zero.
    HLT
only_cx_zero:
    JECXZ done             ; The full ECX is still nonzero.
    XOR ECX, ECX
    JECXZ done
done:
    HLT

result DB 0
END
