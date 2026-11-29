; Chapter 7 - memory to port and an unsigned sample/threshold comparison.
; Atlas latches writes to simulated ports, so no hardware input is needed.
ORG 100h

INPUT_PORT EQU 8F00h
OUTPUT_PORT EQU 8C00h
THRESHOLD EQU 5Bh

begin:
    MOV SI, OFFSET samples
    MOV CX, 15
    MOV DX, 037Bh
send_samples:
    MOV AL, [SI]
    OUT DX, AL
    INC SI
    LOOP send_samples

    MOV DX, INPUT_PORT
    MOV AL, 60h
    OUT DX, AL             ; Seed the simulated input latch.
    IN AL, DX
    CMP AL, THRESHOLD
    JB below
    MOV BL, 2
    MUL BL
    JMP SHORT send_result
below:
    XOR AX, AX
send_result:
    MOV DX, OUTPUT_PORT
    OUT DX, AX             ; 00C0h, sent as two bytes.
    HLT

samples DB 01h, 02h, 03h, 04h, 05h, 06h, 07h, 08h
        DB 09h, 0Ah, 0Bh, 0Ch, 0Dh, 0Eh, 0Fh
END begin
