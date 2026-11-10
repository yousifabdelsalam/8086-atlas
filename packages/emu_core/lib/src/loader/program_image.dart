import 'dart:typed_data';

import 'package:lens_common/lens_common.dart';

import '../cpu/registers.dart';

/// Output formats emu8086 knows (`#make_COM#`, `#make_EXE#`…).
enum ProgramFormat { com, exe, bin, boot }

/// A program ready to be loaded into the machine.
sealed class ProgramImage {
  const ProgramImage(this.bytes);
  final Uint8List bytes;
  ProgramFormat get format;
}

/// A flat `.COM` image, loaded at `loadSegment:0100h`.
final class ComImage extends ProgramImage {
  const ComImage(super.bytes, {this.loadSegment = defaultSegment});
  static const defaultSegment = 0x0700;
  static const maxSize = 0xFF00 - 2;
  final int loadSegment;

  @override
  ProgramFormat get format => ProgramFormat.com;
}

/// An MZ `.EXE` file. The PSP goes at [pspSegment], the load module 100h
/// bytes (10h paragraphs) later.
final class ExeImage extends ProgramImage {
  const ExeImage(super.bytes, {this.pspSegment = ComImage.defaultSegment});
  final int pspSegment;

  @override
  ProgramFormat get format => ProgramFormat.exe;
}

/// Raw bytes at a chosen address with chosen registers (`#make_BIN#`).
final class BinImage extends ProgramImage {
  const BinImage(
    super.bytes, {
    this.loadSegment = ComImage.defaultSegment,
    this.loadOffset = 0x0100,
    this.registers = const {},
  });

  final int loadSegment;
  final int loadOffset;

  /// Initial register values; CS:IP default to the load address.
  final Map<CpuRegister, int> registers;

  @override
  ProgramFormat get format => ProgramFormat.bin;
}

/// A 512-byte boot sector loaded at 0000:7C00 (`#make_BOOT#`).
final class BootImage extends ProgramImage {
  const BootImage(super.bytes);
  static const size = 512;

  @override
  ProgramFormat get format => ProgramFormat.boot;
}

/// Where a program ended up after loading.
final class LoadedProgram {
  const LoadedProgram({
    required this.format,
    required this.entrySegment,
    required this.entryOffset,
    required this.loadSegment,
    required this.loadOffset,
    required this.size,
    this.pspSegment,
  });

  final ProgramFormat format;
  final int entrySegment;
  final int entryOffset;

  /// First byte of the program (for COM: segment:0100h).
  final int loadSegment;
  final int loadOffset;
  final int size;
  final int? pspSegment;
}

/// Loading a program failed.
final class LoadFailure extends Failure {
  const LoadFailure({required super.code, required super.message, super.hint})
      : super(category: FailureCategory.loader);
}

/// Parsed MZ header fields we need.
final class MzHeader {
  const MzHeader({
    required this.headerBytes,
    required this.moduleSize,
    required this.relocations,
    required this.initialSs,
    required this.initialSp,
    required this.initialCs,
    required this.initialIp,
    required this.minAlloc,
  });

  final int headerBytes;
  final int moduleSize;

  /// (offset, segment) pairs relative to the load module.
  final List<(int, int)> relocations;
  final int initialSs;
  final int initialSp;
  final int initialCs;
  final int initialIp;
  final int minAlloc;

  static Result<MzHeader> parse(Uint8List file) {
    int word(int at) => file[at] | (file[at + 1] << 8);
    if (file.length < 0x1C ||
        !((file[0] == 0x4D && file[1] == 0x5A) ||
            (file[0] == 0x5A && file[1] == 0x4D))) {
      return const Err(LoadFailure(
        code: 'loader.exe_bad_signature',
        message: 'This is not an MZ executable (the file must start with "MZ").',
      ));
    }
    final lastPage = word(0x02);
    final pages = word(0x04);
    final relocCount = word(0x06);
    final headerBytes = word(0x08) * 16;
    var fileSize = pages * 512;
    if (lastPage != 0) fileSize -= 512 - lastPage;
    if (fileSize > file.length) fileSize = file.length;
    final moduleSize = fileSize - headerBytes;
    final relocTable = word(0x18);
    if (moduleSize < 0 || relocTable + relocCount * 4 > file.length) {
      return const Err(LoadFailure(
        code: 'loader.exe_truncated',
        message: 'The EXE header points past the end of the file.',
      ));
    }
    final relocations = <(int, int)>[
      for (var i = 0; i < relocCount; i++)
        (word(relocTable + i * 4), word(relocTable + i * 4 + 2)),
    ];
    return Ok(MzHeader(
      headerBytes: headerBytes,
      moduleSize: moduleSize,
      relocations: relocations,
      initialSs: word(0x0E),
      initialSp: word(0x10),
      initialIp: word(0x14),
      initialCs: word(0x16),
      minAlloc: word(0x0A),
    ));
  }
}
