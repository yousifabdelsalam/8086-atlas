; Loops · add the numbers 1..5 with LOOP (CX counts down)
#make_COM#
ORG 100h
        MOV CX, 5       ; how many times
        MOV AX, 0       ; running total
again:  ADD AX, CX      ; 5 + 4 + 3 + 2 + 1
        LOOP again      ; CX = CX - 1, jump while CX != 0
        MOV total, AX   ; total = 15 (000Fh)
        RET
total   DW ?
