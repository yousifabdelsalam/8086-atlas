8086 ATLAS 1.4 - 8086 TEACHING EMULATOR (PORTABLE, FULLY OFFLINE)
================================================================

8086 Atlas shows every 8086 instruction instead of only running it: what
changed, why, and how the data moved. It is made for teaching on a
projector.

START
-----
1. Copy this whole folder to a USB stick or to any folder on the PC.
   Keep all the files together. Put it near the top of the drive
   (for example E:\8086-Atlas-1.4-portable): Windows cannot open files
   whose full path is longer than 260 characters, so very deep folders
   can stop the app from starting.
2. Double-click 8086Atlas.exe.

Nothing is installed and nothing is downloaded. The app never uses the
network. It runs on Windows 10 and Windows 11 (64-bit).
For older PCs (for example 32-bit Windows 7) use the browser version
instead: the 8086-Atlas-<version>-web folder.

The addressing-modes example opens and loads by itself. Press the right
arrow (or the Step button) to step through it.

PCs THAT RESET AT RESTART / LOCKED PCs
------------------------
* Run 8086 Atlas from a USB stick (or a thawed drive). Your settings and the
  error logs are then kept in the "data" folder next to 8086Atlas.exe and
  survive the reboot.
* If you copy it to a frozen drive, it still works, but your settings
  are reset after every reboot.
* No installation, no administrator rights and no firewall changes are
  needed.

KEYS
----
  Ctrl+E / F5         Assemble and leave the editor
  Right arrow         Step forward  (Stage Mode: next beat,
                                     Chip View: next movement)
  Left arrow          Step back
  Shift + Right       Step over a CALL or INT
  F9                  Run / pause
  S                   Stage Mode (dimmed screen, one moving "light")
  H                   Stage Mode: hide / show the explanation card
  C                   Chip View (the 8086 data path)
  M                   Memory & Stack Spotlight
  E                   Edit the program
  B                   Blank the projector
  Esc                 Back to the full view
  Ctrl + / Ctrl -     Zoom
  F2                  Breakpoint on the next line
  Ctrl+O / Ctrl+S     Open / save a .asm file

In Stage Mode you can drag the caption card anywhere (double-click it to
let it place itself again), resize it with its corner handle, and hide it
with H or its x button.

YOUR OWN LAYOUT
---------------
Every panel has its own place and size, and nothing moves by itself.
* Point at the top edge of a panel: a small handle appears. Drag it to
  move the panel. A- / A+ on it change that panel's text size; Hide hides
  the panel.
* Drag any edge or corner of a panel to resize only that panel. Edges
  snap to the other panels. A list panel (memory, stack, source) made
  shorter shows fewer rows; made taller it shows more.
* Hiding a panel (Settings -> Panels, or Hide on its handle) leaves the
  others where they are. A panel you show again returns to its old place,
  or to the largest free area.
* Settings -> Panel layout: "Arrange now" tidies everything once,
  "Auto-arrange" does it on every show / hide (off by default), "Lock
  layout" hides the handles while presenting.

TEXT
----
Settings -> Text size (also Ctrl + / Ctrl -), Text weight (thicker text
for the back of the room) and Text colour. The source code has its own
A- / A+ at the bottom of the source panel (also used by the editor).

STACK
-----
The stack is one scrollable column in emu8086 order: the oldest word
(FFFE) at the top, growing downward. Each word says what it is (PUSH AX,
a return address, return to DOS). The SP marker slides when SP changes; a
popped word stays visible, struck through, because POP does not erase
memory. The panel stays on the stack when the program prints: a dot on
the Screen tab shows there is new output (Settings -> Stack and screen
switches automatically instead).

The Screen tab starts at 160% text size. Use A- or A+ above the output
to adjust it, and scroll to see the rest of the DOS screen.

Chip View (C) is dark by default; its bar has Light / Dark, Reset and the
speed buttons. Stage Mode and Chip View each start at 0.5 step/s and
can go down to 0.1 step/s. The main toolbar controls Run (F9) speed.

8086 Atlas stops when execution reaches the end of the assembled code.
END marks the end of the assembly source. Use RET for a DOS COM program,
or MOV AH, 4Ch then INT 21h for an explicit DOS exit.

Example programs are in the "examples" folder (or use the Examples
button in the app).

IF SOMETHING GOES WRONG
-----------------------
Open Settings -> Diagnostics. Every error the app meets is listed there
with its details, and you can copy or save the list. The same messages
are written to data\logs\lens86-YYYYMMDD.log.

If 8086Atlas.exe does not start at all, check that msvcp140.dll,
vcruntime140.dll and vcruntime140_1.dll are next to it (they are part of
this folder).

NOT IN THIS VERSION
-------------------
Live sync with students' phones and laptops needs a local network
between this PC and the students; it is planned for a later version.

LICENCES
--------
Fonts: IBM Plex Sans and JetBrains Mono, SIL Open Font License 1.1
(see the "licenses" folder). Microsoft Visual C++ runtime files are
redistributed under the Visual Studio redistributable terms.
