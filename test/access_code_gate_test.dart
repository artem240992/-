import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:exam_app/screens/access_code_gate.dart';
import 'package:exam_app/services/sync_settings.dart';
import 'package:exam_app/storage.dart';

Future<void> pumpGate(WidgetTester tester, String link) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async {
              await showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => AccessCodeGateDialog(link: link),
              );
            },
            child: const Text('OPEN'),
          ),
        ),
      ),
    ),
  ));

  await tester.tap(find.text('OPEN'));
  await tester.pumpAndSettle();
}

Future<void> enterCodeAndApply(WidgetTester tester, String code) async {
  await tester.enterText(find.byType(TextField), code);
  await tester.tap(find.text('Применить'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final storage = AppStorage.instance;
    await storage.load();
    await SyncSettings.clearUrl();
  });

  group('AccessCodeGateDialog', () {
    testWidgets('неверный код: ссылка НЕ сохраняется', (tester) async {
      await pumpGate(tester, 'https://disk.yandex.ru/d/test');

      await enterCodeAndApply(tester, 'ACC-WRNG-CODE');

      expect(find.byType(AlertDialog), findsOneWidget,
          reason: 'диалог остаётся открытым');
      expect(await SyncSettings.getUrl(), isNull);
    });

    testWidgets('пустой код: ссылка НЕ сохраняется', (tester) async {
      await pumpGate(tester, 'https://disk.yandex.ru/d/test');

      await enterCodeAndApply(tester, '');

      expect(await SyncSettings.getUrl(), isNull);
    });

    testWidgets('верный код: ссылка сохраняется, диалог закрывается',
        (tester) async {
      const link = 'https://disk.yandex.ru/d/test';
      final storage = AppStorage.instance;
      await storage.generateAccessCode();
      final validCode = storage.accessCodes.single.code;

      await pumpGate(tester, link);
      await enterCodeAndApply(tester, validCode);

      expect(find.byType(AlertDialog), findsNothing);
      expect(await SyncSettings.getUrl(), link);
    });

    testWidgets('код в нижнем регистре и с пробелами — принимается',
        (tester) async {
      const link = 'https://disk.yandex.ru/d/test';
      final storage = AppStorage.instance;
      await storage.generateAccessCode();
      final code = storage.accessCodes.single.code.toLowerCase();

      await pumpGate(tester, link);
      await enterCodeAndApply(tester, '  $code  ');

      expect(await SyncSettings.getUrl(), link);
    });

    testWidgets('отозванный код: ссылка НЕ сохраняется', (tester) async {
      final storage = AppStorage.instance;
      await storage.generateAccessCode();
      final code = storage.accessCodes.single.code;
      await storage.revokeAccessCode(code);

      await pumpGate(tester, 'https://disk.yandex.ru/d/test');
      await enterCodeAndApply(tester, code);

      expect(await SyncSettings.getUrl(), isNull);
    });

    testWidgets('код, привязанный к другой ссылке: НЕ сохраняется',
        (tester) async {
      final storage = AppStorage.instance;
      await storage.generateAccessCode(url: 'https://disk.yandex.ru/d/other');

      await pumpGate(tester, 'https://disk.yandex.ru/d/test');
      await enterCodeAndApply(tester, storage.accessCodes.single.code);

      expect(await SyncSettings.getUrl(), isNull,
          reason: 'allowedUrl кода не совпадает со ссылкой из QR');
    });

    testWidgets('код, привязанный к той же ссылке: сохраняется',
        (tester) async {
      const link = 'https://disk.yandex.ru/d/bound';
      final storage = AppStorage.instance;
      await storage.generateAccessCode(url: link);

      await pumpGate(tester, link);
      await enterCodeAndApply(tester, storage.accessCodes.single.code);

      expect(await SyncSettings.getUrl(), link);
    });
  });

  group('isScannerSupported', () {
    test('возвращает булево значение без ошибок', () {
      expect(isScannerSupported, isA<bool>());
    });
  });
}
