import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:exam_app/models.dart';
import 'package:exam_app/storage.dart';

/// Тесты смены пароля (AppStorage.changePassword).
///
/// Хранилище — синглтон, поэтому каждый тест начинает с чистого
/// SharedPreferences и повторной загрузки: load() пересоздаёт базу,
/// когда хранилище пустое.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Счётчик для уникальных логинов: объявлен до функции, которая его
  // использует — локальные переменные в Dart читаются только после
  // своего объявления.
  var _counter = 0;

  /// Полный сброс хранилища: пустые prefs + повторная загрузка.
  Future<void> resetStorage() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppStorage.instance;
    s.currentUser = null;
    s.currentUserNotifier.value = null;
    await s.load();
  }

  /// Регистрирует студента с уникальным логином и возвращает его логин.
  Future<String> registerStudent({String password = 'pass1234'}) async {
    final login =
        'change_pw_${DateTime.now().microsecondsSinceEpoch}_${_counter++}';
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
    test('меняет пароль: со старым вход отклоняется, новый работает', () async {
      await resetStorage();
      final login = await registerStudent();
      final storage = AppStorage.instance;

      final result = await storage.changePassword(
        currentPassword: 'pass1234',
        newPassword: 'newPassword9',
      );
      expect(result, isNull);

      final oldLogin = await storage.login(login, 'pass1234');
      expect(oldLogin, isNotNull, reason: 'старый пароль всё ещё действует');
      // login перезаписал currentUser на успешный вход — выходим и входим
      // с новым паролем, чтобы проверить оба сценария чисто.
      await storage.logout();

      final newLogin = await storage.login(login, 'newPassword9');
      expect(newLogin, isNull, reason: 'вход с новым паролем не удался');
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

      // Пароль остался прежним: вход со старым работает.
      await storage.logout();
      final oldLogin = await storage.login(login, 'pass1234');
      expect(oldLogin, isNull);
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

    test('после смены currentUser указывает на обновлённую запись', () async {
      await resetStorage();
      await registerStudent();
      final storage = AppStorage.instance;
      final userBefore = storage.currentUser;

      final result = await storage.changePassword(
        currentPassword: 'pass1234',
        newPassword: 'newPassword9',
      );
      expect(result, isNull);

      final userAfter = storage.currentUser;
      expect(userAfter, isNotNull);
      expect(identical(userBefore, userAfter), isFalse,
          reason: 'currentUser должен быть перевешан на новый объект');
      expect(userAfter!.id, userBefore!.id);
      expect(userAfter.login, userBefore.login);
    });

    test(
        'plaintext-пароль из старой версии: смена работает '
        'и заодно хэширует пароль', () async {
      await resetStorage();
      final storage = AppStorage.instance;

      // Вручную кладём пользователя со старым plaintext-паролем.
      final login = 'legacy_${DateTime.now().microsecondsSinceEpoch}';
      final legacy = Student(
        id: 'legacy_test_id',
        login: login,
        password: 'plainOld1', // не хэш — так хранили старые версии
        name: 'Старый Студент',
        group: 'Т-102',
        role: 'student',
      );
      storage.db.students.add(legacy);
      storage.currentUser = legacy;
      storage.currentUserNotifier.value = legacy;

      final result = await storage.changePassword(
        currentPassword: 'plainOld1',
        newPassword: 'newPassword9',
      );
      expect(result, isNull);

      // Пароль в базе теперь хэш.
      final stored = storage.db.students
          .firstWhere((s) => s.id == 'legacy_test_id')
          .password;
      expect(PasswordHasher.isHashed(stored), isTrue,
          reason: 'plaintext-пароль должен быть захэширован после смены');

      // Старый plaintext больше не входит, новый работает.
      await storage.logout();
      expect(await storage.login(login, 'plainOld1'), isNotNull);
      await storage.logout();
      expect(await storage.login(login, 'newPassword9'), isNull);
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

      // Перезагрузка из тех же SharedPreferences (persist сработал).
      await storage.load();
      await storage.logout();
      expect(await storage.login(login, 'pass1234'), isNotNull,
          reason:
              'старый пароль вернулся после перезагрузки — persist не прошёл');
      await storage.logout();
      expect(await storage.login(login, 'newPassword9'), isNull);
    });
  });
}
