import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import '../models.dart';
import '../storage.dart';
import 'database_service.dart';

/// Экспорт данных приложения в JSON-файлы.
class ExportService {
  /// Сохраняет JSON-строку в файл через системный диалог.
  /// Возвращает null при успехе или текст ошибки.
  static Future<String?> _saveJson(String fileName, String jsonString) async {
    try {
      final bytes = utf8.encode(jsonString);
      final saved = await FilePicker.platform.saveFile(
        fileName: fileName,
        bytes: bytes,
      );
      // На некоторых платформах saveFile возвращает путь, на
      // других — null без исключения; считаем оба исходы успехом.
      if (saved == null && kIsWeb) return 'Не удалось сохранить файл';
      return null;
    } catch (e) {
      return 'Не удалось сохранить файл: $e';
    }
  }

  /// Выгрузка результатов текущего студента.
  static Future<String?> exportStudentResults(Student student) async {
    final storage = AppStorage.instance;
    final results = storage.resultsFor(student.id)
      ..sort((a, b) => b.date.compareTo(a.date));

    final payload = {
      'exported_at': DateTime.now().toIso8601String(),
      'student': {
        'name': student.name,
        'group': student.group,
        'login': student.login,
      },
      'results': [
        for (final r in results)
          {
            'ticket': storage.ticketById(r.ticketId)?.title ?? r.ticketId,
            'score': r.score,
            'total': r.total,
            'percent': r.percent,
            'passed': r.passed,
            'date': r.date.toIso8601String(),
          },
      ],
    };

    final json = const JsonEncoder.withIndent('  ').convert(payload);
    final fileName = 'results_${student.login}_${_stamp(DateTime.now())}.json';
    return await _saveJson(fileName, json);
  }

  /// Выгрузка данных преподавателя в два отдельных файла:
  /// студенты (без паролей) и билеты со всеми настройками.
  static Future<String?> exportTeacherData() async {
    final db = AppStorage.instance.db;
    final stamp = _stamp(DateTime.now());

    // --- Файл 1: студенты ---
    final studentsPayload = {
      'exported_at': DateTime.now().toIso8601String(),
      'students': [
        for (final s in db.students)
          if (s.role == 'student')
            {
              'name': s.name,
              'group': s.group,
              'login': s.login,
            },
      ],
    };

    final studentsErr = await _saveJson(
      'students_$stamp.json',
      const JsonEncoder.withIndent('  ').convert(studentsPayload),
    );
    if (studentsErr != null) return 'Студенты: $studentsErr';

    // --- Файл 2: билеты со всеми настройками ---
    final ticketsPayload = {
      'exported_at': DateTime.now().toIso8601String(),
      'tickets': db.tickets.map((t) => t.toJson()).toList(),
    };

    final ticketsErr = await _saveJson(
      'tickets_$stamp.json',
      const JsonEncoder.withIndent('  ').convert(ticketsPayload),
    );
    if (ticketsErr != null) return 'Билеты: $ticketsErr';

    return null;
  }

  /// Выгрузка всех проведённых занятий (журнала посещаемости).
  /// Сохраняется в отдельный файл lessons_...json.
  static Future<String?> exportLessons() async {
    try {
      // 1. Получаем все занятия из SQLite базы
      final lessons = await DatabaseService.instance.loadLessons();

      if (lessons.isEmpty) {
        return 'Нет занятий для экспорта';
      }

      // 2. Формируем красивый JSON
      final payload = {
        'exported_at': DateTime.now().toIso8601String(),
        'lessons': lessons.map((l) => l.toJson()).toList(),
      };

      final json = const JsonEncoder.withIndent('  ').convert(payload);
      final fileName = 'lessons_${_stamp(DateTime.now())}.json';

      // 3. Вызываем системный диалог сохранения (аналогично билетам).
      // Пользователь сможет выбрать папку Lessons_Export или любую другую.
      return await _saveJson(fileName, json);
    } catch (e) {
      return 'Ошибка экспорта: $e';
    }
  }

  /// Метка времени для имени файла: 2026-11-30_15-28.
  static String _stamp(DateTime dt) =>
      '${dt.year}-${_two(dt.month)}-${_two(dt.day)}_${_two(dt.hour)}-${_two(dt.minute)}';

  static String _two(int v) => v.toString().padLeft(2, '0');
}
