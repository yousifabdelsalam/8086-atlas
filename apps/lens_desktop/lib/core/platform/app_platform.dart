import 'package:lens_common/lens_common.dart';

import '../../features/settings/domain/app_settings.dart';
import '../../features/workspace/domain/workspace.dart';
import 'app_platform_io.dart' if (dart.library.js_interop) 'app_platform_web.dart' as impl;

/// Everything that differs between 8086Atlas.exe (64-bit Windows) and the
/// browser build (for PCs the .exe cannot run on, such as 32-bit Windows 7):
/// where settings and logs live, how files are opened and saved, and how the
/// assembler runs. The rest of the app never touches `dart:io`.
abstract interface class AppPlatform {
  /// Running in a browser tab.
  bool get isBrowser;

  /// Settings live next to the program (USB stick), not in a user profile.
  bool get portable;

  /// For Settings → About: where settings and logs are kept.
  String get storageNote;

  /// Folder with the log files, or null when there is none (browser).
  String? get logFolder;

  SettingsRepository get settingsRepository;
  AssemblerService get assembler;
  SourceFileRepository get files;

  /// Opens today's log file; null when the platform has no log files.
  Result<LogSink>? openLogFile({void Function(Object error)? onBroken});

  /// Saves [text] where the user chooses (a file dialog, or a browser
  /// download). False when cancelled.
  Future<bool> saveText(String suggestedName, String text);

  /// Shows the log folder in the file manager.
  Future<void> revealLogs();
}

/// The platform this build runs on.
AppPlatform createAppPlatform() => impl.createAppPlatform();
