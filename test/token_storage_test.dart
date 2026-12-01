import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:exam_app/services/token_storage.dart';

/// Подменяет платформенное защищённое хранилище обычной картой.
/// В 9.2.x класс FlutterSecureStoragePlatform живёт в пакете
/// flutter_secure_storage_platform_interface и из главного пакета
/// не реэкспортируется — поэтому нужен явный импорт.
class _FakeSecureStorage extends FlutterSecureStoragePlatform {
  final map = <String, String>{};

  @override
  Future<String?> read(
      {required String key, required Map<String, String> options}) async =>
      map[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    required Map<String, String> options,
  }) async {
    if (value == null) {
      map.remove(key);
    } else {
      map[key] = value;
    }
  }

  @override
  Future<void> delete(
      {required String key, required Map<String, String> options}) async {
    map.remove(key);
  }

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async =>
      map.containsKey(key);

  @override
  Future<Map<String, String>> readAll(
      {required Map<String, String> options}) async =>
      Map.of(map);

  @override
  Future<void> deleteAll({required Map<String, String> options}) async {
    map.clear();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeSecureStorage secure;

  setUp(() {
    secure = _FakeSecureStorage();
    FlutterSecureStoragePlatform.instance = secure;
    SharedPreferences.setMockInitialValues({});
  });

  group('Токен: базовый цикл', () {
    test('save + read возвращает сохранённый токен', () async {
      await TokenStorage.save('oauth_token_123');

      expect(await TokenStorage.read(), 'oauth_token_123');
      expect(await TokenStorage.getToken(), 'oauth_token_123',
          reason: 'getToken — псевдоним read');
      expect(await TokenStorage.hasToken(), isTrue);
    });

    test('read обрезает пробелы вокруг токена', () async {
      await TokenStorage.save('  token_with_spaces  ');

      expect(await TokenStorage.read(), 'token_with_spaces');
    });

    test('пустой токен не сохраняется', () async {
      await TokenStorage.save('');
      expect(await TokenStorage.hasToken(), isFalse);
      expect(await TokenStorage.read(), isNull);

      await TokenStorage.save('   ');
      expect(await TokenStorage.hasToken(), isFalse,
          reason: 'пробельный токен — то же, что пустой');
    });

    test('saveToken — старый интерфейс работает как save', () async {
      await TokenStorage.saveToken('legacy_call_token');

      expect(await TokenStorage.read(), 'legacy_call_token');
    });

    test('save убирает остаток из SharedPreferences', () async {
      final sp = await SharedPreferences.getInstance();
      await sp.setString('yandex_oauth_token', 'stale_token');

      await TokenStorage.save('fresh_token');

      expect(await sp.getString('yandex_oauth_token'), isNull,
          reason: 'токен живёт только в secure storage');
      expect(await TokenStorage.read(), 'fresh_token');
    });

    test('clear удаляет токен полностью', () async {
      await TokenStorage.save('to_be_removed');

      await TokenStorage.clear();

      expect(await TokenStorage.hasToken(), isFalse);
      expect(await TokenStorage.read(), isNull);
    });

    test('hasToken на пустом хранилище — false', () async {
      expect(await TokenStorage.hasToken(), isFalse);
    });
  });

  group('Миграция из SharedPreferences', () {
    test('старый токен переносится в secure storage', () async {
      SharedPreferences.setMockInitialValues(
          {'yandex_oauth_token': 'old_token'});

      expect(await TokenStorage.read(), 'old_token');

      expect(secure.map['yandex_oauth_token'], 'old_token');
      final sp = await SharedPreferences.getInstance();
      expect(await sp.getString('yandex_oauth_token'), isNull);
    });

    test('миграция идемпотентна: второй read берёт из secure storage',
            () async {
          SharedPreferences.setMockInitialValues(
              {'yandex_oauth_token': 'old_token'});

          expect(await TokenStorage.read(), 'old_token');
          expect(await TokenStorage.read(), 'old_token');

          final sp = await SharedPreferences.getInstance();
          expect(await sp.getString('yandex_oauth_token'), isNull,
              reason: 'повторный read не должен ломаться на пустом SP');
        });

    test('пустое значение в SP не считается токеном', () async {
      SharedPreferences.setMockInitialValues({'yandex_oauth_token': '   '});

      expect(await TokenStorage.read(), isNull);
      expect(await TokenStorage.hasToken(), isFalse);
    });

    test('миграция обрезает пробелы вокруг старого токена', () async {
      SharedPreferences.setMockInitialValues(
          {'yandex_oauth_token': ' padded '});

      expect(await TokenStorage.read(), 'padded');
    });

    test('без старого токена read возвращает null', () async {
      expect(await TokenStorage.read(), isNull);
    });
  });
}
