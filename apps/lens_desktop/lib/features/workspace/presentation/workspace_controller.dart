import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:flutter/foundation.dart';
import 'package:lens_common/lens_common.dart';

import '../domain/workspace.dart';

/// The document, its last assembly result, and file operations.
final class WorkspaceController extends ChangeNotifier {
  WorkspaceController({required this._assembler, required this._files, required this._examples, required this._logger});

  final AssemblerService _assembler;
  final SourceFileRepository _files;
  final ExampleRepository _examples;
  final Logger _logger;

  SourceDocument _document = const SourceDocument(name: 'untitled.asm', text: '#make_COM#\nORG 100h\n\n        RET\n');
  AsmOutput? _output;
  bool _busy = false;
  int _revision = 0;
  bool _disposed = false;

  SourceDocument get document => _document;
  AsmOutput? get output => _output;
  bool get busy => _busy;
  List<String> get exampleNames => _examples.names;

  /// Bumps when the text is replaced from outside the editor (open, example).
  int get revision => _revision;

  List<AsmDiagnostic> get diagnostics => _output?.diagnostics ?? const [];

  void edit(String text) {
    if (text == _document.text) return;
    _document = _document.copyWith(text: text, dirty: true);
    notifyListeners();
  }

  void _replace(SourceDocument doc) {
    _document = doc;
    _output = null;
    _revision++;
    notifyListeners();
  }

  Future<bool> loadExample(String name) async {
    switch (await _examples.load(name)) {
      case Ok(:final value):
        if (_disposed) return false;
        _replace(value);
        _logger.info('Opened example $name');
        return true;
      case Err(:final failure):
        _logger.failure(failure);
        return false;
    }
  }

  Future<bool> open() async {
    switch (await _files.open()) {
      case Ok(value: final doc?):
        if (_disposed) return false;
        _replace(doc);
        _logger.info('Opened ${doc.path}');
        return true;
      case Ok():
        return false;
      case Err(:final failure):
        _logger.failure(failure);
        return false;
    }
  }

  Future<bool> openPath(String path) async {
    switch (await _files.read(path)) {
      case Ok(:final value):
        if (_disposed) return false;
        _replace(value);
        return true;
      case Err(:final failure):
        _logger.failure(failure);
        return false;
    }
  }

  Future<void> save({bool saveAs = false}) async {
    switch (await _files.save(_document, saveAs: saveAs)) {
      case Ok(value: final doc?):
        if (_disposed) return;
        _document = doc;
        _logger.info('Saved ${doc.path}');
        notifyListeners();
      case Ok():
        break;
      case Err(:final failure):
        _logger.failure(failure);
    }
  }

  /// Assembles the document. Diagnostics go to the editor and the terminal.
  Future<Assembly?> assemble({CpuModel model = CpuModel.i8086}) async {
    _busy = true;
    notifyListeners();
    final path = _document.path;
    final directory = path == null ? null : _folderOf(path);
    final result = await _assembler.assemble(_document.text, directory: directory, model: model);
    if (_disposed) return null;
    _busy = false;
    switch (result) {
      case Err(:final failure):
        _logger.failure(failure);
        notifyListeners();
        return null;
      case Ok(:final value):
        _output = value;
        final log = _logger.child('asm');
        for (final d in value.diagnostics) {
          log.log(
            d.isError ? LogLevel.warning : LogLevel.info,
            '${_document.name}:${d.line}:${d.column} ${d.message}${d.hint == null ? '' : '\nFix: ${d.hint}'}',
            failureCode: d.code,
            category: FailureCategory.assembler,
            context: {'line': d.line, if (d.expandedFrom != null) 'from': d.expandedFrom},
          );
        }
        if (value.ok) {
          _logger.info(
            'Assembled ${_document.name}: ${value.assembly!.codeSize} bytes, '
            '${value.warnings.length} warning(s)',
          );
        }
        notifyListeners();
        return value.assembly;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Folder part of a file path (for INCLUDE lookups), without `dart:io`.
  static String? _folderOf(String path) {
    final cut = path.lastIndexOf(RegExp(r'[\\/]'));
    return cut <= 0 ? null : path.substring(0, cut);
  }
}
