import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:exam_app/core/security/password_hasher.dart';
import 'package:exam_app/models.dart';
import 'package:exam_app/services/database_service.dart';
import 'package:exam_app/services/public_sync_service.dart';
import 'package:exam_app/storage.dart';

import 'fakes/fake_yandex_disk.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late FakeYandexDisk disk;

  Future<SyncStats> runSync() => http.runWithClient(
        () => PublicSyncService.syncFromPublicUrl(FakeYandexDisk.publicKey),
        () => disk.client(),
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});

    // Чистим SQLite — иначе данные из прошлого теста попадут в текущий
    // (AppStorage.load() читает именно из БД).
    final db = await DatabaseService.instance.database;
    await db.delete('students');
    await db.delete('tickets');
    await db.delete('results');
    await db.delete('lessons');
    await db.delete('attendance_records');

    final storage = AppStorage.instance;
    storage.currentUser = null;
    storage.currentUserNotifier.value = null;

    await storage.load();
    await storage.logout();
    disk = FakeYandexDisk();
  });

  group('Билеты', () {
    test('валидный билет попадает в базу и в статистику', () async {
      final storage = AppStorage.instance;
      disk.addJson('/ticket_1.json', {
        'title': 'Билет 1',
        'questions': [
          {
            'text': '2+2?',
            'options': ['3', '4'],
            'correct': 1,
          },
        ],
      });

      final stats = await runSync();

      expect(stats.tickets, 1);
      expect(storage.db.tickets.any((t) => t.title == 'Билет 1'), isTrue);
    });

    test('битый билет пропускается, синхронизация не падает', () async {
      final storage = AppStorage.instance;
      disk.addJson('/ticket_bad.json', {
        'title': 'Битый',
        'questions': [
          {
            'text': '?',
            'options': ['a', 'b'],
            'correct': 9,
          },
        ],
      });
      disk.addJson('/ticket_ok.json', {
        'title': 'Целый',
        'questions': [
          {
            'text': '?',
            'options': ['a', 'b'],
            'correct': 1,
          },
        ],
      });

      final stats = await runSync();

      expect(stats.tickets, 1);
      expect(storage.db.tickets.any((t) => t.title == 'Целый'), isTrue);
      expect(storage.db.tickets.any((t) => t.title == 'Битый'), isFalse);
    });

    test('файл с битым JSON не валит всю синхронизацию', () async {
      disk.addFile('/broken.json', '{ не json');
      disk.addJson('/ticket_ok.json', {
        'title': 'Целый',
        'questions': [
          {
            'text': '?',
            'options': ['a', 'b'],
            'correct': 1,
          },
        ],
      });

      final stats = await runSync();

      expect(stats.tickets, 1);
    });
  });

  group('Студенты', () {
    // В новой схеме (вариант А) 1С не присылает пароли — она присылает
    // одноразовый enroll_token_hash. Пароль задаёт сам студент при
    // первом зачислении, и он живёт только в локальной БД как PBKDF2-хеш.
    // Поэтому прежний тест «plaintext хэшируется» больше не имеет смысла:
    // sync вообще не занимается паролями.
    test('список студентов импортируется (старый формат с login)', () async {
      final storage = AppStorage.instance;
      disk.addStudentsList([
        {'login': 'petrov', 'name': 'Петров П.', 'group': 'ИС-21'},
        {'login': 'sidorov', 'name': 'Сидоров С.', 'group': 'ИС-21'},
      ]);

      final stats = await runSync();

      expect(stats.students, 2);
      expect(storage.db.students.any((s) => s.login == 'petrov'), isTrue);
      expect(storage.db.students.any((s) => s.login == 'sidorov'), isTrue);

      // Пароль не установлен — студент ещё не зачислялся.
      final sidorov =
          storage.db.students.firstWhere((s) => s.login == 'sidorov');
      final hash = await DatabaseService.instance.getPasswordHash(sidorov.id);
      expect(hash, anyOf(isNull, isEmpty),
          reason: 'sync не должен устанавливать пароль');
    });

    test('битый студент в списке пропускается, остальные доходят', () async {
      final storage = AppStorage.instance;
      disk.addStudentsList([
        {'name': 'Без логина', 'group': 'ИС-21'},
        {'login': 'petrov', 'name': 'Петров П.', 'group': 'ИС-21'},
      ]);

      final stats = await runSync();

      expect(stats.students, 1);
      expect(storage.db.students.any((s) => s.login == 'petrov'), isTrue);
    });

    // === НОВЫЙ ФОРМАТ (вариант А с одноразовым токеном из 1С) ===

    test('новый формат с enroll_token_hash импортируется', () async {
      final storage = AppStorage.instance;
      disk.addStudentsList([
        {
          'id': 'S-001',
          'full_name': 'Петров П.',
          'group': 'ИС-21',
          'enroll_token_hash': 'a' * 64,
          'enroll_expires_at': '2027-01-01T00:00:00',
        },
      ]);

      final stats = await runSync();

      expect(stats.students, 1);

      final petrov = storage.db.students.firstWhere((s) => s.id == 'S-001');
      expect(petrov.name, 'Петров П.');
      expect(petrov.group, 'ИС-21');
      expect(petrov.enrollTokenHash, 'a' * 64);
      expect(petrov.enrollExpiresAt, isNotNull);
      expect(petrov.enrollExpiresAt!.year, 2027);

      // Пароль не задан — студент ещё не зачислен.
      expect(petrov.enrolled, isFalse);
      final hash = await DatabaseService.instance.getPasswordHash(petrov.id);
      expect(hash, anyOf(isNull, isEmpty),
          reason: 'sync не должен устанавливать пароль');
    });

    test('смешанный формат: старый и новый в одном файле', () async {
      final storage = AppStorage.instance;
      disk.addStudentsList([
        // старый формат
        {'login': 'ivanov', 'name': 'Иванов И.', 'group': 'ИС-21'},
        // новый формат
        {
          'id': 'S-002',
          'full_name': 'Сидоров С.',
          'group': 'ИС-21',
          'enroll_token_hash': 'b' * 64,
          'enroll_expires_at': '2027-01-01T00:00:00',
        },
        // битый (нет id) — должен пропуститься
        {
          'full_name': 'Без ID',
          'group': 'ИС-21',
          'enroll_token_hash': 'c' * 64,
        },
      ]);

      final stats = await runSync();

      expect(stats.students, 2, reason: 'старый + новый, битый пропускается');

      final ivanov = storage.db.students.firstWhere((s) => s.login == 'ivanov');
      expect(ivanov.enrollTokenHash, isNull,
          reason: 'у старого формата токена нет');

      final sidorov = storage.db.students.firstWhere((s) => s.id == 'S-002');
      expect(sidorov.enrollTokenHash, 'b' * 64);
    });

    test('повторный sync обновляет enroll_token_hash, но не затирает пароль',
        () async {
      final storage = AppStorage.instance;

      // 1. Первая синхронизация — студент получил токен A.
      disk.addStudentsList([
        {
          'id': 'S-003',
          'full_name': 'Кузнецов К.',
          'group': 'ИС-21',
          'enroll_token_hash': 'a' * 64,
          'enroll_expires_at': '2027-01-01T00:00:00',
        },
      ]);
      await runSync();

      // 2. Студент зачислился — в БД появился password_hash.
      final created = storage.db.students.firstWhere((s) => s.id == 'S-003');
      await DatabaseService.instance
          .updatePasswordHash(created.id, PasswordHasher.hash('myPassword9'));

      // 3. 1С перевыпустила токен (например, студент не успел зачислиться
      //    или потерял бумажку) — синхронизация с новым токеном B.
      disk = FakeYandexDisk();
      disk.addStudentsList([
        {
          'id': 'S-003',
          'full_name': 'Кузнецов К.',
          'group': 'ИС-21',
          'enroll_token_hash': 'b' * 64,
          'enroll_expires_at': '2027-06-01T00:00:00',
        },
      ]);
      await runSync();

      final updated = storage.db.students.firstWhere((s) => s.id == 'S-003');
      expect(updated.enrollTokenHash, 'b' * 64,
          reason: 'новый токен должен заменить старый');

      // Пароль (если он уже был установлен) должен сохраниться.
      final hash = await DatabaseService.instance.getPasswordHash(updated.id);
      expect(hash, isNotNull);
      expect(PasswordHasher.verify('myPassword9', hash!), isTrue,
          reason: 'повторный sync не должен затирать пароль');
    });
  });

  group('Результаты', () {
    test('результат привязывается к существующим студенту и билету', () async {
      final storage = AppStorage.instance;

      final t = await storage.createTicket('Билет 5');
      await storage.addStudent(
        name: 'Иванов И.',
        group: 'ИС-21',
        login: 'ivanov',
        password: 'pass1234', // 8 символов — минимум по новой схеме
      );
      final student =
          storage.db.students.firstWhere((s) => s.login == 'ivanov');

      disk.addResultFile(
        student: {'login': 'ivanov', 'name': 'Иванов И.'},
        ticket: {'id': t.id, 'title': t.title},
        result: {'score': 8, 'total': 10, 'date': '2026-01-15T10:00:00'},
      );

      final stats = await runSync();

      expect(stats.results, 1);
      expect(storage.db.results, hasLength(1));
      final r = storage.db.results.first;
      expect(r.studentId, student.id);
      expect(r.ticketId, t.id);
      expect(r.percent, 80);
      expect(r.passed, isTrue);
    });

    test('результат неизвестного студента не записывается', () async {
      final storage = AppStorage.instance;
      disk.addResultFile(
        student: {'login': 'nobody', 'name': 'Никто'},
        ticket: {'id': 't_unknown'},
        result: {'score': 5, 'total': 10, 'date': '2026-01-15T10:00:00'},
      );

      await runSync();

      expect(storage.db.results, isEmpty,
          reason: 'нельзя привязать результат к несуществующему студенту');
    });
  });

  group('Коды', () {
    test('.ecod из публичной папки попадает в список кодов', () async {
      final storage = AppStorage.instance;
      disk.addTeacherCode(TeacherCode(
        code: 'TCH-AAAA-BBBB',
        createdAt: DateTime.now(),
      ));

      final stats = await runSync();

      expect(stats.codes, 1);
      expect(
          storage.teacherCodes.any((c) => c.code == 'TCH-AAAA-BBBB'), isTrue);
    });

    test('.acod: отзыв с Диска распространяется на локальный код', () async {
      final storage = AppStorage.instance;
      final local = await storage.generateAccessCode();
      expect(storage.isAccessCodeValid(local, 'url'), isTrue);

      disk.addAccessCode(AccessCode(
        code: local,
        createdAt: DateTime.now(),
        revoked: true,
      ));

      await runSync();

      expect(storage.isAccessCodeValid(local, 'url'), isFalse,
          reason: 'отзыв с Диска должен дезактивировать локальный код');
    });

    test('неизвестный формат игнорируется без ошибок', () async {
      disk.addJson('/other.json', {'foo': 'bar'});

      final stats = await runSync();

      expect(stats.tickets, 0);
      expect(stats.students, 0);
    });
  });
}
