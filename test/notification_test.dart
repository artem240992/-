import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite/sqflite.dart' as sqflite;

import 'package:exam_app/models.dart';
import 'package:exam_app/services/database_service.dart';
import 'package:exam_app/storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Заглушка для канала локальных уведомлений
  const MethodChannel channel =
      MethodChannel('dexterous.com/flutter/local_notifications');

  setUpAll(() {
    // SQLite через FFI: тесты идут на VM, без FFI sqflite не работает.
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfi;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      return null;
    });
  });

  setUp(() async {
    // in-memory БД — каждый тест на «чистом листе».
    sqflite.databaseFactory = databaseFactoryFfiNoIsolate;
    await sqflite.openDatabase(
      inMemoryDatabasePath,
      options: sqflite.OpenDatabaseOptions(
        version: 6,
        onCreate: (db, v) async {
          await db.execute('''
            CREATE TABLE students (
              id TEXT PRIMARY KEY, name TEXT NOT NULL, "group" TEXT,
              login TEXT, role TEXT, password_hash TEXT,
              is_pro INTEGER DEFAULT 0, allowed_groups TEXT,
              enrolled INTEGER DEFAULT 0,
              enroll_token_hash TEXT, enroll_expires_at TEXT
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
              percent INTEGER, passed INTEGER, date TEXT, answers_json TEXT,
              is_retake_allowed INTEGER DEFAULT 0, ticket_title TEXT
            )
          ''');
          await db.execute('''
            CREATE TABLE lessons (
              id TEXT PRIMARY KEY, "group" TEXT NOT NULL,
              subject TEXT NOT NULL, lesson_type TEXT DEFAULT 'Лекция',
              pair_count INTEGER DEFAULT 1, teacher TEXT,
              lesson_date TEXT NOT NULL, notes TEXT,
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE attendance_records (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              lesson_id TEXT NOT NULL, student_id TEXT NOT NULL,
              student_name TEXT NOT NULL, status TEXT NOT NULL,
              grade TEXT, note TEXT
            )
          ''');
        },
      ),
    );

    SharedPreferences.setMockInitialValues({});
    await AppStorage.instance.load();

    AppStorage.instance.db.students.clear();
    AppStorage.instance.db.tickets.clear();
    AppStorage.instance.db.results.clear();
  });

  test('Логика applySyncResults обновляет флаг пересдачи', () async {
    final student = const Student(
      id: 's1',
      login: 'student',
      name: 'Иванов Иван',
      group: 'ИС-21',
      role: UserRole.student,
    );
    final ticket = const Ticket(id: 't1', title: 'Билет 1', questions: []);

    AppStorage.instance.db.students.add(student);
    AppStorage.instance.db.tickets.add(ticket);

    final incomingResult = ExamResult(
      id: 'res1',
      studentId: 's1',
      ticketId: 't1',
      score: 0,
      total: 1,
      percent: 0,
      passed: false,
      date: DateTime.now(),
      answers: const [],
      isRetakeAllowed: true,
    );

    await AppStorage.instance.applySyncResults([incomingResult]);

    final updatedResult =
        AppStorage.instance.db.results.firstWhere((r) => r.id == 'res1');
    expect(updatedResult.isRetakeAllowed, isTrue);
  });

  test('Пароль студента хешируется PBKDF2 и проверяется', () async {
    // Регистрация через AppStorage.register → PBKDF2-хеш в SQLite.
    final err = await AppStorage.instance.register(
      name: 'Петров Пётр',
      group: 'ИС-22',
      login: 'petrov',
      password: 'Test1234!',
    );
    expect(err, isNull);

    // Выйти и попробовать войти с тем же паролем.
    await AppStorage.instance.logout();
    final loginErr = await AppStorage.instance.login('petrov', 'Test1234!');
    expect(loginErr, isNull);
    expect(AppStorage.instance.currentUser?.login, 'petrov');

    // Неверный пароль — должен отказать.
    await AppStorage.instance.logout();
    final badLogin = await AppStorage.instance.login('petrov', 'wrong');
    expect(badLogin, isNotNull);
  });

  test('Student сериализуется без поля password', () {
    const s = Student(
      id: 's1',
      login: 'student',
      name: 'Иванов Иван',
      group: 'ИС-21',
      role: UserRole.student,
      enrollTokenHash: 'a3f5...',
    );
    final json = s.toJson();

    expect(json.containsKey('password'), isFalse);
    expect(json['role'], 'student'); // enum.code
    expect(json['enrolled'], isFalse);
  });
}
