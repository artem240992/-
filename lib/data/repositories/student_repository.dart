import '../../core/security/password_hasher.dart';

class StudentRepository {
  StudentRepository(this._db);
  final dynamic _db; // ваш DatabaseService

  Future<void> createStudent({
    required String id,
    required String fullName,
    required String password,
    String? group,
    String? examId,
  }) async {
    final hash = PasswordHasher.hash(password);
    await _db.insertStudentRaw(
      id: id,
      fullName: fullName,
      passwordHash: hash,
      group: group,
      examId: examId,
    );
  }

  Future<bool> verifyPassword(String id, String password) async {
    final hash = await _db.getPasswordHash(id);
    return hash != null && PasswordHasher.verify(password, hash);
  }

  Future<bool> isEnrolled(String id) async {
    final hash = await _db.getPasswordHash(id);
    return hash != null;
  }
}