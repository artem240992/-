import 'dart:convert';
import 'package:crypto/crypto.dart';

import '../core/security/hmac_verifier.dart';
import '../data/repositories/student_repository.dart';
import 'enroll_rate_limiter.dart';
import 'hmac_settings.dart';
import 'outbox_service.dart';
import 'yandex_disk_api.dart';

enum EnrollError {
  invalidToken,
  expired,
  alreadyEnrolled,
  revoked,
  rateLimited,
  network,
}

class EnrollmentService {
  EnrollmentService({
    required this.api,
    required this.repo,
    required this.clock,
    EnrollRateLimiter? rateLimiter,
  }) : rateLimiter = rateLimiter ?? EnrollRateLimiter();

  final YandexDiskApi api;
  final StudentRepository repo;
  final DateTime Function() clock;
  final EnrollRateLimiter rateLimiter;

  static const _studentsPath = '/students/students.json';

  Future<Map<String, dynamic>> _loadRoster() async {
    String? raw;
    String? usedPath;

    for (final path in [_studentsPath, '/exam_data/students.json']) {
      try {
        raw = await api.downloadText(path);
        if (raw != null) {
          usedPath = path;
          break;
        }
      } on YandexDiskException {
        // 404 или сеть — пробуем следующий путь
      }
    }
    if (raw == null || usedPath == null) {
      throw YandexDiskException('students.json not found on Disk');
    }

    // HMAC-проверка (если настроена)
    await _verifyStudentsSignature(raw, usedPath);

    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw YandexDiskException('students.json has invalid format');
    }
    return decoded;
  }

  /// Проверка HMAC-подписи `students.json`.
  /// Если `.sig` рядом нет — поведение зависит от флага «Требовать подпись»:
  /// - `true` → `EnrollError.invalidToken` (не доверяем файлу);
  /// - `false` → пропускаем (legacy-режим).
  Future<void> _verifyStudentsSignature(String content, String path) async {
    String? sigBody;
    try {
      sigBody = await api.downloadText('$path.sig');
    } on YandexDiskException {
      sigBody = null;
    }

    final secret = await HmacSettings.getSecret();
    final enforce = await HmacSettings.isEnforced();

    if (sigBody == null) {
      if (enforce) {
        throw EnrollError.invalidToken;
      }
      return;
    }

    if (secret == null || secret.isEmpty) {
      if (enforce) {
        throw EnrollError.invalidToken;
      }
      return;
    }

    final ok = HmacVerifier.verify(
      content: content,
      signatureHex: sigBody,
      secret: secret,
    );
    if (!ok) {
      throw EnrollError.invalidToken;
    }
  }

  Future<({String id, String fullName, String? group, String? examId})>
      resolveToken(String token) async {
    if (!await rateLimiter.isAllowed()) {
      throw EnrollError.rateLimited;
    }

    try {
      final result = await _doResolveToken(token);
      await rateLimiter.recordSuccess();
      return result;
    } on EnrollError catch (e) {
      if (e == EnrollError.invalidToken ||
          e == EnrollError.expired ||
          e == EnrollError.revoked) {
        await rateLimiter.recordFailure();
      }
      rethrow;
    }
  }

  Future<({String id, String fullName, String? group, String? examId})>
      _doResolveToken(String token) async {
    final roster = await _loadRoster();
    final list = roster['students'];
    if (list is! List) {
      throw YandexDiskException('students.json: missing "students" array');
    }

    final tokenHash = sha256.convert(utf8.encode(token.trim())).toString();
    final now = clock();

    for (final raw in list) {
      if (raw is! Map) continue;
      final s = Map<String, dynamic>.from(raw);
      final hash = s['enroll_token_hash'] as String?;
      if (hash == null || hash.isEmpty || hash != tokenHash) continue;

      final id = s['id'] as String?;
      if (id == null || id.isEmpty) continue;

      if (s['enroll_revoked'] == true) {
        throw EnrollError.revoked;
      }

      final expiresRaw = s['enroll_expires_at'] as String?;
      if (expiresRaw != null) {
        final expires = DateTime.tryParse(expiresRaw);
        if (expires != null && expires.isBefore(now)) {
          throw EnrollError.expired;
        }
      }

      if (await repo.isEnrolled(id)) {
        throw EnrollError.alreadyEnrolled;
      }

      return (
        id: id,
        fullName: (s['full_name'] as String?) ?? '',
        group: s['group'] as String?,
        examId: s['exam_id'] as String?,
      );
    }

    // Если не нашли по хешу — проверяем, есть ли отозванные без хеша.
    for (final raw in list) {
      if (raw is! Map) continue;
      final s = Map<String, dynamic>.from(raw);
      if (s['enroll_revoked'] == true &&
          (s['enroll_token_hash'] == null ||
              (s['enroll_token_hash'] as String).isEmpty)) {
        throw EnrollError.revoked;
      }
    }

    throw EnrollError.invalidToken;
  }

  Future<void> completeEnrollment({
    required String studentId,
    required String fullName,
    String? group,
    String? examId,
    required String password,
  }) async {
    if (password.length < 8) {
      throw ArgumentError('Пароль должен быть не короче 8 символов');
    }
    await repo.createStudent(
      id: studentId,
      fullName: fullName,
      group: group,
      examId: examId,
      password: password,
    );
    await _appendEnrolled(studentId);
  }

  /// Кладём запись в outbox и пытаемся сразу отправить.
  /// Если сети нет — уйдёт позже (processPending в main.dart, раз в 5 минут).
  Future<void> _appendEnrolled(String studentId) async {
    await OutboxService.instance.enqueue(
      OutboxKind.enrolled,
      {'student_id': studentId},
    );
    try {
      await OutboxService.instance.processPending(api);
    } catch (_) {
      // нет сети — запись останется в очереди
    }
  }
}
