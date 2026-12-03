import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:yandex_disk/yandex_disk.dart';
import '../models.dart';
import '../storage.dart';
import 'token_storage.dart';

class YandexDiskService {
  static const String _baseUrl = 'https://cloud-api.yandex.net';

  /// Папка результатов внутри опубликованной папки exam_data.
  /// PublicSyncService._walk обходит дерево рекурсивно и подхватывает
  /// result_*.json оттуда при синхронизации.
  static const String resultsFolder = '/exam_data/exam_results';

  /// Папка кодов преподавателей внутри exam_data: файлы вида
  /// TCH_XXXX_XXXX.ecod.
  static const String codesFolder = '/exam_data/code';

  /// Папка билетов: файлы вида ticket_<id>.json с полем allowed_groups.
  /// Выгружаются из экрана «Доступ билетов к группам», чтобы настройки
  /// доступа распространялись на все устройства.
  static const String ticketsFolder = '/exam_data/tickets';

  /// Выгружает результат попытки. Файл анонимизирован: вместо ФИО и
  /// группы — только логин. Публичная папка открыта любому, у кого есть
  /// код доступа, поэтому персональные данные туда не попадают.
  /// Привязка к студенту на принимающем устройстве происходит по логину
  /// (PublicSyncService._parseResultFile это умеет).
  Future<void> uploadResult({
    required ExamResult result,
    required Ticket ticket,
    required Student student,
  }) async {
    final token = await TokenStorage.getToken();
    if (token == null) throw Exception('Требуется авторизация в Яндексе');

    await _ensureFolderExists(token, resultsFolder);

    final api = YandexDiskApi(_baseUrl, token);
    final report = _buildReport(result, ticket, student);
    final jsonString = const JsonEncoder.withIndent('  ').convert(report);
    final bytes = utf8.encode(jsonString);

    // Имя файла — без ФИО: логин + билет + метка времени.
    final fileName = 'result_${student.login}_'
        '${ticket.id}_${DateTime.now().millisecondsSinceEpoch}.json';
    final path = '$resultsFolder/$fileName';

    try {
      await api.uploadDiskResource(
        path: path,
        binaryData: bytes,
        overwrite: true,
      );
      if (kDebugMode) debugPrint('DISK UPLOAD OK: $path');
    } on DioError catch (e) {
      if (kDebugMode) {
        debugPrint('DISK STATUS: ${e.response?.statusCode}');
        debugPrint('DISK BODY: ${e.response?.data}');
      }
      rethrow;
    }
  }

  /// Выгружает билет вместе с настройкой доступа групп.
  /// Вызывается из экрана «Доступ билетов к группам» при сохранении.
  Future<void> uploadTicket(Ticket ticket) async {
    final token = await TokenStorage.getToken();
    if (token == null) throw Exception('Требуется авторизация в Яндексе');

    await _ensureFolderExists(token, ticketsFolder);

    final api = YandexDiskApi(_baseUrl, token);
    final jsonString =
        const JsonEncoder.withIndent('  ').convert(ticket.toJson());
    final bytes = utf8.encode(jsonString);

    final fileName = 'ticket_${ticket.id}.json';
    final path = '$ticketsFolder/$fileName';

    try {
      await api.uploadDiskResource(
        path: path,
        binaryData: bytes,
        overwrite: true,
      );
      if (kDebugMode) debugPrint('DISK TICKET UPLOAD OK: $path');
    } on DioError catch (e) {
      if (kDebugMode) {
        debugPrint('DISK TICKET STATUS: ${e.response?.statusCode}');
        debugPrint('DISK TICKET BODY: ${e.response?.data}');
      }
      rethrow;
    }
  }

  /// Удаляет файл билета с Диска (при удалении билета преподавателем).
  /// Без токена тихо ничего не делает.
  Future<void> deleteTicket(String ticketId) async {
    final token = await TokenStorage.getToken();
    if (token == null) return;

    final path = '$ticketsFolder/ticket_$ticketId.json';
    final dio = Dio(BaseOptions(
      baseUrl: _baseUrl,
      headers: {'Authorization': 'OAuth $token'},
    ));
    try {
      await dio.delete('/v1/disk/resources', queryParameters: {
        'path': path,
        'permanently': 'true',
      });
      if (kDebugMode) debugPrint('DISK TICKET DELETE OK: $path');
    } on DioError catch (e) {
      if (e.response?.statusCode == 404) return;
      rethrow;
    }
  }

  /// Выгружает регистрационный код преподавателя в /exam_data/code
  /// файлом вида TCH_XXXX_XXXX.ecod. Содержимое — зашифрованный
  /// (XOR + Base64) JSON кода, тем же способом, что и ссылка на папку.
  ///
  /// Безопасность: публикуются ТОЛЬКО использованные коды. Неиспользованный
  /// код в публичной папке — это ключ к регистрации преподавателем, который
  /// увидит любой, кто скачает приложение. Поэтому неиспользованный код
  /// передаётся преподавателю напрямую (лично, в мессенджере), а на Диск
  /// код ложится после расходования — как маркер «код потрачен» для
  /// остальных устройств.
  Future<void> uploadTeacherCode(TeacherCode code) async {
    if (!code.used) {
      if (kDebugMode) {
        debugPrint('DISK CODE UPLOAD SKIPPED: "${code.code}" not used yet — '
            'неиспользованные коды не публикуются');
      }
      return;
    }

    final token = await TokenStorage.getToken();
    if (token == null) throw Exception('Требуется авторизация в Яндексе');

    await _ensureFolderExists(token, codesFolder);

    final api = YandexDiskApi(_baseUrl, token);
    final content = AppStorage.encodeCode(jsonEncode(code.toJson()));
    final bytes = utf8.encode(content);

    final fileName =
        '${code.code.replaceAll(RegExp(r'[^A-Z0-9]', caseSensitive: false), '_')}.ecod';
    final path = '$codesFolder/$fileName';

    try {
      await api.uploadDiskResource(
        path: path,
        binaryData: bytes,
        overwrite: true,
      );
      if (kDebugMode) debugPrint('DISK CODE UPLOAD OK: $path');
    } on DioError catch (e) {
      if (kDebugMode) {
        debugPrint('DISK CODE STATUS: ${e.response?.statusCode}');
        debugPrint('DISK CODE BODY: ${e.response?.data}');
      }
      rethrow;
    }
  }

  /// Удаляет файл кода с Диска (при регистрации по коду и при удалении
  /// неиспользованного кода админом).
  Future<void> deleteTeacherCode(String code) async {
    final token = await TokenStorage.getToken();
    if (token == null) return; // нет токена — нет удаления, тихо

    final fileName =
        '${code.replaceAll(RegExp(r'[^A-Z0-9]', caseSensitive: false), '_')}.ecod';
    final path = '$codesFolder/$fileName';

    final dio = Dio(BaseOptions(
      baseUrl: _baseUrl,
      headers: {'Authorization': 'OAuth $token'},
    ));
    try {
      await dio.delete('/v1/disk/resources', queryParameters: {
        'path': path,
        'permanently': 'true',
      });
      if (kDebugMode) debugPrint('DISK CODE DELETE OK: $path');
    } on DioError catch (e) {
      if (e.response?.statusCode == 404) return;
      if (kDebugMode) {
        debugPrint('DISK CODE DELETE ERROR: '
            '${e.response?.statusCode} ${e.response?.data}');
      }
      rethrow;
    }
  }

  /// Создаёт папку на Диске, если её ещё нет. 409 = уже существует —
  /// не ошибка.
  Future<void> _ensureFolderExists(String token, String folder) async {
    final dio = Dio(BaseOptions(
      baseUrl: _baseUrl,
      headers: {'Authorization': 'OAuth $token'},
    ));
    try {
      await dio.put('/v1/disk/resources', queryParameters: {'path': folder});
      if (kDebugMode) debugPrint('DISK FOLDER CREATED: $folder');
    } on DioError catch (e) {
      if (e.response?.statusCode != 409) {
        if (kDebugMode) {
          debugPrint('DISK FOLDER ERROR: '
              '${e.response?.statusCode} ${e.response?.data}');
        }
        rethrow;
      }
    }
  }

  /// Собирает отчёт о попытке. Анонимизирован: в блоке student — только
  /// логин, без ФИО и группы. Подробности ответов по вопросам остаются:
  /// сами билеты и так лежат в публичной папке, секретов здесь нет.
  Map<String, dynamic> _buildReport(
      ExamResult result, Ticket ticket, Student student) {
    final questionsDetails = <Map<String, dynamic>>[];
    for (var i = 0; i < ticket.questions.length; i++) {
      final q = ticket.questions[i];
      final given = i < result.answers.length ? result.answers[i] : null;
      questionsDetails.add({
        'question': q.text,
        'options': q.options,
        'correct_answer': q.correct,
        'student_answer': given,
        'is_correct': given == q.correct,
        'hint': q.hint,
      });
    }
    return {
      'student': {
        'login': student.login,
      },
      'ticket': {'id': ticket.id, 'title': ticket.title},
      'result': {
        'score': result.score,
        'total': result.total,
        'percent': result.percent,
        'passed': result.passed,
        'date': result.date.toIso8601String(),
      },
      'questions_details': questionsDetails,
    };
  }

  /// Выгружает код доступа в /exam_data/code файлом вида ACC_XXXX_XXXX.acod.
  Future<void> uploadAccessCode(AccessCode code) async {
    final token = await TokenStorage.getToken();
    if (token == null) throw Exception('Требуется авторизация в Яндексе');

    await _ensureFolderExists(token, codesFolder);

    final api = YandexDiskApi(_baseUrl, token);
    final content = AppStorage.encodeCode(jsonEncode(code.toJson()));
    final bytes = utf8.encode(content);

    final fileName =
        '${code.code.replaceAll(RegExp(r'[^A-Z0-9]', caseSensitive: false), '_')}.acod';
    final path = '$codesFolder/$fileName';

    try {
      await api.uploadDiskResource(
        path: path,
        binaryData: bytes,
        overwrite: true,
      );
      if (kDebugMode) debugPrint('DISK ACCESS CODE UPLOAD OK: $path');
    } on DioError catch (e) {
      if (kDebugMode) {
        debugPrint('DISK ACCESS CODE STATUS: ${e.response?.statusCode}');
      }
      rethrow;
    }
  }

  /// Удаляет файл кода доступа (при отзыве или удалении).
  Future<void> deleteAccessCode(String code) async {
    final token = await TokenStorage.getToken();
    if (token == null) return;

    final fileName =
        '${code.replaceAll(RegExp(r'[^A-Z0-9]', caseSensitive: false), '_')}.acod';
    final path = '$codesFolder/$fileName';

    final dio = Dio(BaseOptions(
      baseUrl: _baseUrl,
      headers: {'Authorization': 'OAuth $token'},
    ));
    try {
      await dio.delete('/v1/disk/resources', queryParameters: {
        'path': path,
        'permanently': 'true',
      });
      if (kDebugMode) debugPrint('DISK ACCESS CODE DELETE OK: $path');
    } on DioError catch (e) {
      if (e.response?.statusCode == 404) return;
      rethrow;
    }
  }

  /// Выкладывает отозванную копию .acod с явно переданным токеном.
  /// Отличие от uploadAccessCode: токен не читается из хранилища, а
  /// приходит снаружи — он может ехать внутри транспортного QR на
  /// устройство, где свой токен ещё не настроен.
  ///
  /// Перезапись, а не удаление: отозванный файл доходит до всех
  /// устройств при синхронизации (mergeRemoteAccessCode переносит
  /// отзыв), удалённый — не расскажет никому ничего.
  Future<void> uploadAccessCodeWithToken(AccessCode code, String token) async {
    await _ensureFolderExists(token, codesFolder);

    final api = YandexDiskApi(_baseUrl, token);
    final content = AppStorage.encodeCode(jsonEncode(code.toJson()));
    final bytes = utf8.encode(content);

    final fileName =
        '${code.code.replaceAll(RegExp(r'[^A-Z0-9]', caseSensitive: false), '_')}.acod';
    final path = '$codesFolder/$fileName';

    try {
      await api.uploadDiskResource(
        path: path,
        binaryData: bytes,
        overwrite: true,
      );
      if (kDebugMode) debugPrint('DISK ACCESS CODE REVOKE OK: $path');
    } on DioError catch (e) {
      if (kDebugMode) {
        debugPrint('DISK ACCESS CODE REVOKE STATUS: ${e.response?.statusCode}');
      }
      rethrow;
    }
  }
}
