import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:exam_app/screens/access_code_gate.dart';
import 'package:exam_app/services/connection_settings.dart';
import 'package:exam_app/services/sync_qr.dart';
import 'package:exam_app/services/sync_settings.dart';
import 'package:exam_app/services/token_storage.dart';
import 'package:exam_app/storage.dart';

/// Подменяет платформенное защищённое хранилище обычной картой —
/// чтобы проверять сохранение токена из QR без реальной платформы.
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

/// Открывает диалог-ворота с переданным сырым содержимым QR
/// (шифрованный EXAMSYNC2 или legacy-ссылка).
Future<void> pumpGate(WidgetTester tester, String payload) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async {
              await showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => AccessCodeGateDialog(payload: payload),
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
  await tester.tap(find.text('Расшифровать и применить'));
  await tester.pumpAndSettle();
}

/// Вызывает applyTransportPayload напрямую (без камеры) и, если
/// появилось подтверждение, нажимает «Подключить».
Future<bool> runTransport(WidgetTester tester, SyncQrTransport payload) async {
  bool? result;
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async {
              result = await applyTransportPayload(context, payload);
            },
            child: const Text('GO'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('GO'));
  await tester.pumpAndSettle();
  if (find.byType(TransportConfirmDialog).evaluate().isNotEmpty) {
    await tester.tap(find.text('Подключить'));
    await tester.pumpAndSettle();
  }
  await tester.pump();
  return result ?? false;
}

/// Сбрасывает состояние устройства до «как на свежем телефоне после
/// установки»: новый mock SharedPreferences, новая карта secure storage,
/// повторная загрузка базы. Нужен, чтобы внутри одного теста сыграть
/// два разных устройства.
Future<void> resetDeviceState() async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStoragePlatform.instance = _FakeSecureStorage();
  await AppStorage.instance.load();
  await SyncSettings.clearUrl();
  await TokenStorage.clear();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const url = 'https://disk.yandex.ru/d/test';
  const transportCode = 'ACC-FAKE-ABCD';

  setUp(() async {
    await resetDeviceState();
  });

  group('шифрованный QR (EXAMSYNC2)', () {
    /// Собирает валидный шифрованный payload кодом [code].
    String makePayload({
      String link = url,
      required String code,
      String token = '',
      String clientId = '',
    }) {
      return SyncQr.encodeSecure(
        url: link,
        token: token,
        clientId: clientId,
        key: code,
      );
    }

    testWidgets('неверный код: расшифровки нет, ничего не сохраняется',
            (tester) async {
          final storage = AppStorage.instance;
          await storage.generateAccessCode();
          final validCode = storage.accessCodes.single.code;
          final payload =
          makePayload(code: validCode, token: 'y0_Aa', clientId: 'c1');

          await pumpGate(tester, payload);
          await enterCodeAndApply(tester, 'ACC-WRNG-CODE');

          expect(find.byType(AlertDialog), findsOneWidget,
              reason: 'диалог остаётся открытым');
          expect(await SyncSettings.getUrl(), isNull);
          expect(await TokenStorage.read(), isNull);
        });

    testWidgets('пустой код: ничего не сохраняется', (tester) async {
      final storage = AppStorage.instance;
      await storage.generateAccessCode();
      final payload = makePayload(code: storage.accessCodes.single.code);

      await pumpGate(tester, payload);
      await enterCodeAndApply(tester, '');

      expect(await SyncSettings.getUrl(), isNull);
    });

    testWidgets('верный код: url, токен и ClientID сохраняются, '
        'диалог закрывается', (tester) async {
      final storage = AppStorage.instance;
      await storage.generateAccessCode();
      final validCode = storage.accessCodes.single.code;
      final payload = makePayload(
          code: validCode, token: 'y0_AgAAAA', clientId: 'client_123');

      await pumpGate(tester, payload);
      await enterCodeAndApply(tester, validCode);

      expect(find.byType(AlertDialog), findsNothing);
      expect(await SyncSettings.getUrl(), url);
      expect(await TokenStorage.read(), 'y0_AgAAAA');
      expect(await ConnectionSettings.getClientId(), 'client_123');
    });

    testWidgets('код в нижнем регистре и с пробелами — принимается',
            (tester) async {
          final storage = AppStorage.instance;
          await storage.generateAccessCode();
          final code = storage.accessCodes.single.code.toLowerCase();
          // Ключ при шифровании и при расшифровке нормализуется одинаково,
          // поэтому payload, зашифрованный строчным кодом, расшифровывается
          // тем же кодом в верхнем регистре и наоборот.
          final payload = makePayload(code: code, token: 'y0_Bb');

          await pumpGate(tester, payload);
          await enterCodeAndApply(tester, '  $code  ');

          expect(await SyncSettings.getUrl(), url);
          expect(await TokenStorage.read(), 'y0_Bb');
        });

    testWidgets('отозванный код: расшифровка проходит, применение — нет',
            (tester) async {
          final storage = AppStorage.instance;
          await storage.generateAccessCode();
          final code = storage.accessCodes.single.code;
          await storage.revokeAccessCode(code);
          final payload = makePayload(code: code);

          await pumpGate(tester, payload);
          await enterCodeAndApply(tester, code);

          expect(find.byType(AlertDialog), findsOneWidget,
              reason: 'после успешной расшифровки проверяется валидность');
          expect(await SyncSettings.getUrl(), isNull);
        });

    testWidgets('код, привязанный к другой ссылке: НЕ сохраняется',
            (tester) async {
          final storage = AppStorage.instance;
          await storage
              .generateAccessCode(url: 'https://disk.yandex.ru/d/other');
          final code = storage.accessCodes.single.code;
          final payload = makePayload(link: url, code: code);

          await pumpGate(tester, payload);
          await enterCodeAndApply(tester, code);

          expect(await SyncSettings.getUrl(), isNull,
              reason: 'allowedUrl кода не совпадает со ссылкой из QR');
        });

    testWidgets('код, привязанный к той же ссылке: сохраняется',
            (tester) async {
          final storage = AppStorage.instance;
          await storage.generateAccessCode(url: url);
          final code = storage.accessCodes.single.code;
          final payload = makePayload(link: url, code: code);

          await pumpGate(tester, payload);
          await enterCodeAndApply(tester, code);

          expect(await SyncSettings.getUrl(), url);
        });

    testWidgets('пустые токен и ClientID не затирают существующие',
            (tester) async {
          final storage = AppStorage.instance;
          await storage.generateAccessCode();
          final code = storage.accessCodes.single.code;
          // На устройстве уже есть токен; в QR полей токена нет.
          await TokenStorage.save('y0_Existing');
          final payload = makePayload(code: code);

          await pumpGate(tester, payload);
          await enterCodeAndApply(tester, code);

          expect(await SyncSettings.getUrl(), url);
          expect(await TokenStorage.read(), 'y0_Existing',
              reason: 'в QR нет токена — локальный сохраняется');
        });

    testWidgets('новое устройство без базы кодов доверяет факту '
        'расшифровки', (tester) async {
      // Кода нет в локальной базе — как на первом устройстве после
      // переустановки приложения. Расшифровка прошла: payload мог
      // создать только владелец кода.
      const unknownCode = 'ACC-UNKNOWN-CODE';
      final payload = SyncQr.encodeSecure(
        url: url,
        token: 'y0_New',
        key: unknownCode,
      );

      await pumpGate(tester, payload);
      await enterCodeAndApply(tester, unknownCode.toLowerCase());

      expect(await SyncSettings.getUrl(), url);
      expect(await TokenStorage.read(), 'y0_New');
    });
  });

  group('legacy QR (фолбэк)', () {
    testWidgets('старый формат EXAMSYNC1 + действующий код: ссылка '
        'сохраняется, токен не трогается', (tester) async {
      final storage = AppStorage.instance;
      await storage.generateAccessCode();
      final code = storage.accessCodes.single.code;

      await pumpGate(tester, 'EXAMSYNC1:$url');
      await enterCodeAndApply(tester, code);

      expect(await SyncSettings.getUrl(), url);
      expect(await TokenStorage.read(), isNull);
    });

    testWidgets('сырая ссылка из стороннего генератора тоже работает',
            (tester) async {
          final storage = AppStorage.instance;
          await storage.generateAccessCode();
          final code = storage.accessCodes.single.code;

          await pumpGate(tester, url);
          await enterCodeAndApply(tester, code);

          expect(await SyncSettings.getUrl(), url);
        });

    testWidgets('legacy-ссылка + код, привязанный к другой ссылке: '
        'НЕ сохраняется', (tester) async {
      final storage = AppStorage.instance;
      await storage
          .generateAccessCode(url: 'https://disk.yandex.ru/d/other');

      await pumpGate(tester, 'EXAMSYNC1:$url');
      await enterCodeAndApply(tester, storage.accessCodes.single.code);

      expect(await SyncSettings.getUrl(), isNull);
    });
  });

  group('транспортный QR (EXAMSYNC3)', () {
    setUp(() {
      // Заглушки сети: удалённая проверка «не проверено»,
      // выкладка ревока на Диск — без запросов.
      remoteAcodRevocationCheck = (folderUrl, code) async => null;
      pushRevokedAcodToDisk = (code, token) async {};
    });

    SyncQrTransport makePayload({
      String code = transportCode,
      String link = url,
      String token = '',
      String clientId = '',
    }) =>
        SyncQrTransport(
            url: link, code: code, token: token, clientId: clientId);

    testWidgets('подключение: настройки сохраняются, код деактивируется',
            (tester) async {
          final revokes = <String>[];
          pushRevokedAcodToDisk = (code, token) async {
            revokes.add('${code.code}|$token');
          };

          final ok = await runTransport(
              tester, makePayload(token: 'y0_T', clientId: 'c_t'));

          expect(ok, isTrue);
          expect(await SyncSettings.getUrl(), url);
          expect(await TokenStorage.read(), 'y0_T');
          expect(await ConnectionSettings.getClientId(), 'c_t');

          // Код появился в локальной базе сразу отозванным.
          final stored = AppStorage.instance.accessCodes
              .firstWhere((a) => a.code == transportCode);
          expect(stored.revoked, isTrue);

          // Ревок ушёл на Диск с токеном из QR.
          expect(revokes, ['${transportCode.toUpperCase()}|y0_T']);

          // Повторное использование запрещено.
          expect(AppStorage.instance.isAccessCodeValid(transportCode, url),
              isFalse);
        });

    testWidgets('повторное сканирование того же QR — отказ',
            (tester) async {
          await runTransport(tester, makePayload());
          final ok = await runTransport(tester, makePayload());

          expect(ok, isFalse);
          expect(find.byType(TransportConfirmDialog), findsNothing,
              reason: 'отказ происходит до диалога подтверждения');
        });

    testWidgets('два устройства: код принимает только первое, '
        'второе отбивается ревоком на Диске', (tester) async {
      // ---------- УСТРОЙСТВО A (первое подключение) ----------
      // Файла .acod на Диске ещё нет — удалённая проверка «не проверено».
      remoteAcodRevocationCheck = (folderUrl, code) async => null;
      final pushes = <bool>[];
      pushRevokedAcodToDisk = (code, token) async {
        pushes.add(code.revoked);
      };

      // Токен в QR обязателен: именно им принимающее устройство выкладывает
      // отозванный .acod на Диск. Без токена выкладка пропускается — это
      // штатное поведение кода, а не бага.
      final okA = await runTransport(tester, makePayload(token: 'y0_T'));

      expect(okA, isTrue, reason: 'первое устройство подключается');
      expect(pushes, [isTrue],
          reason: 'на Диск выложен отозванный .acod');
      expect(AppStorage.instance.accessCodes
          .firstWhere((a) => a.code == transportCode).revoked, isTrue);

      // ---------- УСТРОЙСТВО B (второе подключение) ----------
      // Полная чистка состояния: как будто это другое устройство,
      // которое никогда не видело этот код. На Диске к этому моменту
      // лежит отозванный .acod, выложенный устройством A.
      await resetDeviceState();

      remoteAcodRevocationCheck = (folderUrl, code) async =>
      pushes.isNotEmpty && pushes.last ? true : null;

      final okB = await runTransport(tester, makePayload());

      expect(okB, isFalse,
          reason: 'второе устройство не подключается: код уже потрачен');
      expect(await SyncSettings.getUrl(), isNull,
          reason: 'настройки не сохраняются');
      expect(await TokenStorage.read(), isNull,
          reason: 'токен не сохраняется');
      expect(find.byType(TransportConfirmDialog), findsNothing,
          reason: 'отказ происходит до диалога подтверждения');
    });

    testWidgets('код отозван на Диске другим устройством — отказ',
            (tester) async {
          remoteAcodRevocationCheck = (folderUrl, code) async => true;

          final ok = await runTransport(tester, makePayload());

          expect(ok, isFalse);
          expect(await SyncSettings.getUrl(), isNull);
        });

    testWidgets('пустой токен в QR не затирает существующий',
            (tester) async {
          await TokenStorage.save('y0_Existing');

          final ok = await runTransport(tester, makePayload());

          expect(ok, isTrue);
          expect(await SyncSettings.getUrl(), url);
          expect(await TokenStorage.read(), 'y0_Existing');
        });

    testWidgets('отмена подтверждения: ничего не сохраняется',
            (tester) async {
          bool? result;
          await tester.pumpWidget(MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      result =
                      await applyTransportPayload(context, makePayload());
                    },
                    child: const Text('GO'),
                  ),
                ),
              ),
            ),
          ));
          await tester.tap(find.text('GO'));
          await tester.pumpAndSettle();

          expect(find.textContaining(transportCode), findsOneWidget,
              reason: 'в диалоге виден код доступа');
          await tester.tap(find.text('Отмена'));
          await tester.pumpAndSettle();

          expect(result, isFalse);
          expect(await SyncSettings.getUrl(), isNull);
          expect(await TokenStorage.read(), isNull);
        });

    testWidgets('TransportConfirmDialog создаётся с данными payload',
            (tester) async {
          await tester.pumpWidget(MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showDialog<bool>(
                      context: context,
                      builder: (_) => const TransportConfirmDialog(
                        payload: SyncQrTransport(
                            url: url,
                            code: transportCode,
                            token: '',
                            clientId: ''),
                      ),
                    ),
                    child: const Text('OPEN'),
                  ),
                ),
              ),
            ),
          ));
          await tester.tap(find.text('OPEN'));
          await tester.pumpAndSettle();

          expect(find.textContaining(transportCode), findsOneWidget);
          expect(find.textContaining(url), findsOneWidget);
        });
  });

  group('isScannerSupported', () {
    test('возвращает булево значение без ошибок', () {
      expect(isScannerSupported, isA<bool>());
    });
  });
}
