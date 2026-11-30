import 'dart:convert';
import 'dart:typed_data';

import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:file_selector/file_selector.dart';
import 'package:lens_common/lens_common.dart';
import 'package:web/web.dart' as web;

import '../../features/settings/domain/app_settings.dart';
import '../../features/workspace/domain/workspace.dart';
import 'app_platform.dart';

AppPlatform createAppPlatform() => const WebPlatform();

/// The browser build: settings in the browser's local storage, files through
/// the browser's open dialog and downloads, the assembler on the page.
final class WebPlatform implements AppPlatform {
  const WebPlatform();

  @override
  bool get isBrowser => true;

  @override
  bool get portable => true;

  @override
  String get storageNote =>
      'Browser version: settings are kept in this browser\'s storage for this page. '
      'Errors are listed in Settings → Diagnostics (use Save… to keep them).';

  @override
  String? get logFolder => null;

  @override
  SettingsRepository get settingsRepository => const _LocalStorageSettings();

  @override
  AssemblerService get assembler => const _PageAssembler();

  @override
  SourceFileRepository get files => const _BrowserFiles();

  @override
  Result<LogSink>? openLogFile({void Function(Object error)? onBroken}) => null;

  @override
  Future<bool> saveText(String suggestedName, String text) async {
    await _download(suggestedName, text);
    return true;
  }

  @override
  Future<void> revealLogs() async {}
}

Future<void> _download(String name, String text) =>
    XFile.fromData(Uint8List.fromList(utf8.encode(text)), name: name, mimeType: 'text/plain').saveTo(name);

/// Settings as one JSON string in `localStorage`.
final class _LocalStorageSettings implements SettingsRepository {
  const _LocalStorageSettings();

  static const _key = 'lens86.settings';

  @override
  Future<Result<AppSettings>> load() async => Result.guard(
    () {
      final text = web.window.localStorage.getItem(_key);
      if (text == null) return const AppSettings();
      final json = jsonDecode(text);
      return json is Map<String, Object?> ? AppSettings.fromJson(json) : const AppSettings();
    },
    category: FailureCategory.storage,
    context: 'Reading settings',
  );

  @override
  Future<Result<void>> save(AppSettings settings) async => Result.guard(
    () => web.window.localStorage.setItem(_key, jsonEncode(settings.toJson())),
    category: FailureCategory.storage,
    context: 'Saving settings',
  );
}

/// The assembler on the page itself (a teaching program takes milliseconds).
/// INCLUDE can only reach the built-in emu8086.inc: a page has no folders.
final class _PageAssembler implements AssemblerService {
  const _PageAssembler();

  @override
  Future<Result<AsmOutput>> assemble(String source, {String? directory, CpuModel model = CpuModel.i8086}) async =>
      Result.guard(() => Assembler(model: model).assemble(source), category: FailureCategory.assembler, context: 'Running the assembler');
}

/// Open through the browser's file dialog; save as a download.
final class _BrowserFiles implements SourceFileRepository {
  const _BrowserFiles();

  static const _types = [
    XTypeGroup(label: 'Assembly', extensions: ['asm', 'inc', 'txt']),
  ];

  @override
  Future<Result<SourceDocument?>> open() => Result.guardAsync(
    () async {
      final file = await openFile(acceptedTypeGroups: _types);
      if (file == null) return null;
      return SourceDocument(name: file.name, text: await file.readAsString());
    },
    category: FailureCategory.storage,
    context: 'Opening a file',
  );

  @override
  Future<Result<SourceDocument?>> save(SourceDocument document, {bool saveAs = false}) => Result.guardAsync(
    () async {
      final name = document.name.toLowerCase().endsWith('.asm') ? document.name : '${document.name}.asm';
      await _download(name, document.text);
      return document.copyWith(name: name, dirty: false);
    },
    category: FailureCategory.storage,
    context: 'Saving the file',
  );

  @override
  Future<Result<SourceDocument>> read(String path) async =>
      Err(UnexpectedFailure(message: 'A browser page cannot reopen $path by itself: use Open.'));
}
