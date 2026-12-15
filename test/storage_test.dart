import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:exam_app/core/security/password_hasher.dart';
import 'package:exam_app/models.dart';
import 'package:exam_app/services/database_service.dart';
import 'package:exam_app/storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});

    // Чистим SQLite — иначе данные из прошлого теста попадут в текущий.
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
  });

  // ============================================================================
  // СОХРАНЕНИЕ ПАРОЛЕЙ ПРИ СИНХРОНИЗАЦИИ
  // ============================================================================

  group('Сохранение паролей при синхронизации', () {
    test('applySyncStudents не затирает password_hash', () async {
      final storage = AppStorage.instance;

      // 1. Студент зарегистрировался — в SQLite есть PBKDF2-хеш.
      await storage.register(
        name: 'Иванов И.',
        group: 'ИС-21',
        login: 'ivanov',
        password: 'pass1234',
      );
      final studentId = storage.currentUser!.id;

      final hashBefore =
          await DatabaseService.instance.getPasswordHash(studentId);
      expect(hashBefore, isNotNull);
      expect(hashBefore, isNotEmpty);
      expect(PasswordHasher.verify('pass1234', hashBefore!), isTrue);
      await storage.logout();

      // 2. Sync приходит с тем же студентом. Student больше не содержит
      //    поля password — пароль в модели отсутствует.
      await storage.applySyncStudents([
        Student(
          id: studentId,
          login: 'ivanov',
          name: 'Иванов И. (из 1С)',
          group: 'ИС-21',
          role: UserRole.student,
        ),
      ]);

      // 3. Пароль не затирается — студент всё ещё может войти.
      final hashAfter =
          await DatabaseService.instance.getPasswordHash(studentId);
      expect(hashAfter, equals(hashBefore),
          reason: 'upsertStudents должен использовать ON CONFLICT DO UPDATE');
      expect(await storage.login('ivanov', 'pass1234'), isNull);
    });
  });

  // ============================================================================
  // РЕГИСТРАЦИЯ
  // ============================================================================

  group('Регистрация', () {
    test('регистрация на занятый логин — ошибка (без «захвата»)', () async {
      final storage = AppStorage.instance;

      // Первый студент занимает логин.
      await storage.register(
        name: 'Петров Пётр',
        group: 'ИС-21',
        login: 'petrov',
        password: 'pass1234',
      );
      await storage.logout();

      // Второй пытается занять тот же логин — отказ.
      final err = await storage.register(
        name: 'Сидоров С.',
        group: 'ИС-22',
        login: 'petrov',
        password: 'otherPass9',
      );
      expect(err, isNotNull);
      expect(err, contains('занят'));

      // Оригинальный пароль работает, чужой — нет.
      expect(await storage.login('petrov', 'pass1234'), isNull);
      await storage.logout();
      expect(await storage.login('petrov', 'otherPass9'), isNotNull);
    });

    test('регистрация на свободный логин — успех', () async {
      final storage = AppStorage.instance;

      final err = await storage.register(
        name: 'Иванов И.',
        group: 'ИС-21',
        login: 'ivanov',
        password: 'pass1234',
      );
      expect(err, isNull);
      expect(storage.currentUser?.login, equals('ivanov'));
    });

    test('короткий пароль (< 8 символов) отклоняется', () async {
      final storage = AppStorage.instance;

      final err = await storage.register(
        name: 'x',
        group: 'x',
        login: 'short',
        password: 'abc',
      );
      expect(err, isNotNull);
      expect(err, contains('8'));
    });
  });

  // ============================================================================
  // УЧЁТКИ
  // ============================================================================

  group('Учётки', () {
    test('addStudent: успех, дубликат, короткий пароль', () async {
      final storage = AppStorage.instance;

      expect(
        await storage.addStudent(
          name: 'Иванов И.',
          group: 'ИС-21',
          login: 'ivanov',
          password: 'pass1234',
        ),
        isNull,
      );

      expect(
        await storage.addStudent(
          name: 'Дубль',
          group: 'ИС-21',
          login: 'IVANOV',
          password: 'pass1234',
        ),
        isNotNull,
        reason: 'дубликат без учёта регистра',
      );

      expect(
        await storage.addStudent(
          name: 'x',
          group: 'x',
          login: 'abc',
          password: '12',
        ),
        isNotNull,
      );
    });

    test('login: неверный пароль, верный, выход', () async {
      final storage = AppStorage.instance;

      await storage.addStudent(
        name: 'Иванов И.',
        group: 'ИС-21',
        login: 'ivanov',
        password: 'pass1234',
      );

      expect(await storage.login('ivanov', 'wrongpass'), isNotNull);
      expect(await storage.login('IVANOV', 'pass1234'), isNull);
      expect(storage.currentUser?.login, equals('ivanov'));

      await storage.logout();
      expect(storage.currentUser, isNull);
    });

    test('activatePro включает премиум', () async {
      final storage = AppStorage.instance;

      await storage.register(
        name: 'Иванов И.',
        group: 'ИС-21',
        login: 'ivanov',
        password: 'pass1234',
      );
      final id = storage.currentUser!.id;

      await storage.activatePro(id);

      expect(storage.db.students.firstWhere((s) => s.id == id).isPro, isTrue);
      expect(storage.currentUser!.isPro, isTrue);
    });

    test('deleteStudent удаляет и его результаты', () async {
      final storage = AppStorage.instance;

      await storage.register(
        name: 'Иванов И.',
        group: 'ИС-21',
        login: 'ivanov',
        password: 'pass1234',
      );
      final id = storage.currentUser!.id;

      await storage.addResult(ExamResult(
        id: 'r1',
        studentId: id,
        ticketId: 't1',
        score: 5,
        total: 10,
        percent: 50,
        passed: false,
        date: DateTime.now(),
        answers: const [],
      ));

      await storage.deleteStudent(id);

      expect(storage.db.students.any((s) => s.id == id), isFalse);
      expect(storage.resultsFor(id), isEmpty);
    });
  });

  // ============================================================================
  // РЕЗУЛЬТАТЫ
  // ============================================================================

  group('Результаты', () {
    test('bestResultsFor оставляет лучшую попытку по билету', () async {
      final storage = AppStorage.instance;

      await storage.addResult(ExamResult(
        id: 'r1',
        studentId: 's1',
        ticketId: 't1',
        score: 4,
        total: 10,
        percent: 40,
        passed: false,
        date: DateTime.now(),
        answers: const [],
      ));
      await storage.addResult(ExamResult(
        id: 'r2',
        studentId: 's1',
        ticketId: 't1',
        score: 8,
        total: 10,
        percent: 80,
        passed: true,
        date: DateTime.now(),
        answers: const [],
      ));
      await storage.addResult(ExamResult(
        id: 'r3',
        studentId: 's1',
        ticketId: 't2',
        score: 1,
        total: 10,
        percent: 10,
        passed: false,
        date: DateTime.now(),
        answers: const [],
      ));

      final best = storage.bestResultsFor('s1');
      expect(best['t1']!.percent, equals(80));
      expect(best['t2']!.percent, equals(10));
      expect(storage.resultsFor('s1').length, equals(3));
    });
  });

  // ============================================================================
  // БИЛЕТЫ
  // ============================================================================

  group('Билеты', () {
    test('create/update/delete', () async {
      final storage = AppStorage.instance;

      final t = await storage.createTicket('Новый билет');
      expect(storage.ticketById(t.id), isNotNull);

      final updated = Ticket(
        id: t.id,
        title: 'Обновлённый',
        questions: [
          const Question(text: '1+1?', options: ['1', '2'], correct: 1),
        ],
      );
      await storage.updateTicket(updated);
      expect(storage.ticketById(t.id)!.title, equals('Обновлённый'));
      expect(storage.ticketById(t.id)!.questions, hasLength(1));

      await storage.deleteTicket(t.id);
      expect(storage.ticketById(t.id), isNull);
    });
  });

  // ============================================================================
  // КОДЫ ПРЕПОДАВАТЕЛЕЙ
  // ============================================================================

  group('Коды преподавателей', () {
    test('генерация, валидация, расходование', () async {
      final storage = AppStorage.instance;

      final code = await storage.generateTeacherCode();
      expect(code, startsWith('TCH-'));
      expect(storage.isTeacherCodeValid(code), isTrue);

      expect(await storage.consumeTeacherCode(code, 'teacher1'), isTrue);
      expect(storage.isTeacherCodeValid(code), isFalse);
      expect(await storage.consumeTeacherCode(code, 'other'), isFalse,
          reason: 'повторное использование запрещено');
    });

    test('ввод в любом регистре и с пробелами принимается', () async {
      final storage = AppStorage.instance;

      final code = await storage.generateTeacherCode();
      expect(await storage.consumeTeacherCode(' ${code.toLowerCase()} ', 't1'),
          isTrue);
    });

    test('удаление: неиспользованный убирается, использованный остаётся',
        () async {
      final storage = AppStorage.instance;

      final used = await storage.generateTeacherCode();
      await storage.consumeTeacherCode(used, 't1');

      final fresh = await storage.generateTeacherCode();

      await storage.deleteTeacherCode(fresh);
      expect(storage.teacherCodes.any((c) => c.code == fresh), isFalse,
          reason: 'неиспользованный удаляется');
      expect(storage.teacherCodes.any((c) => c.code == used), isTrue,
          reason: 'использованный остаётся как история');
    });

    test('mergeRemote: новый добавляется, used переводит локальный', () async {
      final storage = AppStorage.instance;

      final remote = TeacherCode(
        code: 'TCH-AAAA-BBBB',
        createdAt: DateTime.now(),
      );
      await storage.mergeRemoteTeacherCode(remote);
      expect(storage.teacherCodes.any((c) => c.code == remote.code), isTrue);

      final usedRemote = TeacherCode(
        code: 'TCH-AAAA-BBBB',
        used: true,
        usedBy: 't1',
        createdAt: remote.createdAt,
      );
      await storage.mergeRemoteTeacherCode(usedRemote);
      expect(storage.teacherCodes.firstWhere((c) => c.code == remote.code).used,
          isTrue);
    });

    test('mergeRemote: локально использованный не «оживает»', () async {
      final storage = AppStorage.instance;

      final code = await storage.generateTeacherCode();
      await storage.consumeTeacherCode(code, 't1');

      await storage.mergeRemoteTeacherCode(TeacherCode(
        code: code,
        used: false,
        createdAt: DateTime.now(),
      ));

      expect(
          storage.teacherCodes.firstWhere((c) => c.code == code).used, isTrue,
          reason: 'израсходованный код не должен вернуться в свободные');
    });

    test('коды переживают перезагрузку приложения', () async {
      final storage = AppStorage.instance;

      final code = await storage.generateTeacherCode();
      await storage.load(); // повторная загрузка
      expect(storage.isTeacherCodeValid(code), isTrue);
    });
  });

  // ============================================================================
  // КОДЫ ДОСТУПА
  // ============================================================================

  group('Коды доступа к ссылке', () {
    test('генерация и валидация по ссылке', () async {
      final storage = AppStorage.instance;

      final bound =
          await storage.generateAccessCode(url: 'https://disk.yandex.ru/d/abc');
      expect(bound, startsWith('ACC-'));
      expect(storage.isAccessCodeValid(bound, 'https://disk.yandex.ru/d/abc'),
          isTrue);
      expect(storage.isAccessCodeValid(bound, 'https://disk.yandex.ru/d/other'),
          isFalse);

      final free = await storage.generateAccessCode();
      expect(storage.isAccessCodeValid(free, 'любая-ссылка'), isTrue);
    });

    test('просроченный код недействителен', () async {
      final storage = AppStorage.instance;

      await storage.generateAccessCode(validity: const Duration(hours: -1));
      final expired = storage.accessCodes.last;
      expect(expired.isExpired, isTrue);
      expect(storage.isAccessCodeValid(expired.code, 'ссылка'), isFalse,
          reason: 'просроченный код не должен проходить проверку');
    });

    test('отзыв: локально сразу, отзывом с Диска, без «оживления»', () async {
      final storage = AppStorage.instance;

      final code = await storage.generateAccessCode();
      await storage.revokeAccessCode(code);
      expect(storage.isAccessCodeValid(code, 'ссылка'), isFalse);

      // Удалённая версия без отзыва не должна оживить локальный код.
      await storage.mergeRemoteAccessCode(AccessCode(
        code: code,
        createdAt: DateTime.now(),
        revoked: false,
      ));
      expect(storage.accessCodes.firstWhere((a) => a.code == code).revoked,
          isTrue);
    });

    test('mergeRemote: отзыв с другого устройства распространяется', () async {
      final storage = AppStorage.instance;

      await storage.generateAccessCode();
      final code = storage.accessCodes.last.code;

      await storage.mergeRemoteAccessCode(AccessCode(
        code: code,
        createdAt: DateTime.now(),
        revoked: true,
      ));
      expect(storage.isAccessCodeValid(code, 'ссылка'), isFalse);
    });
  });

  // ============================================================================
  // ШИФРОВАНИЕ КОДОВ
  // ============================================================================

  group('Шифрование кодов', () {
    test('encodeCode/decodeCode — обратимая пара', () {
      const source = 'Тестовая строка 123 with spaces';
      expect(
          AppStorage.decodeCode(AppStorage.encodeCode(source)), equals(source));
    });

    test('decodeCode мусора возвращает пустую строку', () {
      expect(AppStorage.decodeCode('!!!не base64!!!'), isEmpty);
    });
  });
}
