import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:lens_ui/lens_ui.dart';

/// Turns the assembler's output into the UI's [ProgramInfo].
abstract final class ProgramInfoMapper {
  static String formatLabel(Assembly a) => switch (a.format) {
    ProgramFormat.com when a.model.is64 => 'x86-64 flat · ORG ${Fmt.w(a.origin).replaceFirst(RegExp('^0+'), '')}',
    ProgramFormat.com => 'COM · ORG ${Fmt.w(a.origin).replaceFirst(RegExp('^0+'), '')}',
    ProgramFormat.exe => 'EXE · MZ',
    ProgramFormat.bin => 'BIN · ${Fmt.segOff(a.options.loadSegment ?? ComImage.defaultSegment, a.options.loadOffset ?? a.origin)}',
    ProgramFormat.boot => 'BOOT · 0000:7C00',
  };

  static ProgramInfo map({
    required Assembly assembly,
    required LoadedProgram loaded,
    required String fileName,
    required String sourceText,
    int initialSp = 0xFFFE,
  }) {
    final base = assembly.imageBase(loaded);
    final firstOffset = <int, int>{};
    for (final l in assembly.listing) {
      if (l.file == null && l.macroName == null && l.bytes.isNotEmpty && l.offset != null) {
        firstOffset.putIfAbsent(l.line, () => l.offset!);
      }
    }
    // Lines that only call macros still map to code through the source map.
    for (final e in assembly.sourceMap.entries) {
      firstOffset.putIfAbsent(e.line, () => (e.imageOffset + assembly.origin) & 0xFFFF);
    }
    final dataLines = {
      for (final l in assembly.listing)
        if (l.file == null && l.macroName == null && l.bytes.isNotEmpty && !assembly.sourceMap.entries.any((e) => e.line == l.line)) l.line,
    };
    final lines = sourceText.replaceAll('\r\n', '\n').split('\n');
    final rows = [
      for (var i = 0; i < lines.length; i++)
        SourceRow(line: i + 1, text: lines[i], offset: dataLines.contains(i + 1) ? null : firstOffset[i + 1]),
    ];
    if (rows.isNotEmpty && rows.last.text.trim().isEmpty) rows.removeLast();

    final regionBySymbol = <String, ImageRegion>{
      for (final r in assembly.regions)
        if (r.symbol != null) r.symbol!.toUpperCase(): r,
    };
    final variables = [
      for (final s in assembly.symbols)
        if (s.isVariable && regionBySymbol[s.name.toUpperCase()] != null)
          VariableInfo(
            name: s.name,
            physical: base + regionBySymbol[s.name.toUpperCase()]!.imageOffset,
            size: s.size == 0 ? 1 : s.size,
            count: s.count,
            offset: s.offset ?? 0,
          ),
    ];
    final labels = <int, String>{
      for (final s in assembly.symbols)
        if (s.isLabel && s.offset != null) s.offset!: s.name,
    };
    return ProgramInfo(
      fileName: fileName,
      formatLabel: formatLabel(assembly),
      byteCount: assembly.codeSize,
      errorCount: 0,
      rows: rows,
      variables: variables,
      regions: [
        for (final r in assembly.regions) MemoryRegion(base + r.imageOffset, r.length, isCode: r.kind == RegionKind.code, symbol: r.symbol),
      ],
      symbols: [
        for (final s in assembly.symbols)
          SymbolRow(
            name: s.name,
            type: s.type,
            location: s.offset == null ? '' : '${s.segment ?? ''}:${Fmt.seg(s.offset!)}',
            value: s.value == null ? null : Fmt.w(s.value!),
          ),
      ],
      listing: [
        for (final l in assembly.listing)
          if (l.file == null)
            ListingRow(
              line: l.line,
              address: l.offset == null || l.bytes.isEmpty ? '' : Fmt.seg(l.offset!),
              bytes: Fmt.bytes(l.bytes.take(8).toList()) + (l.bytes.length > 8 ? ' …' : ''),
              source: l.macroName == null ? l.source : '  + ${l.source.trim()}',
            ),
      ],
      lineOf: (cs, ip) => assembly.lineAt(loaded, cs, ip),
      // A COM program starts with SP on the pushed 0000 return word; an EXE
      // starts with an empty stack, so its oldest word is just below SP.
      stackBottom: loaded.format == ProgramFormat.com ? initialSp : (initialSp - 2) & 0xFFFF,
      labels: labels,
    );
  }

  /// A program that failed to assemble: show the source with the error count.
  static ProgramInfo failed(String fileName, String sourceText, int errors) => ProgramInfo(
    fileName: fileName,
    formatLabel: 'not assembled',
    byteCount: 0,
    errorCount: errors,
    rows: [for (final (i, line) in sourceText.split('\n').indexed) SourceRow(line: i + 1, text: line)],
  );
}

/// Lets the explainer name lines, labels and variables.
final class ProgramExplainContext implements ExplainContext {
  const ProgramExplainContext(this.program);
  final ProgramInfo program;

  @override
  int? lineFor(int cs, int ip) => program.lineOf?.call(cs, ip);

  @override
  String? labelFor(int cs, int offset) => program.labels[offset];

  @override
  String? variableAt(int physical) {
    final v = program.variableAt(physical);
    if (v == null) return null;
    final index = (physical - v.physical) ~/ v.size;
    return v.count > 1 ? '${v.name}[$index]' : v.name;
  }
}
