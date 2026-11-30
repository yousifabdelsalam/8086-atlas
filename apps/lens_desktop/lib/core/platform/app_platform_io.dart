import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:lens_common/lens_common.dart';

import '../../features/settings/data/json_settings_repository.dart';
import '../../features/settings/domain/app_settings.dart';
import '../../features/workspace/data/workspace_data.dart';
import '../../features/workspace/domain/workspace.dart';
import '../logging/file_log_sink.dart';
import 'app_paths.dart';
import 'app_platform.dart';

AppPlatform createAppPlatform() => IoPlatform(AppPaths.resolve());

/// 8086Atlas.exe: files on disk, native dialogs, the assembler in an isolate.
final class IoPlatform implements AppPlatform {
  IoPlatform(this.paths, {AssemblerService? assembler, SourceFileRepository? files})
    : assembler = assembler ?? const IsolateAssemblerService(),
      files = files ?? const FileSourceRepository();

  final AppPaths paths;

  @override
  final AssemblerService assembler;

  @override
  final SourceFileRepository files;

  @override
  bool get isBrowser => false;

  @override
  bool get portable => paths.portable;

  @override
  String get storageNote =>
      '${paths.portable ? 'Portable mode: settings and logs are kept in the "data" folder next to 8086Atlas.exe '
                '(run it from a USB stick on PCs that reset at restart).' : 'Settings and logs are kept in your Windows profile.'}\n'
      'Settings: ${paths.settings.path}\nLogs: ${paths.logs.path}';

  @override
  String? get logFolder => paths.logs.path;

  @override
  SettingsRepository get settingsRepository => JsonSettingsRepository(paths.settings);

  @override
  Result<LogSink>? openLogFile({void Function(Object error)? onBroken}) => FileLogSink.open(paths.logs, onBroken: onBroken);

  @override
  Future<bool> saveText(String suggestedName, String text) async {
    final location = await getSaveLocation(suggestedName: suggestedName);
    if (location == null) return false;
    await File(location.path).writeAsString(text);
    return true;
  }

  @override
  Future<void> revealLogs() => Process.run('explorer.exe', [paths.logs.path]);
}
