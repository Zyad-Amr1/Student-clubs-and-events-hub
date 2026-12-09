import 'dart:io';

class _FileCoverage {
  _FileCoverage(this.path);

  final String path;
  final List<int> hits = [];

  int get found => hits.length;
  int get hit => hits.where((count) => count > 0).length;
}

void main() {
  final lcov = File('coverage/lcov.info');
  if (!lcov.existsSync()) {
    stderr.writeln('Missing coverage/lcov.info; run flutter test --coverage.');
    exitCode = 2;
    return;
  }

  final entries = <String, _FileCoverage>{};
  _FileCoverage? current;
  for (final line in lcov.readAsLinesSync()) {
    if (line.startsWith('SF:')) {
      final path = _normalize(line.substring(3));
      current = _FileCoverage(path);
      if (entries.containsKey(path)) {
        stderr.writeln('Duplicate LCOV source record: $path');
        exitCode = 2;
        return;
      }
      entries[path] = current;
    } else if (line.startsWith('DA:') && current != null) {
      final fields = line.substring(3).split(',');
      if (fields.length < 2) {
        stderr.writeln('Malformed LCOV line record: $line');
        exitCode = 2;
        return;
      }
      current.hits.add(int.parse(fields[1]));
    } else if (line == 'end_of_record') {
      current = null;
    }
  }

  final production =
      Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
          .map((file) => _normalize(file.path))
          .toList()
        ..sort();

  final missing = production
      .where((path) => !entries.containsKey(path))
      .toList();
  for (final path in missing) {
    if (path != 'lib/app/routes.dart' || !_isConstantsOnlyRoutes(File(path))) {
      stderr.writeln('Production Dart file missing from LCOV: $path');
      exitCode = 2;
      return;
    }
    // Flutter omits compile-time-only files from instrumentation. Keep the
    // source represented in LCOV with zero executable lines; it adds no hits.
    entries[path] = _FileCoverage(path);
    lcov.writeAsStringSync(
      '${lcov.readAsStringSync().trimRight()}\nSF:$path\nLF:0\nLH:0\nend_of_record\n',
    );
  }

  final records = production.map((path) => entries[path]!).toList();
  final totalFound = records.fold<int>(0, (sum, file) => sum + file.found);
  final totalHit = records.fold<int>(0, (sum, file) => sum + file.hit);
  if (totalFound == 0) {
    stderr.writeln('LCOV contains no executable production lines.');
    exitCode = 2;
    return;
  }

  stdout.writeln(
    'Flutter production coverage: $totalHit/$totalFound lines '
    '(${(100 * totalHit / totalFound).toStringAsFixed(2)}%) across '
    '${production.length} Dart files.',
  );
  final groups = <String, List<_FileCoverage>>{};
  for (final file in records) {
    final path = file.path.substring('lib/'.length).split('/');
    final group = path.first == 'features' && path.length > 1
        ? 'features/${path[1]}'
        : path.first;
    groups.putIfAbsent(group, () => []).add(file);
  }
  for (final group in groups.keys.toList()..sort()) {
    final files = groups[group]!;
    final found = files.fold<int>(0, (sum, file) => sum + file.found);
    final hit = files.fold<int>(0, (sum, file) => sum + file.hit);
    final percentage = found == 0 ? 100.0 : 100 * hit / found;
    stdout.writeln(
      '  $group: $hit/$found lines (${percentage.toStringAsFixed(2)}%)',
    );
  }

  if (100 * totalHit / totalFound < 80) {
    stderr.writeln('Flutter production line coverage is below the 80% gate.');
    exitCode = 1;
  }
}

String _normalize(String path) => path.replaceAll('\\', '/');

bool _isConstantsOnlyRoutes(File file) {
  if (!file.existsSync()) return false;
  final lines = file.readAsLinesSync();
  var sawClass = false;
  var sawConstant = false;
  for (final line in lines) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('//')) continue;
    if (trimmed.startsWith('import ')) continue;
    if (trimmed == 'abstract final class AppRoutes {') {
      sawClass = true;
      continue;
    }
    if (trimmed == '}') continue;
    if (RegExp(r"^static const \w+ = '[^']*';$").hasMatch(trimmed)) {
      sawConstant = true;
      continue;
    }
    return false;
  }
  return sawClass && sawConstant;
}
