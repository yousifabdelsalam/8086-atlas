8086 ATLAS - BROWSER VERSION (FOR PCs THAT CANNOT RUN 8086Atlas.exe)
================================================================

8086Atlas.exe needs 64-bit Windows 10 or 11. This folder is the same app
running inside a web browser instead, for older PCs such as 32-bit
Windows 7. It is still fully offline: nothing is installed, nothing is
downloaded, and no other computer can reach it.

START
-----
1. Copy this whole folder to a USB stick (keep the files together).
2. Double-click Start-8086Atlas.cmd.
   A small black window opens ("8086 Atlas - keep this window open") and
   the browser opens 8086 Atlas. Keep the black window open while you teach;
   closing it stops 8086 Atlas.
3. Press F11 in the browser for full screen.

WHICH BROWSER
-------------
8086 Atlas needs a browser from 2022 or newer. On Windows 7 that means:
  * Firefox ESR 115 (the last Firefox for Windows 7), or
  * Chrome 109 (the last Chrome for Windows 7).
Internet Explorer does not work.

If the PC has no such browser (or a reset at restart removes it), put a
portable copy on the USB stick:
  browser\firefox\firefox.exe      (a Firefox ESR 115 32-bit folder), or
  browser\chrome\chrome.exe        (a Chrome 109 32-bit folder)
Start-8086Atlas.cmd uses that copy automatically and keeps its settings in
the "data" folder here, so they survive the reboot.

SPEED ON AN OLD PC
------------------
The first start can take up to a minute. In Settings -> Lite mode choose
"On" if the animations stutter; Stage Mode motion "Quick" also helps.

WHAT IS DIFFERENT FROM 8086Atlas.exe
---------------------------------
* Open uses the browser's file dialog; Save downloads the .asm file to
  the browser's Downloads folder.
* Settings are kept by the browser (in data\ when you use the supplied
  browser), not in a settings file.
* There are no log files; Settings -> Diagnostics still lists every error
  and can save the list.
* INCLUDE can only use the built-in emu8086.inc.

IF IT DOES NOT START
--------------------
* "PowerShell" blocked: ask IT to allow running serve.ps1 from this
  folder. It only serves these files to this PC (127.0.0.1).
* A blank or "too old" page: the browser is too old. Use Firefox ESR 115
  or Chrome 109 as described above.
* The black window shows the address (http://127.0.0.1:8686/). You can
  type it into the browser yourself.
