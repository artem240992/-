import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:exam_app/services/database_service.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // FFI для SQLite на VM (Linux/macOS/Windows)
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  // In-memory БД, чтобы каждый тестовый файл был изолирован
  DatabaseService.useInMemoryDatabase = true;

  // Мок канала flutter_secure_storage: возвращаем «пусто» на чтение.
  // HmacSettings трактует null как «секрет не настроен» — sync продолжит
  // работу в обычном (не enforced) режиме.
  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async {
    switch (call.method) {
      case 'read':
        return null;
      case 'readAll':
        return <String, String>{};
      case 'containsKey':
        return false;
      case 'write':
      case 'delete':
      case 'deleteAll':
        return null;
      default:
        return null;
    }
  });

  await testMain();
}
