import 'dart:io';
import 'dart:isolate';

import 'package:emu_asm/emu_asm.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:lens_common/lens_common.dart';

import '../domain/workspace.dart';

/// Looks up INCLUDE files next to the program.
final class DirectoryIncludes implements IncludeResolver {
  const DirectoryIncludes(this.directory);
  final String? directory;

  @override
  String? resolve(String name) {
    final dir = directory;
    if (dir == null) return null;
    final file = File('$dir${Platform.pathSeparator}$name');
    try {
      return file.existsSync() ? file.readAsStringSync() : null;
    } on FileSystemException {
      return null;
    }
  }
}

/// Runs the assembler in a short-lived isolate so the UI never freezes.
final class IsolateAssemblerService implements AssemblerService {
  const IsolateAssemblerService();

  @override
  Future<Result<AsmOutput>> assemble(String source, {String? directory}) => Result.guardAsync(
        () => Isolate.run(() => Assembler(includes: DirectoryIncludes(directory)).assemble(source)),
        category: FailureCategory.assembler,
        context: 'Running the assembler',
      );
}

/// Files through the native Windows open/save dialogs (file_selector).
final class FileSourceRepository implements SourceFileRepository {
  const FileSourceRepository();

  static const _types = [
    XTypeGroup(label: 'Assembly', extensions: ['asm', 'inc', 'txt']),
  ];

  @override
  Future<Result<SourceDocument?>> open() => Result.guardAsync(() async {
        final file = await openFile(acceptedTypeGroups: _types);
        if (file == null) return null;
        final text = await file.readAsString();
        return SourceDocument(name: file.name, text: text, path: file.path);
      }, category: FailureCategory.storage, context: 'Opening a file');

  @override
  Future<Result<SourceDocument?>> save(SourceDocument document, {bool saveAs = false}) =>
      Result.guardAsync(() async {
        var path = document.path;
        if (path == null || saveAs) {
          final location = await getSaveLocation(acceptedTypeGroups: _types, suggestedName: document.name);
          if (location == null) return null;
          path = location.path.toLowerCase().endsWith('.asm') ? location.path : '${location.path}.asm';
        }
        await File(path).writeAsString(document.text);
        return document.copyWith(path: path, name: path.split(Platform.pathSeparator).last, dirty: false);
      }, category: FailureCategory.storage, context: 'Saving the file');

  @override
  Future<Result<SourceDocument>> read(String path) => Result.guardAsync(() async {
        final text = await File(path).readAsString();
        return SourceDocument(name: path.split(Platform.pathSeparator).last, text: text, path: path);
      }, category: FailureCategory.storage, context: 'Reading $path');
}

/// Examples shipped as assets (no network).
final class AssetExampleRepository implements ExampleRepository {
  const AssetExampleRepository([this._bundle]);
  final AssetBundle? _bundle;

  @override
  List<String> get names => const [
        'lecture06_addressing.asm',
        'loop_sum.asm',
        'string_copy.asm',
        'mul_div.asm',
        'flags_overflow.asm',
        'traffic_lights.asm',
      ];

  @override
  Future<Result<SourceDocument>> load(String name) => Result.guardAsync(() async {
        final text = await (_bundle ?? rootBundle).loadString('assets/examples/$name');
        return SourceDocument(name: name, text: text);
      }, category: FailureCategory.storage, context: 'Loading example $name');
}
