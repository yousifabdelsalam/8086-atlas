/// Include files that ship with Lens86.
abstract final class BuiltInIncludes {
  static String? lookup(String name) => switch (name.trim().toLowerCase()) {
        'emu8086.inc' => emu8086Inc,
        _ => null,
      };
}

/// A from-scratch library compatible with the emu8086.inc macro and
/// procedure names. Procedures are created by their DEFINE_* macros, each of
/// which jumps over its own body so it can be placed anywhere.
///
/// PRINT_NUM needs DEFINE_PRINT_NUM_UNS too (it calls PRINT_NUM_UNS).
const emu8086Inc = r'''
; ---------------------------------------------------------------- macros

; PUTC char : print one character at the cursor
PUTC MACRO char
        PUSH    AX
        MOV     AL, char
        MOV     AH, 0Eh
        INT     10h
        POP     AX
ENDM

; GOTOXY col, row : move the cursor
GOTOXY MACRO col, row
        PUSH    AX
        PUSH    BX
        PUSH    DX
        MOV     AH, 02h
        MOV     DH, row
        MOV     DL, col
        MOV     BH, 0
        INT     10h
        POP     DX
        POP     BX
        POP     AX
ENDM

; PRINT 'text' : print text (kept inside the code)
PRINT MACRO sdat
        LOCAL   next_char, s_dcl, printed, skip_dcl
        PUSH    AX
        PUSH    SI
        JMP     skip_dcl
s_dcl   DB      sdat, 0
skip_dcl:
        LEA     SI, s_dcl
next_char:
        MOV     AL, CS:[SI]
        CMP     AL, 0
        JZ      printed
        INC     SI
        MOV     AH, 0Eh
        INT     10h
        JMP     next_char
printed:
        POP     SI
        POP     AX
ENDM

; PRINTN 'text' : print text and a new line
PRINTN MACRO sdat
        LOCAL   next_char, s_dcl, printed, skip_dcl
        PUSH    AX
        PUSH    SI
        JMP     skip_dcl
s_dcl   DB      sdat, 0Dh, 0Ah, 0
skip_dcl:
        LEA     SI, s_dcl
next_char:
        MOV     AL, CS:[SI]
        CMP     AL, 0
        JZ      printed
        INC     SI
        MOV     AH, 0Eh
        INT     10h
        JMP     next_char
printed:
        POP     SI
        POP     AX
ENDM

; CURSOROFF / CURSORON : hide or show the text cursor
CURSOROFF MACRO
        PUSH    AX
        PUSH    CX
        MOV     AH, 1
        MOV     CH, 28h
        MOV     CL, 09h
        INT     10h
        POP     CX
        POP     AX
ENDM

CURSORON MACRO
        PUSH    AX
        PUSH    CX
        MOV     AH, 1
        MOV     CH, 08h
        MOV     CL, 07h
        INT     10h
        POP     CX
        POP     AX
ENDM

; ------------------------------------------------------------ procedures

; SCAN_NUM : read a signed decimal number from the keyboard into CX
DEFINE_SCAN_NUM MACRO
        LOCAL   skip_proc, next_digit, minus, backspace, finished, positive_done, erase
        JMP     skip_proc
SCAN_NUM PROC NEAR
        PUSH    DX
        PUSH    AX
        PUSH    SI
        MOV     CX, 0
        MOV     SI, 0
next_digit:
        MOV     AH, 00h
        INT     16h
        CMP     AL, 0Dh
        JE      finished
        CMP     AL, 08h
        JE      backspace
        CMP     AL, '-'
        JE      minus
        CMP     AL, '0'
        JB      next_digit
        CMP     AL, '9'
        JA      next_digit
        MOV     AH, 0Eh
        INT     10h
        SUB     AL, '0'
        MOV     AH, 0
        MOV     DX, AX
        MOV     AX, CX
        PUSH    DX
        MOV     DX, 10
        MUL     DX
        POP     DX
        ADD     AX, DX
        MOV     CX, AX
        JMP     next_digit
minus:
        CMP     CX, 0
        JNE     next_digit
        CMP     SI, 0
        JNE     next_digit
        MOV     SI, 1
        MOV     AH, 0Eh
        INT     10h
        JMP     next_digit
backspace:
        CMP     CX, 0
        JNE     erase
        CMP     SI, 0
        JE      next_digit
        MOV     SI, 0
erase:
        PUSH    BX
        MOV     AX, CX
        MOV     DX, 0
        MOV     BX, 10
        DIV     BX
        MOV     CX, AX
        POP     BX
        MOV     AX, 0E08h
        INT     10h
        MOV     AX, 0E20h
        INT     10h
        MOV     AX, 0E08h
        INT     10h
        JMP     next_digit
finished:
        CMP     SI, 0
        JE      positive_done
        NEG     CX
positive_done:
        POP     SI
        POP     AX
        POP     DX
        RET
SCAN_NUM ENDP
skip_proc:
ENDM

; PRINT_NUM_UNS : print AX as an unsigned decimal number
DEFINE_PRINT_NUM_UNS MACRO
        LOCAL   skip_proc, divide, print_digits, done
        JMP     skip_proc
PRINT_NUM_UNS PROC NEAR
        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        MOV     CX, 0
        MOV     BX, 10
        CMP     AX, 0
        JNZ     divide
        MOV     AX, 0E30h
        INT     10h
        JMP     done
divide:
        CMP     AX, 0
        JZ      print_digits
        MOV     DX, 0
        DIV     BX
        PUSH    DX
        INC     CX
        JMP     divide
print_digits:
        POP     DX
        MOV     AL, DL
        ADD     AL, '0'
        MOV     AH, 0Eh
        INT     10h
        LOOP    print_digits
done:
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        RET
PRINT_NUM_UNS ENDP
skip_proc:
ENDM

; PRINT_NUM : print AX as a signed decimal number (needs PRINT_NUM_UNS)
DEFINE_PRINT_NUM MACRO
        LOCAL   skip_proc, positive
        JMP     skip_proc
PRINT_NUM PROC NEAR
        PUSH    AX
        CMP     AX, 0
        JNS     positive
        NEG     AX
        PUSH    AX
        MOV     AX, 0E2Dh
        INT     10h
        POP     AX
positive:
        CALL    PRINT_NUM_UNS
        POP     AX
        RET
PRINT_NUM ENDP
skip_proc:
ENDM

; PRINT_STRING : print the 0-terminated string at DS:SI
DEFINE_PRINT_STRING MACRO
        LOCAL   skip_proc, next_char, printed
        JMP     skip_proc
PRINT_STRING PROC NEAR
        PUSH    AX
        PUSH    SI
next_char:
        MOV     AL, [SI]
        CMP     AL, 0
        JZ      printed
        INC     SI
        MOV     AH, 0Eh
        INT     10h
        JMP     next_char
printed:
        POP     SI
        POP     AX
        RET
PRINT_STRING ENDP
skip_proc:
ENDM

; PTHIS : print the 0-terminated string that follows CALL PTHIS
DEFINE_PTHIS MACRO
        LOCAL   skip_proc, next_char, printed
        JMP     skip_proc
PTHIS PROC NEAR
        PUSH    BP
        MOV     BP, SP
        PUSH    AX
        PUSH    SI
        MOV     SI, [BP+2]
next_char:
        MOV     AL, CS:[SI]
        INC     SI
        CMP     AL, 0
        JZ      printed
        MOV     AH, 0Eh
        INT     10h
        JMP     next_char
printed:
        MOV     [BP+2], SI
        POP     SI
        POP     AX
        POP     BP
        RET
PTHIS ENDP
skip_proc:
ENDM

; GET_STRING : read a line into DS:DI (buffer size in DX), 0-terminated
DEFINE_GET_STRING MACRO
        LOCAL   skip_proc, wait_key, add_char, done, empty_buffer
        JMP     skip_proc
GET_STRING PROC NEAR
        PUSH    AX
        PUSH    CX
        PUSH    DI
        PUSH    DX
        MOV     CX, 0
        CMP     DX, 1
        JBE     empty_buffer
        DEC     DX
wait_key:
        MOV     AH, 0
        INT     16h
        CMP     AL, 0Dh
        JE      done
        CMP     AL, 8
        JNE     add_char
        JCXZ    wait_key
        DEC     CX
        DEC     DI
        MOV     AX, 0E08h
        INT     10h
        MOV     AX, 0E20h
        INT     10h
        MOV     AX, 0E08h
        INT     10h
        JMP     wait_key
add_char:
        CMP     CX, DX
        JAE     wait_key
        MOV     [DI], AL
        INC     DI
        INC     CX
        MOV     AH, 0Eh
        INT     10h
        JMP     wait_key
done:
empty_buffer:
        MOV     BYTE PTR [DI], 0
        POP     DX
        POP     DI
        POP     CX
        POP     AX
        RET
GET_STRING ENDP
skip_proc:
ENDM

; CLEAR_SCREEN : clear the screen and put the cursor at the top left
DEFINE_CLEAR_SCREEN MACRO
        LOCAL   skip_proc
        JMP     skip_proc
CLEAR_SCREEN PROC NEAR
        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        MOV     AX, 0600h
        MOV     BH, 07h
        MOV     CX, 0
        MOV     DX, 184Fh
        INT     10h
        MOV     AH, 02h
        MOV     BH, 0
        MOV     DX, 0
        INT     10h
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        RET
CLEAR_SCREEN ENDP
skip_proc:
ENDM
''';
