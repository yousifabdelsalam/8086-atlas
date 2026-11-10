/// What a name stands for.
enum SymbolKind {
  /// A code label (`start:` or `name LABEL NEAR`).
  label,

  /// A data definition (`arr DW ...`).
  variable,

  /// An `EQU` / `=` number.
  constant,

  /// `name PROC`.
  procedure,

  /// `name SEGMENT` or `.DATA` / `.CODE` / `.STACK`.
  segment,
}

/// One entry of the symbol table.
final class AsmSymbol {
  AsmSymbol({
    required this.name,
    required this.kind,
    required this.value,
    required this.line,
    this.segment,
    this.size = 0,
    this.count = 1,
    this.far = false,
    this.file,
  });

  /// Name as written (case preserved for display).
  final String name;
  SymbolKind kind;

  /// Offset in [segment] for labels/variables, the number for constants.
  int value;

  /// Segment name for relocatable symbols, null for constants.
  String? segment;

  /// Element size in bytes for variables (1 = DB, 2 = DW, 4 = DD).
  int size;

  /// Number of elements (LENGTH): `arr DW 3 DUP(?)` has 3.
  int count;

  /// FAR procedure or label.
  bool far;

  int line;
  String? file;

  /// The pass in which this symbol was last defined.
  int definedInPass = -1;

  String get key => name.toUpperCase();

  String get typeName => switch (kind) {
        SymbolKind.variable => switch (size) {
            1 => 'BYTE',
            2 => 'WORD',
            4 => 'DWORD',
            _ => 'DATA',
          },
        SymbolKind.label => far ? 'FAR' : 'NEAR',
        SymbolKind.procedure => far ? 'FAR PROC' : 'NEAR PROC',
        SymbolKind.constant => 'NUMBER',
        SymbolKind.segment => 'SEGMENT',
      };
}

/// Case-insensitive symbol table that knows which names were defined in the
/// current pass (so forward references can be told apart).
final class SymbolTable {
  final Map<String, AsmSymbol> _symbols = {};
  int pass = 0;

  AsmSymbol? operator [](String name) => _symbols[name.toUpperCase()];

  /// True when [name] has been defined earlier in the current pass.
  bool isKnownNow(String name) => this[name]?.definedInPass == pass;

  bool contains(String name) => _symbols.containsKey(name.toUpperCase());

  void put(AsmSymbol symbol) => _symbols[symbol.key] = symbol;

  Iterable<AsmSymbol> get all => _symbols.values;
}
