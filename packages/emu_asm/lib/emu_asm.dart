/// Two-pass 8086 assembler for Lens86.
///
/// ```dart
/// final out = const Assembler().assemble(source);
/// switch (out.toResult()) {
///   case Ok(:final value): machine.load(value.toProgramImage());
///   case Err(:final failure): show((failure as AsmFailure).diagnostics);
/// }
/// ```
library;

export 'src/assembler.dart' show Assembler;
export 'src/assembly.dart';
export 'src/diagnostic.dart' show AsmDiagnostic, AsmFailure, DiagnosticSeverity;
export 'src/includes/emu8086_inc.dart' show BuiltInIncludes;
export 'src/lexer.dart' show Lexer, Token, TokenKind;
export 'src/preprocessor.dart' show IncludeResolver, MapIncludes, NoIncludes;
