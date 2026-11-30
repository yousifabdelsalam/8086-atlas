import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_ui/lens_ui.dart';

import '../../core/logging/log_format.dart';
import '../../core/logging/log_store.dart';

/// Settings → Diagnostics: a live terminal of everything the app logged —
/// assembler errors, emulator notices, storage problems and uncaught
/// exceptions with their stack traces.
final class DiagnosticsTerminal extends StatefulWidget {
  const DiagnosticsTerminal({
    super.key,
    required this.store,
    required this.logger,
    required this.onSave,
    this.logFolder,
    this.onOpenFolder,
    this.initialLevel = LogLevel.info,
  });

  final LogStore store;
  final Logger logger;

  /// Folder with the full log files, or null where there is none (browser).
  final String? logFolder;

  /// Saves text where the user chooses; false when cancelled.
  final Future<bool> Function(String suggestedName, String text) onSave;
  final Future<void> Function()? onOpenFolder;
  final LogLevel initialLevel;

  @override
  State<DiagnosticsTerminal> createState() => _DiagnosticsTerminalState();
}

final class _DiagnosticsTerminalState extends State<DiagnosticsTerminal> {
  late LogLevel _minLevel = widget.initialLevel;
  final Set<FailureCategory> _categories = {};
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final Set<int> _expanded = {};
  bool _follow = true;

  static const _bg = Color(0xFF070B14);
  static const _fg = Color(0xFFE9EDF3);
  static const _dim = Color(0xFF98A2B3);

  static Color levelColor(LogLevel l) => switch (l) {
    LogLevel.trace => const Color(0xFF667085),
    LogLevel.debug => const Color(0xFF84ADFF),
    LogLevel.info => const Color(0xFF6CE9A6),
    LogLevel.warning => const Color(0xFFFDB022),
    LogLevel.error => const Color(0xFFF97066),
    LogLevel.fatal => const Color(0xFFFF4405),
  };

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onChange);
    widget.store.markSeen();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    widget.store.removeListener(_onChange);
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    widget.store.markSeen();
    setState(() {});
    if (_follow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  List<LogRecord> get _visible {
    final q = _search.text.trim().toLowerCase();
    return [
      for (final r in widget.store.records)
        if (r.level >= _minLevel &&
            (_categories.isEmpty || (r.category != null && _categories.contains(r.category))) &&
            (q.isEmpty ||
                r.message.toLowerCase().contains(q) ||
                r.source.toLowerCase().contains(q) ||
                (r.failureCode?.toLowerCase().contains(q) ?? false)))
          r,
    ];
  }

  Future<void> _copy(List<LogRecord> records) async {
    await Clipboard.setData(ClipboardData(text: widget.store.export(records)));
    widget.logger.info('Copied ${records.length} log line(s) to the clipboard');
  }

  Future<void> _save(List<LogRecord> records) async {
    final result = await Result.guardAsync(
      () => widget.onSave('8086-atlas-diagnostics.log', widget.store.export(records)),
      category: FailureCategory.storage,
      context: 'Saving diagnostics',
    );
    switch (result) {
      case Ok(value: true):
        widget.logger.info('Diagnostics saved');
      case Ok():
        break;
      case Err(:final failure):
        widget.logger.failure(failure);
    }
  }

  Future<void> _openFolder() async {
    final r = await Result.guardAsync(
      () async => widget.onOpenFolder?.call(),
      category: FailureCategory.storage,
      context: 'Opening the log folder',
    );
    if (r case Err(:final failure)) widget.logger.failure(failure);
  }

  /// Proves the whole pipeline: an uncaught async error must appear here.
  void _raiseTestError() {
    widget.logger.info('Raising a test error on purpose (from the Diagnostics tab)');
    scheduleMicrotask(() => throw StateError('Test error raised from Settings → Diagnostics'));
  }

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final visible = _visible;
    final s = widget.store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: t.px(10),
          runSpacing: t.px(8),
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Show', style: t.sans(16, weight: FontWeight.w600)),
            LensSegmented<LogLevel>(
              values: LogLevel.values,
              selected: _minLevel,
              label: (l) => '${l.name}${s.count(l) == 0 ? '' : ' ${s.count(l)}'}',
              onChanged: (l) => setState(() => _minLevel = l),
            ),
            Text('and above', style: t.sans(15, color: t.palette.muted)),
          ],
        ),
        SizedBox(height: t.px(8)),
        Wrap(
          spacing: t.px(8),
          runSpacing: t.px(8),
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Area', style: t.sans(16, weight: FontWeight.w600)),
            for (final c in FailureCategory.values)
              LensButton(
                label: c.name,
                compact: true,
                selected: _categories.contains(c),
                onPressed: () => setState(() => _categories.contains(c) ? _categories.remove(c) : _categories.add(c)),
              ),
            if (_categories.isNotEmpty) LensButton(label: 'all areas', compact: true, onPressed: () => setState(_categories.clear)),
          ],
        ),
        SizedBox(height: t.px(8)),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: t.px(12), vertical: t.px(8)),
                decoration: BoxDecoration(
                  border: Border.all(color: t.palette.border, width: t.border),
                  borderRadius: BorderRadius.circular(t.px(8)),
                ),
                child: TextField(
                  controller: _search,
                  style: t.mono(16),
                  decoration: const InputDecoration.collapsed(hintText: 'Search messages, sources or codes (e.g. asm.size_unknown)'),
                ),
              ),
            ),
            SizedBox(width: t.px(10)),
            LensButton(
              label: _follow ? 'Following' : 'Paused',
              compact: true,
              selected: _follow,
              onPressed: () => setState(() => _follow = !_follow),
            ),
            SizedBox(width: t.px(8)),
            LensButton(label: 'Copy', compact: true, onPressed: visible.isEmpty ? null : () => _copy(visible)),
            SizedBox(width: t.px(8)),
            LensButton(label: 'Save…', compact: true, onPressed: visible.isEmpty ? null : () => _save(visible)),
            SizedBox(width: t.px(8)),
            if (widget.onOpenFolder != null) ...[
              LensButton(label: 'Log folder', compact: true, onPressed: _openFolder),
              SizedBox(width: t.px(8)),
            ],
            LensButton(label: 'Clear', compact: true, onPressed: s.total == 0 ? null : s.clear),
            // A developer aid for checking the error pipeline; not in releases.
            if (kDebugMode) ...[
              SizedBox(width: t.px(8)),
              LensButton(label: 'Raise test error', compact: true, onPressed: _raiseTestError),
            ],
          ],
        ),
        SizedBox(height: t.px(10)),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(t.px(12))),
            padding: EdgeInsets.all(t.px(10)),
            child: visible.isEmpty
                ? Center(
                    child: Text('No messages at this level. Everything is quiet.', style: t.mono(16, color: _dim)),
                  )
                : SelectionArea(
                    child: ListView.builder(
                      controller: _scroll,
                      itemCount: visible.length,
                      itemBuilder: (context, i) => _row(t, visible[i]),
                    ),
                  ),
          ),
        ),
        SizedBox(height: t.px(6)),
        Text(
          '${visible.length} shown · ${s.total} kept in memory (last ${s.capacity})'
          '${widget.logFolder == null ? '' : ' · full history in ${widget.logFolder}'}',
          style: t.sans(14, color: t.palette.muted),
        ),
      ],
    );
  }

  Widget _row(LensThemeData t, LogRecord r) {
    final expanded = _expanded.contains(r.sequence);
    final hasDetail = r.stackTrace != null || r.error != null || r.context.isNotEmpty || r.message.contains('\n');
    final color = levelColor(r.level);
    final firstLine = r.message.split('\n').first;
    return GestureDetector(
      onTap: hasDetail ? () => setState(() => expanded ? _expanded.remove(r.sequence) : _expanded.add(r.sequence)) : null,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: t.px(3), horizontal: t.px(4)),
        decoration: BoxDecoration(
          color: expanded ? const Color(0xFF131C2E) : null,
          border: Border(left: BorderSide(color: r.level >= LogLevel.error ? color : const Color(0x00000000), width: 3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${hasDetail ? (expanded ? '▾ ' : '▸ ') : '  '}${LogFormat.time(r.time)} ',
                    style: t.mono(14, color: _dim),
                  ),
                  TextSpan(
                    text: LogFormat.level(r.level),
                    style: t.mono(14, color: color, weight: FontWeight.w700),
                  ),
                  TextSpan(
                    text: ' ${r.source}',
                    style: t.mono(14, color: const Color(0xFF84ADFF)),
                  ),
                  if (r.failureCode != null)
                    TextSpan(
                      text: ' ${r.failureCode}',
                      style: t.mono(14, color: const Color(0xFFBDB4FE)),
                    ),
                  TextSpan(
                    text: '  $firstLine',
                    style: t.mono(14, color: _fg),
                  ),
                ],
              ),
            ),
            if (expanded) ...[
              if (r.message.contains('\n'))
                Padding(
                  padding: EdgeInsets.only(left: t.px(24), top: t.px(4)),
                  child: Text(r.message.split('\n').skip(1).join('\n'), style: t.mono(14, color: _fg)),
                ),
              if (r.context.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(left: t.px(24), top: t.px(4)),
                  child: Text(r.context.entries.map((e) => '${e.key}: ${e.value}').join('   '), style: t.mono(14, color: _dim)),
                ),
              if (r.error != null)
                Padding(
                  padding: EdgeInsets.only(left: t.px(24), top: t.px(4)),
                  child: Text('error: ${r.error}', style: t.mono(14, color: levelColor(LogLevel.error))),
                ),
              if (r.stackTrace != null)
                Padding(
                  padding: EdgeInsets.only(left: t.px(24), top: t.px(4), bottom: t.px(6)),
                  child: Text(r.stackTrace.toString().trimRight(), style: t.mono(14, color: _dim)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
