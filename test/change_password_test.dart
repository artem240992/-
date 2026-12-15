import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:exam_app/core/security/password_hasher.dart';
import 'package:exam_app/models.dart';
import 'package:exam_app/services/database_service.dart';
import 'package:exam_app/storage.dart';

/// Тесты смены пароля (AppStorage.changePassword).
///
/// Источник правды — SQLite (DatabaseService). SharedPreferences хранит
/// только сессию и коды доступа, поэтому сброс между тестами делаем
/// через очистку таблиц БД + очистку in-memory кэша в AppStorage.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var counter = 0;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  Future<void> resetStorage() async {
    SharedPreferences.setMockInitialValues({});

    // Чистим SQLite.
    final db = await DatabaseService.instance.database;
    await db.delete('students');
    await db.delete('tickets');
    await db.delete('results');
    await db.delete('lessons');
    await db.delete('attendance_records');

    final s = AppStorage.instance;
    s.currentUser = null;
    s.currentUserNotifier.value = null;
    s.db.students.clear();
    s.db.tickets.clear();
    s.db.results.clear();

    await s.load();
  }

  Future<String> registerStudent({String password = 'pass1234'}) async {
    final login =
        'change_pw_${DateTime.now().microsecondsSinceEpoch}_${counter++}';
    final result = await AppStorage.instance.register(
      name: 'Тестовый Студент',
      group: 'Т-101',
      login: login,
      password: password,
    );
    expect(result, isNull, reason: 'регистрация тестового студента не удалась');
    return login;
  }

  group('changePassword', () {
    test('меняет пароль: старый больше не работает, новый работает', () async {
      await resetStorage();
      final login = await registerStudent();
      final storage = AppStorage.instance;

      final result = await storage.changePassword(
        currentPassword: 'pass1234',
        newPassword: 'newPassword9',
      );
      expect(result, isNull);

      await storage.logout();
      expect(await storage.login(login, 'pass1234'), isNotNull,
          reason: 'старый пароль всё ещё действует');

      await storage.logout();
      expect(await storage.login(login, 'newPassword9'), isNull,
          reason: 'вход с новым паролем не удался');
      expect(storage.currentUser?.login, login);
    });

    test('неверный текущий пароль — ошибка, пароль не меняется', () async {
      await resetStorage();
      final login = await registerStudent();
      final storage = AppStorage.instance;

      final result = await storage.changePassword(
        currentPassword: 'wrongPassword',
        newPassword: 'newPassword9',
      );
      expect(result, 'Текущий пароль неверный');

      await storage.logout();
      expect(await storage.login(login, 'pass1234'), isNull);
    });

    test('новый пароль короче 8 символов — ошибка', () async {
      await resetStorage();
      await registerStudent();
      final storage = AppStorage.instance;

      final result = await storage.changePassword(
        currentPassword: 'pass1234',
        newPassword: 'short',
      );
      expect(result, contains('8 символов'));
    });

    test('без авторизации — ошибка', () async {
      await resetStorage();

      final result = await AppStorage.instance.changePassword(
        currentPassword: 'anything',
        newPassword: 'newPassword9',
      );
      expect(result, 'Пользователь не авторизован');
    });

    test('после смены currentUser остаётся тем же пользователем', () async {
      await resetStorage();
      await registerStudent();
      final storage = AppStorage.instance;
      final userBefore = storage.currentUser;

      final result = await storage.changePassword(
        currentPassword: 'pass1234',
        newPassword: 'newPassword9',
      );
      expect(result, isNull);

      // В новой схеме пароля в модели нет, поэтому currentUser не обязан
      // пересоздаваться — достаточно, что он указывает на того же человека.
      expect(storage.currentUser, isNotNull);
      expect(storage.currentUser!.id, userBefore!.id);
      expect(storage.currentUser!.login, userBefore.login);
    });

    test('в БД хранится PBKDF2-хеш, а не plaintext', () async {
      await resetStorage();
      final login = await registerStudent(password: 'plainOld1');

      final student = await DatabaseService.instance.findByLogin(login);
      expect(student, isNotNull);

      final hash = await DatabaseService.instance.getPasswordHash(student!.id);
      expect(hash, isNotNull);
      expect(hash, isNotEmpty);
      expect(hash, isNot(equals('plainOld1')),
          reason: 'в БД не должно быть plaintext-пароля');
      expect(PasswordHasher.verify('plainOld1', hash!), isTrue);
    });

    test('пользователь без пароля — войти нельзя', () async {
      await resetStorage();

      final id = 'no_pwd_${DateTime.now().microsecondsSinceEpoch}';
      const s = Student(
        id: 'no_pwd',
        login: 'no_pwd_user',
        name: 'Без Пароля',
        group: 'Т-101',
        role: UserRole.student,
      );
      // Сохраняем в SQLite без хеша (пустая строка).
      await DatabaseService.instance.insertStudentRaw(
        id: s.id,
        fullName: s.name,
        passwordHash: '',
        group: s.group,
        login: s.login,
      );
      AppStorage.instance.db.students.add(s);

      final err = await AppStorage.instance.login('no_pwd_user', 'anything');
      expect(err, isNotNull);
      expect(err, contains('не зачислен'));
      // id на будущее — чтобы не было предупреждения о неиспользуемой переменной.
      expect(id, isNotEmpty);
    });

    test('смена переживает перезагрузку хранилища', () async {
      await resetStorage();
      final login = await registerStudent();
      final storage = AppStorage.instance;

      final result = await storage.changePassword(
        currentPassword: 'pass1234',
        newPassword: 'newPassword9',
      );
      expect(result, isNull);

      // Перезагрузка из SQLite (хеш должен сохраниться).
      await storage.load();
      await storage.logout();

      expect(await storage.login(login, 'pass1234'), isNotNull,
          reason: 'старый пароль вернулся после перезагрузки');
      await storage.logout();
      expect(await storage.login(login, 'newPassword9'), isNull);
    });
  });
}
