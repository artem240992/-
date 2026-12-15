import 'dart:convert';
import 'package:crypto/crypto.dart';

import '../data/repositories/student_repository.dart';
import 'enroll_rate_limiter.dart';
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
  static const _enrolledPath = '/students/enrolled.json';

  Future<Map<String, dynamic>> _loadRoster() async {
    String? raw;
    for (final path in [_studentsPath, '/exam_data/students.json']) {
      try {
        raw = await api.downloadText(path);
        if (raw != null) break;
      } on YandexDiskException {
        // 404 или сеть — пробуем следующий путь
      }
    }
    if (raw == null) {
      throw YandexDiskException('students.json not found on Disk');
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw YandexDiskException('students.json has invalid format');
    }
    return decoded;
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

    // Проход 1 — ищем точное совпадение хеша.
    for (final raw in list) {
      if (raw is! Map) continue;
      final s = Map<String, dynamic>.from(raw);
      final hash = s['enroll_token_hash'] as String?;
      if (hash == null || hash.isEmpty || hash != tokenHash) continue;

      final id = s['id'] as String?;
      if (id == null || id.isEmpty) continue;

      // Отозванный токен (хеш сохранён, флаг стоит).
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

    // Проход 2 — если не нашли по хешу, проверяем: есть ли в ростере
    // отозванные студенты без активного хеша. В этом случае считаем,
    // что токен отозван (точнее не определить — хеша уже нет).
    for (final raw in list) {
      if (raw is! Map) continue;
      final s = Map<String, dynamic>.from(raw);
      final revoked = s['enroll_revoked'] == true;
      final hash = s['enroll_token_hash'] as String?;
      final hasHash = hash != null && hash.isNotEmpty;
      if (revoked && !hasHash) {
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

  Future<void> _appendEnrolled(String studentId) async {
    Map<String, dynamic> current = {'enrolled': <String>[]};

    String? raw;
    for (final path in [_enrolledPath, '/exam_data/enrolled.json']) {
      try {
        raw = await api.downloadText(path);
        if (raw != null) break;
      } on YandexDiskException {
        // 404 — нормально
      }
    }

    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final parsed = jsonDecode(raw);
        if (parsed is Map<String, dynamic>) current = parsed;
      } catch (_) {
        // битый файл — перезапишем чистым
      }
    }

    final list = (current['enrolled'] as List? ?? const [])
        .map((e) => e.toString())
        .toList();
    if (!list.contains(studentId)) {
      list.add(studentId);
      current['enrolled'] = list;
      await api.uploadText(_enrolledPath, jsonEncode(current));
    }
  }
}