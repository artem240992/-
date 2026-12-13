import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../core/security/password_hasher.dart';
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

  static const _studentsPath = '/exam_data/students.json';
  static const _enrolledPath = '/exam_data/enrolled.json';

  Future<Map<String, dynamic>> _loadRoster() async {
    final raw = await api.downloadText(_studentsPath);
    if (raw == null) throw YandexDiskException('students.json not found');
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  Future<({String id, String fullName, String? group, String? examId})>
      resolveToken(String token) async {
    final roster = await _loadRoster();
    final tokenHash = sha256.convert(utf8.encode(token.trim())).toString();
    final now = clock();

    for (final s in (roster['students'] as List).cast<Map<String, dynamic>>()) {
      if (s['enroll_token_hash'] != tokenHash) continue;

      final expiresRaw = s['enroll_expires_at'] as String?;
      if (expiresRaw != null &&
          DateTime.parse(expiresRaw).isBefore(now)) {
        throw EnrollError.expired;
      }
      if (await repo.isEnrolled(s['id'] as String)) {
        throw EnrollError.alreadyEnrolled;
      }
      return (
        id: s['id'] as String,
        fullName: s['full_name'] as String,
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
    final raw = await api.downloadText(_enrolledPath);
    if (raw != null) {
      current = jsonDecode(raw) as Map<String, dynamic>;
    }
    final list = (current['enrolled'] as List).cast<String>();
    if (!list.contains(studentId)) {
      list.add(studentId);
      current['enrolled'] = list;
      await api.uploadText(_enrolledPath, jsonEncode(current));
    }
  }
}