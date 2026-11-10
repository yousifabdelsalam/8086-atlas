import 'package:flutter/widgets.dart';
import 'package:lens_common/lens_common.dart';

import '../../features/chip/chip_controller.dart';
import '../../features/session/data/machine_session.dart';
import '../../features/session/presentation/session_controller.dart';
import '../../features/settings/data/json_settings_repository.dart';
import '../../features/settings/presentation/settings_controller.dart';
import '../../features/stage/stage_controller.dart';
import '../../features/workspace/data/workspace_data.dart';
import '../../features/workspace/domain/workspace.dart';
import '../../features/workspace/presentation/workspace_controller.dart';
import '../errors/error_reporter.dart';
import '../logging/log_store.dart';
import '../platform/app_paths.dart';

/// The composition root: every concrete implementation is chosen here and
/// nowhere else (dependency inversion). Widgets get it through [AppScope].
final class AppServices {
  AppServices({
    required this.logger,
    required this.logStore,
    required this.paths,
    required this.errors,
    required this.settings,
    required this.workspace,
    required this.session,
    required this.stage,
    required this.chip,
  });

  factory AppServices.create({
    required Logger logger,
    required LogStore logStore,
    required AppPaths paths,
    required ErrorReporter errors,
    AssemblerService assembler = const IsolateAssemblerService(),
    SourceFileRepository files = const FileSourceRepository(),
    ExampleRepository examples = const AssetExampleRepository(),
  }) {
    final session = SessionController(
      session: MachineSession(logger: logger.child('session')),
      logger: logger.child('session'),
    );
    return AppServices(
      logger: logger,
      logStore: logStore,
      paths: paths,
      errors: errors,
      settings: SettingsController(JsonSettingsRepository(paths.settings), logger.child('settings')),
      workspace: WorkspaceController(
        assembler: assembler,
        files: files,
        examples: examples,
        logger: logger.child('workspace'),
      ),
      session: session,
      stage: StageController(session),
      chip: ChipController(session),
    );
  }

  final Logger logger;
  final LogStore logStore;
  final AppPaths paths;
  final ErrorReporter errors;
  final SettingsController settings;
  final WorkspaceController workspace;
  final SessionController session;
  final StageController stage;
  final ChipController chip;

  void dispose() {
    chip.dispose();
    stage.dispose();
    session.dispose();
    workspace.dispose();
    settings.dispose();
  }
}

/// Provides [AppServices] to the widget tree.
final class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope missing above $context');
    return scope!.services;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) => oldWidget.services != services;
}
