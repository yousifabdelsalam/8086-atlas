# Dependencies

Every third-party package needs a one-line reason. Versions are pinned by the
committed `pubspec.lock`.

| Package | Used by | Reason |
|---|---|---|
| `flutter_lints` (dev) | all | Lint rules required by the brief. |
| `test` (dev) | pure-Dart packages | The standard Dart test runner. |
| `file_selector` | lens_desktop | Native Windows open/save dialogs (first-party flutter.dev plugin, works offline). |
| `flutter_test` (dev, SDK) | Flutter packages | Widget and golden screenshot tests. |

Runtime dependencies of the pure-Dart packages: **none** beyond the SDK.
`lens_ui` and the desktop app use only the Flutter SDK (widgets; Material only
for the text editor and popup menu) plus `file_selector`.

Bundled assets: IBM Plex Sans, IBM Plex Sans Arabic and JetBrains Mono (SIL Open Font License 1.1,
licence files in `packages/lens_ui/assets/fonts/`), downloaded once from the
official IBM/plex and JetBrains/JetBrainsMono repositories.
