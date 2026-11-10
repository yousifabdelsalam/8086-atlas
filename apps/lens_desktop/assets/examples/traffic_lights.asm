; Devices · drive the traffic lights on port 4
; bit = approach * 3 + lamp   (approach N=0 E=1 S=2 W=3, lamp R=0 Y=1 G=2)
#make_COM#
#start=traffic_lights.exe#
ORG 100h
        MOV CX, 2               ; two full cycles
cycle:  MOV AX, 0000001100001100b   ; N/S green, E/W red
        OUT 4, AX
        MOV AX, 0000001010001010b   ; N/S yellow, E/W red
        OUT 4, AX
        MOV AX, 0000100001100001b   ; N/S red, E/W green
        OUT 4, AX
        MOV AX, 0000010001010001b   ; N/S red, E/W yellow
        OUT 4, AX
        LOOP cycle
        MOV AX, 0000001001001001b   ; all red
        OUT 4, AX
        RET
