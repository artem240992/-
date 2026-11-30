import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:exam_app/services/sync_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Ссылка по умолчанию', () {
    test('без сохранённой настройки getUrl возвращает null', () async {
      expect(await SyncSettings.getUrl(), isNull);
    });

    test('clearUrl на пустом хранилище не падает и даёт null', () async {
      await SyncSettings.clearUrl();

      expect(await SyncSettings.getUrl(), isNull);
    });
  });

  group('Пользовательская ссылка', () {
    test('saveUrl + getUrl возвращает сохранённое значение', () async {
      await SyncSettings.saveUrl('https://disk.yandex.ru/d/my_custom');

      expect(await SyncSettings.getUrl(), 'https://disk.yandex.ru/d/my_custom');
    });

    test('saveUrl обрезает пробелы по краям', () async {
      await SyncSettings.saveUrl('  https://disk.yandex.ru/d/padded  ');

      expect(await SyncSettings.getUrl(), 'https://disk.yandex.ru/d/padded');
    });

    test('сохранённая ссылка хранится как есть, без модификаций', () async {
      // PublicSyncService._decodeLink различает обычные ссылки и
      // зашифрованные коды сам — SyncSettings не должна ничего трогать.
      const raw = 'https://disk.yandex.ru/d/ABC_-123';

      await SyncSettings.saveUrl(raw);

      expect(await SyncSettings.getUrl(), raw);
    });

    test('пустая строка сбрасывает ссылку в null', () async {
      await SyncSettings.saveUrl('https://disk.yandex.ru/d/custom');
      await SyncSettings.saveUrl('');

      expect(await SyncSettings.getUrl(), isNull);
    });

    test('строка из одних пробелов — то же, что пустая', () async {
      await SyncSettings.saveUrl('https://disk.yandex.ru/d/custom');
      await SyncSettings.saveUrl('   ');

      expect(await SyncSettings.getUrl(), isNull);
    });

    test('перезапись пользовательской ссылки', () async {
      await SyncSettings.saveUrl('https://disk.yandex.ru/d/first');
      await SyncSettings.saveUrl('https://disk.yandex.ru/d/second');

      expect(await SyncSettings.getUrl(), 'https://disk.yandex.ru/d/second');
    });
  });

  group('clearUrl', () {
    test('clearUrl сбрасывает сохранённую ссылку в null', () async {
      await SyncSettings.saveUrl('https://disk.yandex.ru/d/custom');

      await SyncSettings.clearUrl();

      expect(await SyncSettings.getUrl(), isNull);
    });

    test('после clearUrl можно снова сохранить пользовательскую', () async {
      await SyncSettings.saveUrl('https://disk.yandex.ru/d/first');
      await SyncSettings.clearUrl();
      await SyncSettings.saveUrl('https://disk.yandex.ru/d/again');

      expect(await SyncSettings.getUrl(), 'https://disk.yandex.ru/d/again');
    });
  });
}
