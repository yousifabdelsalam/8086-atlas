import 'dart:io';

/// Where the app keeps settings and logs. No network, no registry: a folder
/// under %APPDATA% (or the temp folder if that is missing).
final class AppPaths {
  const AppPaths(this.root);

  factory AppPaths.resolve() {
    final appData = Platform.environment['APPDATA'];
    final base = appData != null && appData.isNotEmpty ? appData : Directory.systemTemp.path;
    return AppPaths(Directory('$base${Platform.pathSeparator}Lens86'));
  }

  final Directory root;

  Directory get logs => Directory('${root.path}${Platform.pathSeparator}logs');
  File get settings => File('${root.path}${Platform.pathSeparator}settings.json');
}
