import 'dart:io';

import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_desktop/core/di/app_scope.dart';
import 'package:lens_desktop/core/errors/error_reporter.dart';
import 'package:lens_desktop/core/logging/log_store.dart';
import 'package:lens_desktop/core/platform/app_paths.dart';
import 'package:lens_desktop/core/platform/app_platform_io.dart';
import 'package:lens_desktop/features/workspace/data/workspace_data.dart';
import 'package:lens_desktop/features/workspace/domain/workspace.dart';

/// Assembles on the test thread (isolates are slow to spin up in tests).
final class SyncAssembler implements AssemblerService {
  const SyncAssembler();
  @override
  Future<Result<AsmOutput>> assemble(String source, {String? directory, CpuModel model = CpuModel.i8086}) async =>
      Ok(Assembler(includes: DirectoryIncludes(directory), model: model).assemble(source));
}

/// Files are never touched by widget tests.
final class NoFiles implements SourceFileRepository {
  const NoFiles();
  @override
  Future<Result<SourceDocument?>> open() async => const Ok(null);
  @override
  Future<Result<SourceDocument?>> save(SourceDocument document, {bool saveAs = false}) async => const Ok(null);
  @override
  Future<Result<SourceDocument>> read(String path) async => Err(UnexpectedFailure(message: 'no files in tests'));
}

AppServices testServices({LogStore? store}) {
  final logStore = store ?? LogStore();
  final logger = Logger('test', sink: logStore);
  final root = Directory.systemTemp.createTempSync('lens86_test');
  return AppServices.create(
    logger: logger,
    logStore: logStore,
    platform: IoPlatform(AppPaths(root), assembler: const SyncAssembler(), files: const NoFiles()),
    errors: ErrorReporter(logger),
  );
}

/// Loads the bundled fonts so goldens show the real typefaces.
Future<void> loadLensFonts() async {
  final dir = _fontsDir();
  Future<ByteData> bytes(String name) async => ByteData.sublistView(Uint8List.fromList(await File('${dir.path}/$name').readAsBytes()));
  final plex = FontLoader('packages/lens_ui/IBMPlexSans');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    plex.addFont(bytes('IBMPlexSans-$w.ttf'));
  }
  await plex.load();
  final mono = FontLoader('packages/lens_ui/JetBrainsMono');
  for (final w in ['Regular', 'Medium', 'Bold']) {
    mono.addFont(bytes('JetBrainsMono-$w.ttf'));
  }
  await mono.load();
  // Material's default family for the few Material widgets.
  final fallback = FontLoader('IBMPlexSans')..addFont(bytes('IBMPlexSans-Regular.ttf'));
  await fallback.load();
}

Directory _fontsDir() {
  var dir = Directory.current;
  for (var i = 0; i < 5; i++) {
    final candidate = Directory('${dir.path}/packages/lens_ui/assets/fonts');
    if (candidate.existsSync()) return candidate;
    final sibling = Directory('${dir.path}/../../packages/lens_ui/assets/fonts');
    if (sibling.existsSync()) return sibling;
    dir = dir.parent;
  }
  throw StateError('fonts not found from ${Directory.current.path}');
}
