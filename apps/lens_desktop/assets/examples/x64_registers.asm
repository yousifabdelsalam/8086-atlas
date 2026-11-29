; x86-64 (Core i9 class) 64-bit mode: 16 registers of 64 bits, flat memory.
; Set Settings > Processor to "x86-64" to run this file.
ORG 100h

start:
    MOV RAX, 123456789ABCDEF0h  ; a full 64-bit constant (10-byte MOV)
    MOV RBX, -1                 ; FFFFFFFFFFFFFFFF
    ADD RAX, RBX                ; RAX - 1, CF = 1
    MOV EAX, 5                  ; a 32-bit write clears bits 32-63 of RAX
    MOV R8, RAX                 ; the new registers R8-R15
    MOV R9B, 7                  ; ...and their byte, word, dword parts
    MOV SIL, 1                  ; low byte of RSI (needs a REX prefix)

    PUSH RAX                    ; PUSH / POP move 8 bytes
    POP R10

    MOV RSI, OFFSET table
    MOV RCX, 3
    XOR EDX, EDX                ; clears all of RDX
again:
    ADD RDX, [RSI+RCX*8-8]      ; scaled 64-bit addressing
    LOOP again                  ; LOOP counts with RCX
    MOV [total], RDX
    RET                         ; returns to 0: INT 20h ends the program

table DQ 10, 20, 30
total DQ 0
