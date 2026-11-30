import 'dart:io';

/// Читает coverage/lcov.info и печатает покрытие по файлам,
/// отсортированное от худшего к лучшему.
void main() {
  final file = File('coverage/lcov.info');
  if (!file.existsSync()) {
    stderr.writeln('Нет coverage/lcov.info — запустите: flutter test --coverage');
    exit(1);
  }

  String? currentPath;
  int? linesFound;
  int? linesHit;

  final rows = <(String, int, int)>[]; // (путь, hit, found)

  void flush() {
    if (currentPath != null && linesFound != null && linesHit != null) {
      rows.add((currentPath!, linesHit!, linesFound!));
    }
    currentPath = null;
    linesFound = null;
    linesHit = null;
  }

  for (final line in file.readAsLinesSync()) {
    if (line.startsWith('SF:')) {
      flush();
      currentPath = line.substring(3).replaceAll('\\', '/');
    } else if (line.startsWith('LF:')) {
      linesFound = int.tryParse(line.substring(3));
    } else if (line.startsWith('LH:')) {
      linesHit = int.tryParse(line.substring(3));
    } else if (line == 'end_of_record') {
      flush();
    }
  }
  flush();

  if (rows.isEmpty) {
    stdout.writeln('Отчёт пуст.');
    return;
  }

  // Сортировка: сначала файлы с наименьшим покрытием.
  rows.sort((a, b) {
    final pa = a.$3 == 0 ? 0.0 : a.$2 / a.$3;
    final pb = b.$3 == 0 ? 0.0 : b.$2 / b.$3;
    return pa.compareTo(pb);
  });

  stdout.writeln('ПОКРЫТИЕ ПО ФАЙЛАМ (худшие сверху)');
  stdout.writeln('-' * 60);

  var totalHit = 0;
  var totalFound = 0;
  for (final (path, hit, found) in rows) {
    // Отрезаем префикс lib\ до имени проекта для читаемости.
    final name = path.replaceFirst(RegExp(r'^.*exam_app/lib/'), 'lib/');
    final pct = found == 0 ? 100.0 : hit * 100 / found;
    final bar = '=' * (pct / 5).round();
    stdout.writeln(
      '${pct.toStringAsFixed(1).padLeft(6)}% |${bar.padRight(20)}| $name '
          '($hit/$found)',
    );
    totalHit += hit;
    totalFound += found;
  }

  stdout.writeln('-' * 60);
  final total = totalFound == 0 ? 0.0 : totalHit * 100 / totalFound;
  stdout.writeln('ИТОГО: ${total.toStringAsFixed(1)}% ($totalHit/$totalFound строк)');
}
