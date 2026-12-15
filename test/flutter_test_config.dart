import 'dart:async';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:exam_app/services/database_service.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  DatabaseService.useInMemoryDatabase = true;
  await testMain();
}