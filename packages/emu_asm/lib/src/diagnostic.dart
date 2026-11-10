import 'package:lens_common/lens_common.dart';

enum DiagnosticSeverity { error, warning, info }

/// One assembler message, located in the source and written in plain words.
final class AsmDiagnostic {
  const AsmDiagnostic({
    required this.severity,
    required this.code,
    required this.message,
    required this.line,
    this.column = 1,
    this.length = 0,
    this.hint,
    this.file,
    this.expandedFrom,
  });

  final DiagnosticSeverity severity;

  /// Stable id, e.g. `asm.size_unknown`.
  final String code;
  final String message;

  /// Suggested fix, e.g. "write `MOV BYTE PTR [BX], 5`".
  final String? hint;

  /// 1-based line in [file] (the main source when [file] is null).
  final int line;

  /// 1-based column and highlighted length.
  final int column;
  final int length;
  final String? file;

  /// "macro PRINT (line 12)" when the message comes from a macro expansion.
  final String? expandedFrom;

  bool get isError => severity == DiagnosticSeverity.error;

  @override
  String toString() {
    final where = file == null ? 'line $line' : '$file:$line';
    final from = expandedFrom == null ? '' : ' (in $expandedFrom)';
    final fix = hint == null ? '' : ' Fix: $hint';
    return '$where:$column ${severity.name}: $message$from$fix [$code]';
  }
}

/// Assembling failed; carries every diagnostic.
final class AsmFailure extends Failure {
  AsmFailure(this.diagnostics)
      : super(
          code: 'asm.failed',
          message: _summary(diagnostics),
          category: FailureCategory.assembler,
        );

  final List<AsmDiagnostic> diagnostics;

  static String _summary(List<AsmDiagnostic> d) {
    final errors = d.where((x) => x.isError).toList();
    if (errors.isEmpty) return 'Assembly failed.';
    final first = errors.first;
    final more = errors.length > 1 ? ' (+${errors.length - 1} more)' : '';
    return 'Line ${first.line}: ${first.message}$more';
  }
}

/// Thrown inside the assembler to abort one statement; always caught and
/// turned into an [AsmDiagnostic] by the driver. Never escapes the package.
final class AsmError implements Exception {
  const AsmError(this.code, this.message, {this.hint, this.column, this.length});
  final String code;
  final String message;
  final String? hint;
  final int? column;
  final int? length;

  @override
  String toString() => '[$code] $message';
}
