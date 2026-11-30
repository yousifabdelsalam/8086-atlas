8086 ATLAS KIT - ONE USB STICK FOR ANY CLASSROOM PC
====================================================

Double-click Start-8086Atlas.cmd. It checks the PC and starts the right
version by itself. Everything is offline; nothing is installed.

WHAT IS INSIDE
--------------
windows64\   8086Atlas.exe for 64-bit Windows 10 / 11 (the fastest).
web\         The same app inside a browser, for every other PC
             (32-bit Windows, Windows 7 / 8).
web\browser\firefox\   A portable Firefox ESR 115 (if you added it).
             The browser version then never depends on the PC's own,
             possibly old, browser.

WHICH SCENARIO, WHAT HAPPENS
----------------------------
1. 64-bit Windows 10 / 11
   Start-8086Atlas.cmd opens windows64\8086Atlas.exe. If the native package is
   incomplete or returns a startup error, the launcher opens the web app.

2. 32-bit Windows or Windows 7 / 8, including 64-bit Windows 7 (older lab PCs)
   Start-8086Atlas.cmd opens the browser version: a small black window
   (keep it open) and then the browser. Press F11 for full screen.
   With web\browser\firefox present it uses that Firefox; otherwise the
   PC's default browser, which must be Chrome 109 or Firefox 115.

3. The page says the browser is too old, or stays on "starting"
   Add the portable Firefox ESR 115 (see web\README.txt) and start again.

4. The black window closes at once / "PowerShell" is blocked
   The PC's policy stops the small local server. Ask IT to allow
   web\serve.ps1, or use scenario 6.

5. It runs but the animations stutter
   Settings -> Lite mode: On, and Stage Mode motion: Quick.

6. Nothing above works
   Connect a 64-bit Windows 10 / 11 laptop to the projector and run
   windows64\8086Atlas.exe from this same stick.

Keep the whole kit near the top of the stick (for example E:\8086 Atlas),
and run it from the stick so settings survive a reset at restart.
