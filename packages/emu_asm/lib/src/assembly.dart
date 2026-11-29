import 'dart:typed_data';

import 'package:emu_core/emu_core.dart';
import 'package:lens_common/lens_common.dart';

import 'diagnostic.dart';

/// One line of the listing: where it went and what bytes it produced.
final class ListingLine {
  const ListingLine({
    required this.line,
    required this.source,
    this.file,
    this.macroName,
    this.segment,
    this.offset,
    this.bytes = const [],
  });

  final int line;
  final String? file;

  /// Set for lines produced by a macro expansion.
  final String? macroName;
  final String? segment;
  final int? offset;
  final List<int> bytes;
  final String source;

  bool get isExpansion => macroName != null || file != null;
}

/// One symbol for the Symbols tab and the variables watch.
final class SymbolInfo {
  const SymbolInfo({
    required this.name,
    required this.type,
    required this.line,
    this.segment,
    this.offset,
    this.value,
    this.size = 0,
    this.count = 1,
    this.isVariable = false,
    this.isLabel = false,
  });

  final String name;

  /// BYTE, WORD, DWORD, NEAR, FAR, NUMBER, SEGMENT.
  final String type;
  final String? segment;

  /// Offset inside its segment (labels and variables).
  final int? offset;

  /// Value of a constant.
  final int? value;

  /// Element size in bytes (variables).
  final int size;

  /// Number of elements (variables).
  final int count;
  final int line;
  final bool isVariable;
  final bool isLabel;
}

enum RegionKind { code, data }

/// A contiguous run of the image that came from code or from data.
final class ImageRegion {
  const ImageRegion(this.imageOffset, this.length, this.kind, {this.symbol});
  final int imageOffset;
  final int length;
  final RegionKind kind;
  final String? symbol;

  bool contains(int offset) => offset >= imageOffset && offset < imageOffset + length;
}

/// Maps image offsets (bytes from the start of the loaded program) to source
/// lines of the main file.
final class SourceMap {
  SourceMap(List<SourceMapEntry> entries)
      : _entries = List.unmodifiable(entries..sort((a, b) => a.imageOffset.compareTo(b.imageOffset)));

  final List<SourceMapEntry> _entries;

  List<SourceMapEntry> get entries => _entries;

  /// Main-source line of the instruction containing [imageOffset].
  int? lineAt(int imageOffset) {
    var lo = 0;
    var hi = _entries.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final e = _entries[mid];
      if (imageOffset < e.imageOffset) {
        hi = mid - 1;
      } else if (imageOffset >= e.imageOffset + e.length) {
        lo = mid + 1;
      } else {
        return e.line;
      }
    }
    return null;
  }

  /// First instruction produced by [line] (for breakpoints).
  SourceMapEntry? firstOnLine(int line) {
    for (final e in _entries) {
      if (e.line == line) return e;
    }
    return null;
  }
}

final class SourceMapEntry {
  const SourceMapEntry(this.imageOffset, this.length, this.line);
  final int imageOffset;
  final int length;

  /// Line in the main source (the macro call line for expansions).
  final int line;
}

/// emu8086 `#name=value#` settings for BIN programs, and `#start=device#`.
final class BuildOptions {
  const BuildOptions({
    this.loadSegment,
    this.loadOffset,
    this.registers = const {},
    this.devices = const [],
  });

  final int? loadSegment;
  final int? loadOffset;
  final Map<CpuRegister, int> registers;

  /// Device names from `#start=...#`.
  final List<String> devices;
}

/// A successfully assembled program.
final class Assembly {
  const Assembly({
    required this.format,
    required this.image,
    required this.origin,
    required this.listing,
    required this.symbols,
    required this.sourceMap,
    required this.regions,
    required this.codeSize,
    required this.options,
    this.warnings = const [],
    this.model = CpuModel.i8086,
  });

  final ProgramFormat format;

  /// The bytes to load: COM/BIN/BOOT bytes, or the whole MZ file for EXE.
  final Uint8List image;

  /// Offset of the first image byte inside its segment (100h for COM).
  final int origin;
  final List<ListingLine> listing;
  final List<SymbolInfo> symbols;
  final SourceMap sourceMap;
  final List<ImageRegion> regions;

  /// Bytes of code+data in the program (without the EXE header).
  final int codeSize;
  final BuildOptions options;
  final CpuModel model;
  final List<AsmDiagnostic> warnings;

  /// The image as `emu_core` expects it.
  ProgramImage toProgramImage() => switch (format) {
        ProgramFormat.com => ComImage(image),
        ProgramFormat.exe => ExeImage(image),
        ProgramFormat.boot => BootImage(image),
        ProgramFormat.bin => BinImage(
            image,
            loadSegment: options.loadSegment ?? ComImage.defaultSegment,
            loadOffset: options.loadOffset ?? origin,
            registers: options.registers,
          ),
      };

  /// Physical address of image offset 0 once [loaded].
  int imageBase(LoadedProgram loaded) =>
      physicalAddress(loaded.loadSegment, loaded.loadOffset);

  /// Source line of the instruction at `cs:ip`, if it belongs to the program.
  int? lineAt(LoadedProgram loaded, int cs, int ip) =>
      sourceMap.lineAt(physicalAddress(cs, ip) - imageBase(loaded));

  SymbolInfo? symbol(String name) {
    final key = name.toUpperCase();
    for (final s in symbols) {
      if (s.name.toUpperCase() == key) return s;
    }
    return null;
  }
}

/// Everything the assembler produced, successful or not.
final class AsmOutput {
  const AsmOutput({required this.diagnostics, this.assembly, this.listing = const []});

  final Assembly? assembly;
  final List<AsmDiagnostic> diagnostics;

  /// Listing even when assembly failed (for the Machine code tab).
  final List<ListingLine> listing;

  bool get ok => assembly != null;
  Iterable<AsmDiagnostic> get errors => diagnostics.where((d) => d.isError);
  Iterable<AsmDiagnostic> get warnings => diagnostics.where((d) => !d.isError);

  Result<Assembly> toResult() =>
      assembly != null ? Ok(assembly!) : Err(AsmFailure(diagnostics));
}
