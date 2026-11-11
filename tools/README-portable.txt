LENS86 1.3 - 8086 TEACHING EMULATOR (PORTABLE, FULLY OFFLINE)
================================================================

Lens86 shows every 8086 instruction instead of only running it: what
changed, why, and how the data moved. It is made for teaching on a
projector.

START
-----
1. Copy this whole folder to a USB stick or to any folder on the PC.
   Keep all the files together. Put it near the top of the drive
   (for example E:\Lens86-1.3-portable): Windows cannot open files
   whose full path is longer than 260 characters, so very deep folders
   can stop the app from starting.
2. Double-click Lens86.exe.

Nothing is installed and nothing is downloaded. The app never uses the
network. It runs on Windows 10 and Windows 11 (64-bit).

The golden lecture program opens and loads by itself. Press F8 (or the
right arrow) to step through it.

DEEP FREEZE / LOCKED PCs
------------------------
* Run Lens86 from a USB stick (or a thawed drive). Your settings and the
  error logs are then kept in the "data" folder next to Lens86.exe and
  survive the reboot.
* If you copy it to a frozen drive, it still works, but your settings
  are reset after every reboot.
* No installation, no administrator rights and no firewall changes are
  needed.

KEYS
----
  F5                  Assemble and load the program
  F8 / Right arrow    Step forward  (Stage Mode: next beat,
                                     Chip View: next movement)
  F6 / Left arrow     Step back
  Shift + F8 / Right  Step over a CALL or INT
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

Too small to read on the projector? Settings -> Appearance & motion ->
Panels lets you hide panels (for example Memory or Instruction insight):
the others rearrange and grow into the space, with bigger text. Drag the
gaps between panels to resize them yourself (double-click a gap, or
"Reset panel sizes" in Settings, to go back to automatic). Ctrl + zooms
further; a panel that no longer fits then scrolls.

The source code has its own size: A- / A+ at the bottom of the source
panel (click the percentage to reset). It also applies in the editor.

The Instruction insight panel starts hidden so the stack gets a full
column (every word pushed, down to the oldest). Turn it back on in
Settings -> Panels. In Stage Mode an ALU block appears by itself.

Chip View (C) is dark by default; its bar has Light / Dark, Reset and the
speed buttons. Speed sets Run (F9) steps per second and how fast values
fly in Stage Mode and Chip View.

Every program must end with RET (or MOV AH, 4Ch then INT 21h). Lens86
warns when it does not, and stops instead of running past the end.

Lecture examples are in the "examples" folder (or use the Examples
button in the app).

IF SOMETHING GOES WRONG
-----------------------
Open Settings -> Diagnostics. Every error the app meets is listed there
with its details, and you can copy or save the list. The same messages
are written to data\logs\lens86-YYYYMMDD.log.

If Lens86.exe does not start at all, check that msvcp140.dll,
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
