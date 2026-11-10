import 'strings_en.dart';

/// Looks up explanation strings by key and fills `{placeholders}`.
///
/// Every sentence emu_explain produces comes from a table like [stringsEn];
/// adding Arabic means adding `stringsAr` with the same keys, no code change.
final class ExplainStrings {
  const ExplainStrings(this._table, {this.fallback});

  static const en = ExplainStrings(stringsEn);

  final Map<String, String> _table;
  final ExplainStrings? fallback;

  /// The keys of this table (used by tests to check other languages).
  Iterable<String> get keys => _table.keys;

  String call(String key, [Map<String, Object?> args = const {}]) {
    final template = _table[key] ?? fallback?._table[key];
    if (template == null) return '⟨$key⟩';
    return template.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
      final v = args[m[1]];
      return v == null ? m[0]! : '$v';
    });
  }

  bool has(String key) => _table.containsKey(key);
}
