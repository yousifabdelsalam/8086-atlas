import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:lens_common/lens_common.dart';

/// Captures every error the app does not handle itself, at the three levels
/// Flutter has, and logs it as an [UnexpectedFailure] so it shows up in the
/// diagnostics terminal with its stack trace.
final class ErrorReporter {
  ErrorReporter(this._logger);

  final Logger _logger;

  void install() {
    // 1. Errors inside the framework (build, layout, paint, gestures).
    FlutterError.onError = (details) {
      final category = switch (details.library) {
        'rendering library' || 'widgets library' || 'painting library' => FailureCategory.ui,
        _ => FailureCategory.unexpected,
      };
      report(
        details.exception,
        details.stack ?? StackTrace.current,
        category: category,
        context: details.context?.toDescription() ?? details.library,
      );
      if (kDebugMode) FlutterError.presentError(details);
    };

    // 2. Errors from the engine / platform channels / async callbacks.
    PlatformDispatcher.instance.onError = (error, stack) {
      report(error, stack, context: 'Platform');
      return true;
    };

    // Replace the red error screen with a calm placeholder in release.
    ErrorWidget.builder = (details) => _ErrorPlaceholder(details: details);
  }

  /// 3. Called by the root zone (see bootstrap) and by anything that wants to
  /// report an error it caught.
  void report(
    Object error,
    StackTrace stackTrace, {
    FailureCategory category = FailureCategory.unexpected,
    String? context,
  }) {
    _logger.failure(UnexpectedFailure.from(error, stackTrace, category: category, context: context));
  }
}

final class _ErrorPlaceholder extends StatelessWidget {
  const _ErrorPlaceholder({required this.details});
  final FlutterErrorDetails details;

  @override
  Widget build(BuildContext context) => Container(
        color: const Color(0xFFFEF3F2),
        padding: const EdgeInsets.all(8),
        child: Text(
          'This part of the screen failed to draw. Details are in Settings → Diagnostics.\n'
          '${details.exceptionAsString()}',
          style: const TextStyle(color: Color(0xFFB42318), fontSize: 14),
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
        ),
      );
}
