import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import '../models.dart';
import '../core/security/password_hasher.dart';

class DatabaseService {
  static final DatabaseService instance = DatabaseService._init();
  DatabaseService._init();

  static Database? _db;

  /// В тестах включается через test/flutter_test_config.dart,
  /// чтобы каждый изолят работал со своей in-memory БД и не ловил
  /// database is locked между параллельными тестовыми файлами.
  static bool useInMemoryDatabase = false;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  Future<Database> _open() async {
    final String path;
    if (useInMemoryDatabase) {
      path = inMemoryDatabasePath;
    } else {
      final dir = await getDatabasesPath();
      path = p.join(dir, 'exam_app.db');
    }

    return openDatabase(
      path,
      version: 8,
      onCreate: (db, version) async {
        await _createStudentsTable(db);
        await db.execute('''
          CREATE TABLE tickets (
            id TEXT PRIMARY KEY, title TEXT NOT NULL,
            questions_json TEXT NOT NULL, allowed_groups TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE results (
            id TEXT PRIMARY KEY, student_id TEXT NOT NULL,
            ticket_id TEXT NOT NULL, score INTEGER, total INTEGER,
            percent INTEGER, passed INTEGER, date TEXT, answers_json TEXT,
            is_retake_allowed INTEGER DEFAULT 0, ticket_title TEXT
          )
        ''');
        await _createLessonTables(db);
        await _createOutboxTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db
              .execute('ALTER TABLE tickets ADD COLUMN allowed_groups TEXT');
        }
        if (oldVersion < 3) {
          await _createLessonTables(db);
        }
        if (oldVersion < 4) {
          await db.execute(
              "ALTER TABLE lessons ADD COLUMN lesson_type TEXT DEFAULT 'Лекция'");
          await db.execute(
              "ALTER TABLE lessons ADD COLUMN pair_count INTEGER DEFAULT 1");
        }
        if (oldVersion < 5) {
          await db
              .execute("ALTER TABLE attendance_records ADD COLUMN grade TEXT");
        }
        if (oldVersion < 6) {
          await _migratePasswordsToHashes(db);
          await _safeAddColumn(
            db,
            'results',
            'is_retake_allowed',
            'INTEGER DEFAULT 0',
          );
          await _safeAddColumn(db, 'results', 'ticket_title', 'TEXT');
        }
        if (oldVersion < 8) {
          await _createOutboxTable(db);
        }
      },
    );
  }

  Future<void> _safeAddColumn(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    final cols = await db.rawQuery('PRAGMA table_info($table)');
    final has = cols.any((c) => c['name'] == column);
    if (!has) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  Future<void> _createStudentsTable(Database db) async {
    await db.execute('''
      CREATE TABLE students (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        "group" TEXT,
        login TEXT,
        role TEXT,
        password_hash TEXT,
        is_pro INTEGER DEFAULT 0,
        allowed_groups TEXT,
        enrolled INTEGER DEFAULT 0,
        enroll_token_hash TEXT,
        enroll_expires_at TEXT
      )
    ''');
  }

  Future<void> _createOutboxTable(Database db) async {
    await db.execute('''
    CREATE TABLE IF NOT EXISTS outbox (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL,
      payload TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      attempts INTEGER DEFAULT 0,
      next_retry_at INTEGER DEFAULT 0,
      last_error TEXT,
      status TEXT DEFAULT 'pending'
    )
  ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_outbox_next ON outbox(status, next_retry_at)');
  }

  Future<void> _createLessonTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS lessons (
        id TEXT PRIMARY KEY,
        "group" TEXT NOT NULL,
        subject TEXT NOT NULL,
        lesson_type TEXT DEFAULT 'Лекция',
        pair_count INTEGER DEFAULT 1,
        teacher TEXT,
        lesson_date TEXT NOT NULL,
        notes TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS attendance_records (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        lesson_id TEXT NOT NULL,
        student_id TEXT NOT NULL,
        student_name TEXT NOT NULL,
        status TEXT NOT NULL,
        grade TEXT,
        note TEXT
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_attendance_lesson ON attendance_records (lesson_id)');
  }

  // ==================== МИГРАЦИЯ ПАРОЛЕЙ ====================

  static bool _isHex(String s) => s.codeUnits.every((c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x46) ||
      (c >= 0x61 && c <= 0x66));

  static bool _isLegacyHash(String s) {
    final parts = s.split(':');
    if (parts.length != 2) return false;
    return parts[0].length == 64 &&
        parts[1].length == 64 &&
        _isHex(parts[0]) &&
        _isHex(parts[1]);
  }

  Future<void> _migratePasswordsToHashes(Database db) async {
    final cols = await db.rawQuery('PRAGMA table_info(students)');
    final colNames = cols.map((c) => c['name'] as String).toList();

    if (!colNames.contains('password_hash')) {
      await db.execute('ALTER TABLE students ADD COLUMN password_hash TEXT');
    }
    if (!colNames.contains('enrolled')) {
      await db.execute(
          'ALTER TABLE students ADD COLUMN enrolled INTEGER DEFAULT 0');
    }
    if (!colNames.contains('is_pro')) {
      await db
          .execute('ALTER TABLE students ADD COLUMN is_pro INTEGER DEFAULT 0');
    }
    if (!colNames.contains('allowed_groups')) {
      await db.execute('ALTER TABLE students ADD COLUMN allowed_groups TEXT');
    }
    if (!colNames.contains('enroll_token_hash')) {
      await db
          .execute('ALTER TABLE students ADD COLUMN enroll_token_hash TEXT');
    }
    if (!colNames.contains('enroll_expires_at')) {
      await db
          .execute('ALTER TABLE students ADD COLUMN enroll_expires_at TEXT');
    }

    if (colNames.contains('password')) {
      final rows = await db.query(
        'students',
        columns: ['id', 'password'],
        where: "password IS NOT NULL AND password != ''",
      );
      for (final row in rows) {
        final raw = row['password'] as String;
        final String hash;
        if (_isLegacyHash(raw)) {
          hash = raw;
        } else {
          hash = PasswordHasher.hash(raw);
        }
        await db.update(
          'students',
          {
            'password_hash': hash,
            'password': null,
            'enrolled': 1,
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
      await db.execute(
          'UPDATE students SET password = NULL WHERE password IS NOT NULL');
    }

    await db.execute(
      "UPDATE students SET enrolled = 1 "
      "WHERE password_hash IS NOT NULL AND password_hash != '' AND enrolled = 0",
    );
  }

  // ---------- STUDENTS ----------

  Future<void> upsertStudents(List<Student> students) async {
    final db = await database;
    final batch = db.batch();
    for (final s in students) {
      batch.rawInsert('''
        INSERT INTO students
          (id, name, "group", login, role, is_pro, allowed_groups,
           enrolled, enroll_token_hash, enroll_expires_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          name = excluded.name,
          "group" = CASE WHEN excluded."group" != '' THEN excluded."group" ELSE students."group" END,
          login = CASE WHEN excluded.login != '' THEN excluded.login ELSE students.login END,
          role = CASE WHEN excluded.role != '' THEN excluded.role ELSE students.role END,
          is_pro = CASE WHEN excluded.is_pro = 1 THEN 1 ELSE students.is_pro END,
          allowed_groups = CASE WHEN excluded.allowed_groups != '' THEN excluded.allowed_groups ELSE students.allowed_groups END,
          enrolled = CASE
            WHEN students.password_hash IS NOT NULL AND students.password_hash != '' THEN 1
            WHEN excluded.enrolled = 1 THEN 1
            ELSE students.enrolled
          END,
          enroll_token_hash = CASE
            WHEN excluded.enroll_token_hash IS NOT NULL AND excluded.enroll_token_hash != '' THEN excluded.enroll_token_hash
            ELSE students.enroll_token_hash
          END,
          enroll_expires_at = CASE
            WHEN excluded.enroll_token_hash IS NOT NULL AND excluded.enroll_token_hash != '' THEN excluded.enroll_expires_at
            ELSE students.enroll_expires_at
          END
      ''', [
        s.id,
        s.name,
        s.group,
        s.login,
        s.role.code,
        s.isPro ? 1 : 0,
        s.allowedGroups.join(','),
        s.enrolled ? 1 : 0,
        s.enrollTokenHash,
        s.enrollExpiresAt?.toIso8601String(),
      ]);
    }
    await batch.commit(noResult: true);
  }

  Future<void> insertStudentRaw({
    required String id,
    required String fullName,
    required String passwordHash,
    String? group,
    String? examId,
    String? login,
    String role = 'student',
  }) async {
    final db = await database;
    final enrolled = passwordHash.isNotEmpty ? 1 : 0;
    await db.rawInsert('''
      INSERT INTO students
        (id, name, "group", login, role, password_hash, enrolled)
      VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name,
        "group" = CASE WHEN excluded."group" != '' THEN excluded."group" ELSE students."group" END,
        login = CASE WHEN excluded.login != '' THEN excluded.login ELSE students.login END,
        role = CASE WHEN excluded.role != '' THEN excluded.role ELSE students.role END,
        password_hash = CASE
          WHEN excluded.password_hash IS NOT NULL AND excluded.password_hash != '' THEN excluded.password_hash
          ELSE students.password_hash
        END,
        enrolled = CASE
          WHEN excluded.enrolled = 1 THEN 1
          WHEN students.password_hash IS NOT NULL AND students.password_hash != '' THEN 1
          ELSE students.enrolled
        END
    ''', [
      id,
      fullName,
      group ?? '',
      login ?? id,
      role,
      passwordHash,
      enrolled,
    ]);
  }

  Future<String?> getPasswordHash(String studentId) async {
    final db = await database;
    final rows = await db.query(
      'students',
      columns: ['password_hash'],
      where: 'id = ?',
      whereArgs: [studentId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['password_hash'] as String?;
  }

  Future<void> updatePasswordHash(String studentId, String hash) async {
    final db = await database;
    await db.update(
      'students',
      {'password_hash': hash, 'enrolled': 1},
      where: 'id = ?',
      whereArgs: [studentId],
    );
  }

  Future<bool> isEnrolled(String studentId) async {
    final db = await database;
    final rows = await db.query(
      'students',
      columns: ['enrolled', 'password_hash'],
      where: 'id = ?',
      whereArgs: [studentId],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    final enrolled = (rows.first['enrolled'] as int? ?? 0) == 1;
    final hash = rows.first['password_hash'] as String?;
    return enrolled || (hash != null && hash.isNotEmpty);
  }

  Future<List<Student>> loadStudents() async {
    final db = await database;
    final rows = await db.query('students');
    return rows.map(_studentFromRow).toList();
  }

  Future<List<Student>> loadStudentsByGroup(String group) async {
    final db = await database;
    final rows = await db.query(
      'students',
      where: '"group" = ? AND role = ?',
      whereArgs: [group, 'student'],
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(_studentFromRow).toList();
  }

  Future<List<Student>> loadTeachers() async {
    final db = await database;
    final rows = await db.query(
      'students',
      where: 'role = ? OR role = ?',
      whereArgs: ['teacher', 'admin'],
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(_studentFromRow).toList();
  }

  Future<Student?> findById(String id) async {
    final db = await database;
    final rows = await db.query(
      'students',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _studentFromRow(rows.first);
  }

  Future<Student?> findByLogin(String login) async {
    final db = await database;
    final rows = await db.query(
      'students',
      where: 'login = ? COLLATE NOCASE',
      whereArgs: [login],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _studentFromRow(rows.first);
  }

  Future<List<String>> loadGroups() async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT DISTINCT "group" AS g FROM students '
      'WHERE role = ? AND "group" <> "" ORDER BY g COLLATE NOCASE',
      ['student'],
    );
    return rows.map((r) => r['g'] as String).toList();
  }

  Student _studentFromRow(Map<String, Object?> r) {
    final rawGroups = r['allowed_groups'] as String?;
    final id = r['id'] as String;
    final rawLogin = r['login'] as String?;
    final login = (rawLogin != null && rawLogin.isNotEmpty) ? rawLogin : id;
    return Student(
      id: id,
      name: r['name'] as String,
      group: (r['group'] as String?) ?? '',
      login: login,
      role: UserRoleX.fromCode(r['role'] as String?),
      isPro: (r['is_pro'] as int? ?? 0) == 1,
      allowedGroups:
          rawGroups?.split(',').where((s) => s.isNotEmpty).toList() ?? const [],
      enrolled: (r['enrolled'] as int? ?? 0) == 1,
      enrollTokenHash: r['enroll_token_hash'] as String?,
      enrollExpiresAt: r['enroll_expires_at'] != null
          ? DateTime.tryParse(r['enroll_expires_at'] as String)
          : null,
    );
  }

  // ---------- TICKETS ----------

  Future<void> saveTicket(Ticket t) async {
    final db = await database;
    await db.insert(
      'tickets',
      {
        'id': t.id,
        'title': t.title,
        'questions_json':
            jsonEncode(t.questions.map((q) => q.toJson()).toList()),
        'allowed_groups': jsonEncode(t.allowedGroups),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Ticket>> loadTickets() async {
    final db = await database;
    final rows = await db.query('tickets');
    return rows.map((r) {
      final qs = (jsonDecode(r['questions_json'] as String) as List)
          .map((m) => Question.fromJson(Map<String, dynamic>.from(m as Map)))
          .toList();
      List<String> groups = const [];
      final rawGroups = r['allowed_groups'];
      if (rawGroups is String && rawGroups.isNotEmpty) {
        try {
          groups = List<String>.from(jsonDecode(rawGroups) as List);
        } catch (_) {}
      }
      return Ticket(
        id: r['id'] as String,
        title: r['title'] as String,
        questions: qs,
        allowedGroups: groups,
      );
    }).toList();
  }

  // ---------- RESULTS ----------

  Future<void> saveResult(ExamResult r) async {
    final db = await database;
    await db.insert(
      'results',
      {
        'id': r.id,
        'student_id': r.studentId,
        'ticket_id': r.ticketId,
        'score': r.score,
        'total': r.total,
        'percent': r.percent,
        'passed': r.passed ? 1 : 0,
        'date': r.date.toIso8601String(),
        'answers_json': jsonEncode(r.answers),
        'is_retake_allowed': r.isRetakeAllowed ? 1 : 0,
        'ticket_title': r.ticketTitle,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<ExamResult>> loadResults({String? studentId}) async {
    final db = await database;
    final rows = await db.query(
      'results',
      where: studentId != null ? 'student_id = ?' : null,
      whereArgs: studentId != null ? [studentId] : null,
      orderBy: 'date DESC',
    );
    return rows.map((r) {
      return ExamResult(
        id: r['id'] as String,
        studentId: r['student_id'] as String,
        ticketId: r['ticket_id'] as String,
        score: r['score'] as int? ?? 0,
        total: r['total'] as int? ?? 0,
        percent: r['percent'] as int? ?? 0,
        passed: (r['passed'] as int? ?? 0) == 1,
        date: DateTime.parse(r['date'] as String),
        answers: (jsonDecode(r['answers_json'] as String) as List)
            .map((e) => e as int?)
            .toList(),
        isRetakeAllowed: (r['is_retake_allowed'] as int? ?? 0) == 1,
        ticketTitle: r['ticket_title'] as String?,
      );
    }).toList();
  }

  // ---------- LESSONS ----------

  Future<void> saveLesson(Lesson lesson) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert(
        'lessons',
        {
          'id': lesson.id,
          'group': lesson.group,
          'subject': lesson.subject,
          'lesson_type': lesson.lessonType,
          'pair_count': lesson.pairCount,
          'teacher': lesson.teacher,
          'lesson_date': lesson.date.toIso8601String(),
          'notes': lesson.notes,
          'created_at': lesson.createdAt.toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      await txn.delete('attendance_records',
          where: 'lesson_id = ?', whereArgs: [lesson.id]);

      for (final r in lesson.records) {
        await txn.insert('attendance_records', {
          'lesson_id': lesson.id,
          'student_id': r.studentId,
          'student_name': r.studentName,
          'status': r.status.code,
          'grade': r.grade,
          'note': r.note,
        });
      }
    });
  }

  Future<List<Lesson>> loadLessons({String? group, int? limit}) async {
    final db = await database;
    final rows = await db.query(
      'lessons',
      where: group != null ? '"group" = ?' : null,
      whereArgs: group != null ? [group] : null,
      orderBy: 'lesson_date DESC',
      limit: limit,
    );

    final result = <Lesson>[];
    for (final row in rows) {
      final lessonId = row['id'] as String;
      final recRows = await db.query(
        'attendance_records',
        where: 'lesson_id = ?',
        whereArgs: [lessonId],
        orderBy: 'id ASC',
      );

      final records = recRows
          .map((r) => AttendanceRecord(
                studentId: r['student_id'] as String,
                studentName: r['student_name'] as String,
                status: AttendanceStatus.fromCode(r['status'] as String?),
                grade: r['grade'] as String?,
                note: r['note'] as String?,
              ))
          .toList();

      result.add(Lesson(
        id: lessonId,
        group: row['group'] as String,
        subject: row['subject'] as String,
        lessonType: row['lesson_type'] as String? ?? 'Лекция',
        pairCount: row['pair_count'] as int? ?? 1,
        teacher: row['teacher'] as String?,
        date: DateTime.parse(row['lesson_date'] as String),
        notes: row['notes'] as String?,
        records: records,
        createdAt: DateTime.parse(row['created_at'] as String),
      ));
    }
    return result;
  }

  Future<void> deleteLesson(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('attendance_records',
          where: 'lesson_id = ?', whereArgs: [id]);
      await txn.delete('lessons', where: 'id = ?', whereArgs: [id]);
    });
  }
}
