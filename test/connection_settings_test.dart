import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:exam_app/services/connection_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ClientID', () {
    test('сохранение и чтение', () async {
      await ConnectionSettings.saveClientId('abc123def');

      expect(await ConnectionSettings.getClientId(), 'abc123def');
    });

    test('значение обрезается по краям', () async {
      await ConnectionSettings.saveClientId('  abc123def  ');

      expect(await ConnectionSettings.getClientId(), 'abc123def');
    });

    test('пустая строка не сохраняется — чтение даёт null', () async {
      await ConnectionSettings.saveClientId('');

      expect(await ConnectionSettings.getClientId(), isNull);
    });

    test('пробельная строка — то же, что пустая', () async {
      await ConnectionSettings.saveClientId('   ');

      expect(await ConnectionSettings.getClientId(), isNull);
    });

    test('на пустом хранилище — null', () async {
      expect(await ConnectionSettings.getClientId(), isNull);
    });

    test('перезапись старого значения', () async {
      await ConnectionSettings.saveClientId('old_id');
      await ConnectionSettings.saveClientId('new_id');

      expect(await ConnectionSettings.getClientId(), 'new_id');
    });
  });

  group('Ссылка на папку по умолчанию', () {
    test('сохранение и чтение', () async {
      await ConnectionSettings.saveDefaultUrl('https://disk.yandex.ru/d/public');

      expect(
        await ConnectionSettings.getDefaultUrl(),
        'https://disk.yandex.ru/d/public',
      );
    });

    test('значение обрезается по краям', () async {
      await ConnectionSettings.saveDefaultUrl('  https://disk.yandex.ru/d/x  ');

      expect(await ConnectionSettings.getDefaultUrl(), 'https://disk.yandex.ru/d/x');
    });

    test('пустая строка — null', () async {
      await ConnectionSettings.saveDefaultUrl('');

      expect(await ConnectionSettings.getDefaultUrl(), isNull);
    });

    test('на пустом хранилище — null', () async {
      expect(await ConnectionSettings.getDefaultUrl(), isNull);
    });
  });

  group('buildAuthorizeUrl', () {
    test('без ClientID — null', () async {
      expect(await ConnectionSettings.buildAuthorizeUrl(), isNull);
    });

    test('с ClientID подставляет его в ссылку', () async {
      await ConnectionSettings.saveClientId('my_client_id');

      final url = await ConnectionSettings.buildAuthorizeUrl();

      expect(url, 'https://oauth.yandex.ru/authorize'
          '?response_type=token&client_id=my_client_id');
    });

    test('ClientID с пробелами вставляется обрезанным', () async {
      await ConnectionSettings.saveClientId('  padded_id  ');

      final url = await ConnectionSettings.buildAuthorizeUrl();

      expect(url, isNotNull);
      expect(url, contains('client_id=padded_id'));
      expect(url, isNot(contains(' padded')), reason: 'пробелы не должны попасть в URL');
    });
  });
}
