import 'dart:convert';
import 'package:crypto/crypto.dart';

import '../data/repositories/student_repository.dart';
import 'yandex_disk_api.dart';

enum EnrollError { invalidToken, expired, alreadyEnrolled, network }

class EnrollmentService {
  EnrollmentService({
    required this.api,
    required this.repo,
    required this.clock,
  });

  final YandexDiskApi api;
  final StudentRepository repo;
  final DateTime Function() clock;

  // Пути под реальную структуру Диска (см. лог синхронизации):
  //   /students/students.json
  //   /students/enrolled.json
  // Если 1С кладёт файлы в /exam_data/, поправьте обе константы
  // (или 1С — под эти пути).
  static const _studentsPath = '/students/students.json';
  static const _enrolledPath = '/students/enrolled.json';

  Future<Map<String, dynamic>> _loadRoster() async {
    String? raw;
    // На случай, если 1С ещё пишет в старый путь — пробуем оба.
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

      final expiresRaw = s['enroll_expires_at'] as String?;
      if (expiresRaw != null) {
        final expires = DateTime.tryParse(expiresRaw);
        if (expires != null && expires.isBefore(now)) {
          throw EnrollError.expired;
        }
      }

      final id = s['id'] as String?;
      if (id == null || id.isEmpty) continue;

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

    // Пробуем прочитать по новому пути, при 404 — по старому.
    String? raw;
    for (final path in [_enrolledPath, '/exam_data/enrolled.json']) {
      try {
        raw = await api.downloadText(path);
        if (raw != null) break;
      } on YandexDiskException {
        // 404 — нормально, файла ещё нет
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
      // Пишем по основному пути.
      await api.uploadText(_enrolledPath, jsonEncode(current));
    }
  }
}
