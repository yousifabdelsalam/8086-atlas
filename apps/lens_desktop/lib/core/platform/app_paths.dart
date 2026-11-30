import 'dart:io';

/// Where the app keeps settings and logs. No network, no registry.
///
/// **Portable first:** when the folder that holds `8086Atlas.exe` is writable
/// (a USB stick, an unzipped folder), everything goes into a `data` folder
/// right next to the exe. That survives restarts on PCs that reset themselves when the app runs
/// from a USB stick or a thawed drive. Otherwise (for example under
/// Program Files) it falls back to `%APPDATA%\Lens86`.
final class AppPaths {
  const AppPaths(this.root, {this.portable = false});

  factory AppPaths.resolve({String? executable}) {
    final exe = File(executable ?? Platform.resolvedExecutable);
    final portable = Directory('${exe.parent.path}${Platform.pathSeparator}data');
    if (_writable(portable)) return AppPaths(portable, portable: true);
    final appData = Platform.environment['APPDATA'];
    final base = appData != null && appData.isNotEmpty ? appData : Directory.systemTemp.path;
    return AppPaths(Directory('$base${Platform.pathSeparator}Lens86'));
  }

  /// Creates [dir] if needed and proves a file can be written there.
  static bool _writable(Directory dir) {
    try {
      dir.createSync(recursive: true);
      final probe = File('${dir.path}${Platform.pathSeparator}.write_test');
      probe.writeAsStringSync('ok');
      probe.deleteSync();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  final Directory root;

  /// True when settings and logs live next to the exe.
  final bool portable;

  Directory get logs => Directory('${root.path}${Platform.pathSeparator}logs');
  File get settings => File('${root.path}${Platform.pathSeparator}settings.json');
}
