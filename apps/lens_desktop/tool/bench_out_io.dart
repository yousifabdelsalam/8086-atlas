import 'dart:io';

/// Appends [line] to %TEMP%\lens86_bench.json and quits.
void benchOut(String line) {
  File('${Directory.systemTemp.path}${Platform.pathSeparator}lens86_bench.json').writeAsStringSync('$line\n', mode: FileMode.append);
  exit(0);
}
