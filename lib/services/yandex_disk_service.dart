import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:yandex_disk/yandex_disk.dart';
import '../models.dart';
import '../storage.dart';
import 'token_storage.dart';

class YandexDiskService {
  static const String _baseUrl = 'https://cloud-api.yandex.net';

  static const String resultsFolder = '/exam_data/exam_results';
  static const String codesFolder = '/exam_data/code';
  static const String ticketsFolder = '/exam_data/tickets';
  static const String retakesFolder = '/exam_data/retakes'; // ← ПАПКА ПЕРЕСДАЧ

  /// Загружает обновлённый результат с флагом пересдачи на Диск.
  Future<void> uploadRetake({
    required ExamResult result,
    required Ticket ticket,
    required Student student,
  }) async {
    final token = await TokenStorage.getToken();
    // БЫЛО: if (token == null || token.isEmpty) return;
    // СТАЛО:
    if (token == null || token.isEmpty) {
      throw Exception('Требуется авторизация в Яндексе для отправки пересдачи');
    }

    await _ensureFolderExists(token, retakesFolder);

    // Формат должен совпадать с тем, что ожидает PublicSyncService._parseResultFile
    final payload = {
      'student': {
        'login': student.login,
      },
      'ticket': {
        'id': ticket.id,
        'title': ticket.title,
      },
      'result': {
        'id': result.id,
        'score': result.score,
        'total': result.total,
        'percent': result.percent,
        'passed': result.passed,
        'date': result.date.toIso8601String(),
        'is_retake_allowed': result.isRetakeAllowed,
      }
    };

    final jsonString = const JsonEncoder.withIndent('  ').convert(payload);
    final bytes = utf8.encode(jsonString);
    final fileName = 'retake_${result.id}.json';
    final path = '$retakesFolder/$fileName';

    final api = YandexDiskApi(_baseUrl, token);
    try {
      await api.uploadDiskResource(
        path: path,
        binaryData: bytes,
        overwrite: true,
      );
      if (kDebugMode) debugPrint('DISK RETAKE UPLOAD OK: $path');
    } on DioError catch (e) {
      if (kDebugMode) {
        debugPrint('DISK RETAKE STATUS: ${e.response?.statusCode}');
        debugPrint('DISK RETAKE BODY: ${e.response?.data}');
      }
      rethrow;
    }
  }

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

  Future<void> deleteTeacherCode(String code) async {
    final token = await TokenStorage.getToken();
    if (token == null) return;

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
        'is_retake_allowed': result.isRetakeAllowed,
      },
      'questions_details': questionsDetails,
    };
  }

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
