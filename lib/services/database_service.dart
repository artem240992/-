import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import '../models.dart';

class DatabaseService {
  static final DatabaseService instance = DatabaseService._init();
  DatabaseService._init();

  static Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dir = await getDatabasesPath();
    final path = p.join(dir, 'exam_app.db');

    return openDatabase(
      path,
      version: 5, // ← УВЕЛИЧИЛИ ВЕРСИЮ
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE students (
            id TEXT PRIMARY KEY, name TEXT NOT NULL, "group" TEXT,
            login TEXT, password TEXT, role TEXT
          )
        ''');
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
            percent INTEGER, passed INTEGER, date TEXT, answers_json TEXT
          )
        ''');
        await _createLessonTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE tickets ADD COLUMN allowed_groups TEXT');
        }
        if (oldVersion < 3) {
          await _createLessonTables(db);
        }
        if (oldVersion < 4) {
          await db.execute("ALTER TABLE lessons ADD COLUMN lesson_type TEXT DEFAULT 'Лекция'");
          await db.execute("ALTER TABLE lessons ADD COLUMN pair_count INTEGER DEFAULT 1");
        }
        if (oldVersion < 5) {
          // Добавляем колонку оценок для учеников
          await db.execute("ALTER TABLE attendance_records ADD COLUMN grade TEXT");
        }
      },
    );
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

  // ---------- STUDENTS ----------
  Future<void> upsertStudents(List<Student> students) async {
    final db = await database;
    final batch = db.batch();
    for (final s in students) {
      batch.insert('students', {
        'id': s.id, 'name': s.name, 'group': s.group,
        'login': s.login, 'password': s.password, 'role': s.role,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<List<Student>> loadStudents() async {
    final db = await database;
    final rows = await db.query('students');
    return rows.map((r) => Student(
      id: r['id'] as String, name: r['name'] as String,
      group: (r['group'] as String?) ?? '', login: (r['login'] as String?) ?? '',
      password: (r['password'] as String?) ?? '', role: (r['role'] as String?) ?? 'student',
    )).toList();
  }

  Future<List<Student>> loadStudentsByGroup(String group) async {
    final db = await database;
    final rows = await db.query(
      'students', where: '"group" = ? AND role = ?', whereArgs: [group, 'student'],
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map((r) => Student(
      id: r['id'] as String, name: r['name'] as String,
      group: (r['group'] as String?) ?? '', login: (r['login'] as String?) ?? '',
      password: (r['password'] as String?) ?? '', role: (r['role'] as String?) ?? 'student',
    )).toList();
  }

  /// Загружает только преподавателей (role = 'teacher') и администраторов.
  Future<List<Student>> loadTeachers() async {
    final db = await database;
    final rows = await db.query(
      'students',
      where: 'role = ? OR role = ?',
      whereArgs: ['teacher', 'admin'],
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map((r) => Student(
      id: r['id'] as String,
      name: r['name'] as String,
      group: (r['group'] as String?) ?? '',
      login: (r['login'] as String?) ?? '',
      password: (r['password'] as String?) ?? '',
      role: (r['role'] as String?) ?? 'student',
    )).toList();
  }

  Future<List<String>> loadGroups() async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT DISTINCT "group" AS g FROM students '
          'WHERE role = ? AND "group" <> "" ORDER BY g COLLATE NOCASE', ['student'],
    );
    return rows.map((r) => r['g'] as String).toList();
  }

  // ---------- TICKETS ----------
  Future<void> saveTicket(Ticket t) async {
    final db = await database;
    await db.insert('tickets', {
      'id': t.id, 'title': t.title,
      'questions_json': jsonEncode(t.questions.map((q) => {
        'text': q.text, 'options': q.options, 'correct': q.correct, 'hint': q.hint,
      }).toList()),
      'allowed_groups': jsonEncode(t.allowedGroups),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Ticket>> loadTickets() async {
    final db = await database;
    final rows = await db.query('tickets');
    return rows.map((r) {
      final qs = (jsonDecode(r['questions_json'] as String) as List)
          .map((m) => Question(
        text: m['text'], options: List<String>.from(m['options']),
        correct: m['correct'], hint: m['hint'],
      )).toList();
      List<String> groups = const [];
      final rawGroups = r['allowed_groups'];
      if (rawGroups is String && rawGroups.isNotEmpty) {
        try { groups = List<String>.from(jsonDecode(rawGroups) as List); } catch (_) {}
      }
      return Ticket(
        id: r['id'] as String, title: r['title'] as String,
        questions: qs, allowedGroups: groups,
      );
    }).toList();
  }

  // ---------- LESSONS ----------
  Future<void> saveLesson(Lesson lesson) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('lessons', {
        'id': lesson.id, 'group': lesson.group, 'subject': lesson.subject,
        'lesson_type': lesson.lessonType, 'pair_count': lesson.pairCount,
        'teacher': lesson.teacher, 'lesson_date': lesson.date.toIso8601String(),
        'notes': lesson.notes, 'created_at': lesson.createdAt.toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);

      await txn.delete('attendance_records',
          where: 'lesson_id = ?', whereArgs: [lesson.id]);

      for (final r in lesson.records) {
        await txn.insert('attendance_records', {
          'lesson_id': lesson.id, 'student_id': r.studentId,
          'student_name': r.studentName, 'status': r.status.code,
          'grade': r.grade, 'note': r.note,
        });
      }
    });
  }

  Future<List<Lesson>> loadLessons({String? group, int? limit}) async {
    final db = await database;
    final rows = await db.query('lessons',
        where: group != null ? '"group" = ?' : null,
        whereArgs: group != null ? [group] : null,
        orderBy: 'lesson_date DESC', limit: limit);

    final result = <Lesson>[];
    for (final row in rows) {
      final lessonId = row['id'] as String;
      final recRows = await db.query('attendance_records',
          where: 'lesson_id = ?', whereArgs: [lessonId], orderBy: 'id ASC');

      final records = recRows.map((r) => AttendanceRecord(
        studentId: r['student_id'] as String,
        studentName: r['student_name'] as String,
        status: AttendanceStatus.fromCode(r['status'] as String?),
        grade: r['grade'] as String?,
        note: r['note'] as String?,
      )).toList();

      result.add(Lesson(
        id: lessonId, group: row['group'] as String, subject: row['subject'] as String,
        lessonType: row['lesson_type'] as String? ?? 'Лекция',
        pairCount: row['pair_count'] as int? ?? 1, teacher: row['teacher'] as String?,
        date: DateTime.parse(row['lesson_date'] as String), notes: row['notes'] as String?,
        records: records, createdAt: DateTime.parse(row['created_at'] as String),
      ));
    }
    return result;
  }

  Future<void> deleteLesson(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('attendance_records', where: 'lesson_id = ?', whereArgs: [id]);
      await txn.delete('lessons', where: 'id = ?', whereArgs: [id]);
    });
  }
}