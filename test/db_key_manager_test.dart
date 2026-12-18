import 'package:flutter_test/flutter_test.dart';
import 'package:exam_app/services/db_key_manager.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;

class _InMemoryStorage extends FlutterSecureStoragePlatform {
  final Map<String, String> _data = {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    required Map<String, String> options,
  }) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async =>
      _data[key];

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async =>
      _data.containsKey(key);

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    _data.remove(key);
  }

  @override
  Future<void> deleteAll({required Map<String, String> options}) async {
    _data.clear();
  }

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async =>
      Map<String, String>.from(_data);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlutterSecureStoragePlatform.instance = _InMemoryStorage();

  test('getOrCreate: генерирует ключ при первом вызове и переиспользует', () async {
    final k1 = await DbKeyManager.getOrCreate();
    expect(k1, isNotEmpty);
    final k2 = await DbKeyManager.getOrCreate();
    expect(k2, k1);
  });

  test('clear удаляет ключ', () async {
    await DbKeyManager.getOrCreate();
    await DbKeyManager.clear();
    expect(await DbKeyManager.read(), isNull);
  });
}
