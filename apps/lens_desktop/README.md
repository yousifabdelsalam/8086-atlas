# Lens86 desktop (doctor app)

The instructor's Windows app: projector view, Stage Mode, Memory & Stack
Spotlight, editor, and the diagnostics terminal.

## Run

```bash
flutter run -d windows
```

The app starts with the last opened file, or the golden lecture program.

## Keyboard

| Key | Action |
|---|---|
| F5 | Assemble and load |
| → / F8 / PageDown | Step forward (Stage: next beat, Chip: next movement) |
| Shift+→ / Shift+F8 | Step over CALL / INT |
| ← / F6 / PageUp | Step back (works in Stage, Chip and Spotlight too) |
| F9 | Run / pause |
| Space | Next beat (Stage Mode) |
| S / C / M | Stage Mode / Chip View / Memory spotlight |
| H | Stage Mode: hide / show the explanation card |
| Esc | Back to full view |
| B | Blank the projector |
| E | Edit the program |
| Ctrl + / Ctrl − | Zoom |
| F2 | Breakpoint on the next line |
| Ctrl+O / Ctrl+S | Open / save |

When a program waits for a key (INT 21h/01h, INT 16h…), the status strip turns
amber and whatever you type goes to the program.

## Errors and the diagnostics terminal

Settings → **Diagnostics** shows every log record live:

* assembler errors and warnings (`asm.*` codes, with the fix),
* emulator notices (divide error, unsupported BIOS service, missing `$`…),
* storage problems (settings, files, logs),
* every uncaught exception — framework (`FlutterError.onError`), platform
  (`PlatformDispatcher.onError`) and async (root zone) — with its stack trace.

Filter by level and area, search by text or code, expand a row for the stack
trace and context, copy or save what is visible, or open the log folder.
**Raise test error** throws an uncaught error on purpose so you can see the
pipeline work. A red badge on the Settings button counts new errors.

Full history is kept in `%APPDATA%\Lens86\logs\lens86-YYYYMMDD.log` (7 days).
Settings live in `%APPDATA%\Lens86\settings.json`; a damaged file falls back
to defaults and is reported in the terminal.

## Architecture

```
lib/
  main.dart, bootstrap.dart   guarded zone, error hooks, logging, DI
  app.dart                    theme, scale-to-window, Lite mode monitor
  core/                       di (AppScope), errors, logging, platform paths
  features/
    workspace/   domain (SourceDocument, AssemblerService, repositories)
                 data (isolate assembler, file dialogs, bundled examples)
                 presentation (WorkspaceController, CodeEditor)
    session/     domain (EmulatorSession) · data (MachineSession,
                 ProgramInfoMapper) · presentation (SessionController)
    stage/       StageController (beats, motion, Auto)
    projector/   ProjectorPage, top bar
    settings/    domain · data (JSON) · presentation (controller, page)
    diagnostics/ DiagnosticsTerminal
```

Controllers depend on interfaces (`AssemblerService`, `SourceFileRepository`,
`ExampleRepository`, `EmulatorSession`, `SettingsRepository`); the concrete
classes are chosen only in `AppServices.create`. Tests swap them for
in-memory fakes.

## Tests and screenshots

```bash
flutter test                      # behaviour + golden screenshots
flutter test --update-goldens     # regenerate test/goldens/*.png
```

`test/goldens/projector_step4.png` and `test/goldens/stage_beat4.png` are the
M4 review screenshots (golden program, step 4 / Stage Mode beat 4).

## Building the Windows installer

Everything is bundled; the app never touches the network.

1. Build the release:
   ```bash
   flutter build windows --release
   ```
   Output: `build\windows\x64\runner\Release\` (`lens_desktop.exe`, the
   Flutter engine DLL, `data\` with fonts, examples and the AOT snapshot).
2. **Plain zip** (works where installers are blocked): zip the whole
   `Release` folder. Students' and halls' PCs also need the Microsoft Visual
   C++ 2015–2022 x64 runtime; copy `msvcp140.dll`, `vcruntime140.dll` and
   `vcruntime140_1.dll` (from `C:\Windows\System32` of a machine that has the
   runtime, or from the VC++ redistributable) next to `lens_desktop.exe` so
   no separate install is needed.
3. **Inno Setup**: point a script's `[Files]` section at the `Release` folder
   (recursive) plus the three VC++ DLLs, install to
   `{autopf}\Lens86`, add a Start-menu shortcut. Inno Setup produces one
   offline `setup.exe`.
4. **MSIX** (milestone M7): add the `msix` dev dependency and run
   `dart run msix:create`; some halls block MSIX, which is why the zip / Inno
   options exist.

Milestone M7 will script steps 2–4 and verify them on a clean Windows 10 VM
with the network disabled.
