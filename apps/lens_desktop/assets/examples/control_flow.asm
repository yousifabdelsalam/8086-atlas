; Program control: compare signed values, then follow near and far transfers.
#make_exe#
.CODE

begin:
    MOV AL, 80h
    CMP AL, 1
    JL signed_lower        ; Signed -128 < 1. SF and OF differ.
    JMP SHORT failed

signed_lower:
    XOR AX, AX
    MOV CX, 3
again:
    CALL add_count         ; Inspect the return address on the stack.
    LOOP again
    JCXZ call_far          ; AX is 6 and CX is 0.
failed:
    HLT
call_far:
    CALL far_lesson        ; A far call also saves CS.
    JMP FAR PTR finished

add_count PROC NEAR
    ADD AX, CX
    RET
add_count ENDP

FARCODE SEGMENT
far_lesson PROC FAR
    NOP
    RET                    ; Encoded as RETF because this procedure is FAR.
far_lesson ENDP
finished:
    HLT
FARCODE ENDS
END begin
