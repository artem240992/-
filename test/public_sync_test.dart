import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:exam_app/storage.dart';
import 'package:exam_app/services/public_sync_service.dart';

import 'fakes/fake_yandex_disk.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // В тестах нет платформенного sqflite — подключаем ffi-драйвер,
  // иначе DatabaseService падает на первом же обращении к базе.
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late FakeYandexDisk disk;

  /// Прогоняет синхронизацию с подменённым сетевым клиентом:
  /// все http.get внутри PublicSyncService уходят в мок.
  Future<SyncStats> runSync() => http.runWithClient(
        () => PublicSyncService.syncFromPublicUrl(FakeYandexDisk.publicKey),
        () => disk.client(),
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final storage = AppStorage.instance;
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
            'correct': 1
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
            'correct': 9
          },
        ],
      });
      disk.addJson('/ticket_ok.json', {
        'title': 'Целый',
        'questions': [
          {
            'text': '?',
            'options': ['a', 'b'],
            'correct': 1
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
            'correct': 1
          },
        ],
      });

      final stats = await runSync();

      expect(stats.tickets, 1);
    });
  });

  group('Студенты', () {
    test('список студентов импортируется, plaintext хэшируется', () async {
      final storage = AppStorage.instance;
      disk.addStudentsList([
        {'login': 'petrov', 'name': 'Петров П.', 'group': 'ИС-21'},
        {
          'login': 'sidorov',
          'name': 'Сидоров С.',
          'group': 'ИС-21',
          'password': 'qwerty',
        },
      ]);

      final stats = await runSync();

      expect(stats.students, 2);
      final petrov = storage.db.students.firstWhere((s) => s.login == 'petrov');
      expect(petrov.password, isEmpty, reason: 'выданный логин без пароля');
      final sidorov =
          storage.db.students.firstWhere((s) => s.login == 'sidorov');
      expect(PasswordHasher.verify('qwerty', sidorov.password), isTrue);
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
  });

  group('Результаты', () {
    test('результат привязывается к существующим студенту и билету', () async {
      final storage = AppStorage.instance;

      final t = await storage.createTicket('Билет 5');
      await storage.addStudent(
          name: 'Иванов И.',
          group: 'ИС-21',
          login: 'ivanov',
          password: 'pass1234');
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
