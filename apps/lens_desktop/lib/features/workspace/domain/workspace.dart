import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:lens_common/lens_common.dart';

/// The program being edited.
final class SourceDocument {
  const SourceDocument({required this.name, required this.text, this.path, this.dirty = false});

  final String name;
  final String text;

  /// Null for examples and new files.
  final String? path;
  final bool dirty;

  SourceDocument copyWith({String? name, String? text, String? path, bool? dirty}) =>
      SourceDocument(name: name ?? this.name, text: text ?? this.text, path: path ?? this.path, dirty: dirty ?? this.dirty);
}

/// Assembles source text. The implementation runs off the UI thread.
abstract interface class AssemblerService {
  /// [directory] is where INCLUDE files are looked up.
  Future<Result<AsmOutput>> assemble(String source, {String? directory, CpuModel model = CpuModel.i8086});
}

/// Opens and saves source files.
abstract interface class SourceFileRepository {
  /// Asks the user for a file; Ok(null) when they cancel.
  Future<Result<SourceDocument?>> open();

  /// Saves to [SourceDocument.path], or asks for a path when it is null or
  /// [saveAs] is set. Ok(null) when they cancel.
  Future<Result<SourceDocument?>> save(SourceDocument document, {bool saveAs = false});

  Future<Result<SourceDocument>> read(String path);
}

/// The lecture programs bundled with the app.
abstract interface class ExampleRepository {
  List<String> get names;
  Future<Result<SourceDocument>> load(String name);
}
