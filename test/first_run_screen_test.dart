import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:exam_app/core/security/password_hasher.dart';
import 'package:exam_app/models.dart';
import 'package:exam_app/screens/first_run_screen.dart';
import 'package:exam_app/services/database_service.dart';
import 'package:exam_app/storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    DatabaseService.useInMemoryDatabase = true;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});

    final db = await DatabaseService.instance.database;
    await db.delete('students');
    await db.delete('tickets');
    await db.delete('results');
    await db.delete('lessons');
    await db.delete('attendance_records');

    final storage = AppStorage.instance;
    storage.currentUser = null;
    storage.currentUserNotifier.value = null;
    storage.db.students.clear();
    storage.db.tickets.clear();
    storage.db.results.clear();

    await storage.load();
  });

  group('FirstRunScreen', () {
    testWidgets('отображает форму создания первого администратора',
            (tester) async {
          await tester.pumpWidget(const MaterialApp(home: FirstRunScreen()));

          expect(find.text('Первый запуск'), findsOneWidget);
          expect(find.text('Создать администратора'), findsOneWidget);
          // Три поля: логин, пароль, повтор пароля.
          expect(find.byType(TextFormField), findsNWidgets(3));
        });

    testWidgets('валидация: короткий логин и короткий пароль', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: FirstRunScreen()));

      final fields = find.byType(TextFormField);

      // Слишком короткий логин.
      await tester.enterText(fields.at(0), 'ab');
      await tester.enterText(fields.at(1), '12345678');
      await tester.enterText(fields.at(2), '12345678');
      await tester.tap(find.text('Создать администратора'));
      await tester.pump();

      expect(find.text('Минимум 3 символа'), findsOneWidget);

      // Логин ок, но пароль короткий.
      await tester.enterText(fields.at(0), 'admin');
      await tester.enterText(fields.at(1), '123');
      await tester.enterText(fields.at(2), '123');
      await tester.tap(find.text('Создать администратора'));
      await tester.pump();

      expect(find.text('Минимум 8 символов'), findsOneWidget);
    });

    testWidgets('валидация: пароли не совпадают', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: FirstRunScreen()));

      final fields = find.byType(TextFormField);

      await tester.enterText(fields.at(0), 'admin');
      await tester.enterText(fields.at(1), '12345678');
      await tester.enterText(fields.at(2), '87654321');
      await tester.tap(find.text('Создать администратора'));
      await tester.pump();

      expect(find.text('Пароли не совпадают'), findsWidgets);
    });

    testWidgets('успешное создание администратора', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: FirstRunScreen()));

      final fields = find.byType(TextFormField);

      await tester.enterText(fields.at(0), 'admin');
      await tester.enterText(fields.at(1), 'StrongPass1');
      await tester.enterText(fields.at(2), 'StrongPass1');
      await tester.tap(find.text('Создать администратора'));
      await tester.pumpAndSettle();

      // В БД появился администратор.
      final created = await DatabaseService.instance.findByLogin('admin');
      expect(created, isNotNull);
      expect(created!.role, UserRole.admin);
      expect(created.enrolled, isTrue);

      // Пароль хранится как PBKDF2-хеш и проверяется.
      final hash = await DatabaseService.instance.getPasswordHash(created.id);
      expect(hash, isNotNull);
      expect(hash!.startsWith('pbkdf2-sha256\$'), isTrue,
          reason: 'пароль должен быть захэширован PBKDF2');
      expect(PasswordHasher.verify('StrongPass1', hash), isTrue);
      expect(PasswordHasher.verify('wrong', hash), isFalse);

      // Вход через AppStorage работает.
      final err = await AppStorage.instance.login('admin', 'StrongPass1');
      expect(err, isNull);
      expect(AppStorage.instance.currentUser?.login, 'admin');
    });

    testWidgets('повторное создание того же логина — ошибка', (tester) async {
      // Сначала создаём через сервис.
      final err1 = await AppStorage.instance.createAdmin(
        login: 'admin',
        password: 'StrongPass1',
      );
      expect(err1, isNull);

      await tester.pumpWidget(const MaterialApp(home: FirstRunScreen()));

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'admin');
      await tester.enterText(fields.at(1), 'OtherPass2');
      await tester.enterText(fields.at(2), 'OtherPass2');
      await tester.tap(find.text('Создать администратора'));
      await tester.pumpAndSettle();

      expect(
        find.text('Пользователь с таким логином уже существует'),
        findsOneWidget,
      );
    });
  });
}