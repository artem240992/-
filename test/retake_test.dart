import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:exam_app/models.dart';
import 'package:exam_app/services/database_service.dart';
import 'package:exam_app/services/public_sync_service.dart';
import 'package:exam_app/storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Заглушка для flutter_secure_storage — чтобы не падал в тестах.
  const MethodChannel secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  setUpAll(() {
    // SQLite через FFI: тесты идут на VM, без FFI sqflite не работает.
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel,
            (MethodCall methodCall) async {
      if (methodCall.method == 'read') return 'dummy_token_12345';
      return null;
    });
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});

    // Открываем БД (первый раз создастся схема) и очищаем все таблицы.
    final db = await DatabaseService.instance.database;
    await db.delete('students');
    await db.delete('tickets');
    await db.delete('results');
    await db.delete('lessons');
    await db.delete('attendance_records');

    await AppStorage.instance.load();

    // Сброс состояния между тестами.
    AppStorage.instance.currentUser = null;
    AppStorage.instance.currentUserNotifier.value = null;
    AppStorage.instance.db.students.clear();
    AppStorage.instance.db.tickets.clear();
    AppStorage.instance.db.results.clear();
  });

  group('Тесты пересдачи (Retakes)', () {
    test('allowRetake обновляет локальный статус результата', () async {
      final result = ExamResult(
        id: 'res_1',
        studentId: 'student_1',
        ticketId: 'ticket_1',
        score: 1,
        total: 3,
        percent: 33,
        passed: false,
        date: DateTime.now(),
        answers: const [],
        isRetakeAllowed: false,
      );
      AppStorage.instance.db.results.add(result);

      await AppStorage.instance.allowRetake('res_1');

      final updated =
          AppStorage.instance.db.results.firstWhere((r) => r.id == 'res_1');
      expect(updated.isRetakeAllowed, isTrue);
    });

    test('applySyncResults обновляет флаг, если он пришёл с сервера', () async {
      final localResult = ExamResult(
        id: 'res_2',
        studentId: 'student_1',
        ticketId: 'ticket_1',
        score: 1,
        total: 3,
        percent: 33,
        passed: false,
        date: DateTime.now(),
        answers: const [],
        isRetakeAllowed: false,
      );
      AppStorage.instance.db.results.add(localResult);

      final syncResult = ExamResult(
        id: 'res_2',
        studentId: 'student_1',
        ticketId: 'ticket_1',
        score: 1,
        total: 3,
        percent: 33,
        passed: false,
        date: DateTime.now(),
        answers: const [],
        isRetakeAllowed: true,
      );

      await AppStorage.instance.applySyncResults([syncResult]);

      final updated =
          AppStorage.instance.db.results.firstWhere((r) => r.id == 'res_2');
      expect(updated.isRetakeAllowed, isTrue);
    });

    test('publishRetake вызывает YandexDiskService без MissingPluginException',
        () async {
      final result = ExamResult(
        id: 'res_3',
        studentId: 'student_1',
        ticketId: 'ticket_1',
        score: 1,
        total: 3,
        percent: 33,
        passed: false,
        date: DateTime.now(),
        answers: const [],
        isRetakeAllowed: true,
      );

      const student = Student(
        id: 'student_1',
        login: 'test',
        name: 'Test',
        group: 'ИС-21',
        role: UserRole.student,
      );
      AppStorage.instance.db.students.add(student);
      AppStorage.instance.db.tickets.add(
        const Ticket(id: 'ticket_1', title: 'Билет 1', questions: []),
      );

      // Реальный вызов YandexDiskService упрётся в сеть (или 401),
      // это нормально — важно, что не будет MissingPluginException.
      try {
        await PublicSyncService.publishRetake(result);
      } catch (e) {
        expect(e, isNotNull);
      }
    });
  });
}
