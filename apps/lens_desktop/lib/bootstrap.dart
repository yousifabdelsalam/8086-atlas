import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:lens_common/lens_common.dart';

import 'app.dart';
import 'core/app_identity.dart';
import 'core/di/app_scope.dart';
import 'core/errors/error_reporter.dart';
import 'core/logging/log_store.dart';
import 'core/platform/app_platform.dart';

/// Starts the app inside a guarded zone so that *every* error ends up in the
/// diagnostics terminal: framework errors, platform errors and uncaught
/// async errors.
Future<void> bootstrap() async {
  final logStore = LogStore();
  ErrorReporter? reporter;
  Logger? logger;

  await runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      final platform = createAppPlatform();
      final sinks = <LogSink>[logStore, if (kDebugMode) const _DebugPrintSink()];
      final file = platform.openLogFile(onBroken: (e) => logger?.warning('Log file stopped: $e'));
      if (file case Ok(:final value)) sinks.add(value);
      logger = Logger('desktop', sink: CompositeLogSink(sinks));
      if (file case Err(:final failure)) logger!.failure(failure);

      reporter = ErrorReporter(logger!.child('errors'))..install();
      logger!.info('$appName $appVersion starting', {'browser': platform.isBrowser, 'logs': platform.logFolder, 'portable': platform.portable});

      final services = AppServices.create(logger: logger!, logStore: logStore, platform: platform, errors: reporter!);
      await services.settings.load();
      final last = services.settings.settings.lastFile;
      final loaded = last != null && await services.workspace.openPath(last);
      if (!loaded) await services.workspace.loadExample('lecture06_addressing.asm');

      runApp(LensDesktopApp(services: services));
    },
    (error, stack) {
      final r = reporter;
      if (r != null) {
        r.report(error, stack, context: 'Uncaught (zone)');
      } else {
        // Before logging exists: keep the record in the store at least.
        logStore.add(
          LogRecord(
            sequence: 0,
            time: DateTime.now(),
            level: LogLevel.fatal,
            source: 'desktop.startup',
            message: 'Startup failed: $error',
            error: error,
            stackTrace: stack,
          ),
        );
      }
    },
  );
}

final class _DebugPrintSink implements LogSink {
  const _DebugPrintSink();
  @override
  void add(LogRecord record) => debugPrint('[${record.level.name}] ${record.source}: ${record.message}');
}
