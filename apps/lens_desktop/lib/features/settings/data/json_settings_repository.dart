import 'dart:convert';
import 'dart:io';

import 'package:lens_common/lens_common.dart';

import '../domain/app_settings.dart';

/// Settings in a small JSON file. A missing file means defaults; a corrupt
/// file is reported and replaced with defaults on the next save.
final class JsonSettingsRepository implements SettingsRepository {
  const JsonSettingsRepository(this.file);

  final File file;

  @override
  Future<Result<AppSettings>> load() async {
    if (!await file.exists()) return const Ok(AppSettings());
    final text = await Result.guardAsync(file.readAsString, category: FailureCategory.storage, context: 'Reading settings');
    return text.flatMap((value) {
      try {
        final json = jsonDecode(value);
        if (json is! Map<String, Object?>) throw const FormatException('not an object');
        return Ok(AppSettings.fromJson(json));
      } on FormatException catch (e, st) {
        return Err(SettingsFailure('The settings file is damaged; defaults are used.', e, st));
      }
    });
  }

  @override
  Future<Result<void>> save(AppSettings settings) => Result.guardAsync(
    () async {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(settings.toJson()), flush: true);
      // Antivirus, indexers or reset-on-restart tools can hold the file for a moment.
      for (var attempt = 1; ; attempt++) {
        try {
          await tmp.rename(file.path);
          return;
        } on FileSystemException {
          if (attempt >= 5) rethrow;
          await Future<void>.delayed(Duration(milliseconds: 40 * attempt));
        }
      }
    },
    category: FailureCategory.storage,
    context: 'Saving settings',
  );
}

final class SettingsFailure extends Failure {
  const SettingsFailure(String message, Object cause, StackTrace stackTrace)
    : super(code: 'storage.settings_corrupt', message: message, category: FailureCategory.storage, cause: cause, stackTrace: stackTrace);
}
