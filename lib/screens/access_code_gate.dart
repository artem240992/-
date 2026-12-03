import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import '../services/sync_qr.dart';
import '../services/sync_settings.dart';
import '../services/token_storage.dart';
import '../services/connection_settings.dart';
import '../services/yandex_disk_service.dart';
import '../storage.dart';
import 'qr_scan_screen.dart';

/// Проверка ревока кода на Диске для транспортного QR: свежее устройство
/// скачивает .acod из публичной папки и смотрит, не отозван ли код.
/// Возвращает true (отозван), false (действует) или null (проверить не
/// удалось — файла нет, сеть недоступна). В тестах подменяется заглушкой.
Future<bool?> Function(String folderUrl, String code)
remoteAcodRevocationCheck = _checkRemoteAcod;

/// Выкладка отозванного .acod на Диск после подключения. В тестах
/// подменяется заглушкой, чтобы не ходить в сеть.
Future<void> Function(AccessCode code, String token) pushRevokedAcodToDisk =
    (c, t) => YandexDiskService().uploadAccessCodeWithToken(c, t);

Future<bool?> _checkRemoteAcod(String folderUrl, String code) async {
  final fileName =
      '${code.replaceAll(RegExp(r'[^A-Z0-9]', caseSensitive: false), '_')}.acod';
  final path = '${YandexDiskService.codesFolder}/$fileName';
  try {
    final uri = Uri.parse(
        'https://cloud-api.yandex.net/v1/disk/public/resources/download')
        .replace(queryParameters: {'public_key': folderUrl, 'path': path});
    final resp = await http.get(uri).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) return null;

    final href = (jsonDecode(resp.body) as Map)['href']?.toString();
    if (href == null) return null;

    final fileResp =
    await http.get(Uri.parse(href)).timeout(const Duration(seconds: 20));
    if (fileResp.statusCode != 200) return null;

    final decoded = AppStorage.decodeCode(utf8.decode(fileResp.bodyBytes));
    if (decoded.isEmpty) return null;
    final obj = jsonDecode(decoded);
    if (obj is Map<String, dynamic>) {
      return AccessCode.fromJson(obj).revoked;
    }
  } catch (_) {
    // Сеть недоступна — проверить нельзя; не блокируем подключение,
    // код всё равно будет деактивирован после него.
  }
  return null;
}

/// Поддержка камеры: Android и iOS — да, десктоп и web — нет.
bool get isScannerSupported =>
    defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;

/// Диалог-«ворота»: расшифровывает payload QR введённым кодом доступа,
/// затем проверяет код и сохраняет все настройки: ссылку, токен и ClientID.
///
/// Код нужен ВСЕМ, включая администратора: он же — ключ шифрования,
/// поблажка здесь означала бы обход всего механизма.
class AccessCodeGateDialog extends StatefulWidget {
  const AccessCodeGateDialog({super.key, required this.payload});

  /// Сырое содержимое QR: шифрованный payload EXAMSYNC2 или (фолбэк)
  /// старый формат/сырая ссылка.
  final String payload;

  @override
  State<AccessCodeGateDialog> createState() => _AccessCodeGateDialogState();
}

class _AccessCodeGateDialogState extends State<AccessCodeGateDialog> {
  final _codeController = TextEditingController();
  String? _error;
  bool _busy = false;
  SyncQrPayload? _decoded; // появляется после успешной расшифровки

  Future<bool> _apply() async {
    final code = _codeController.text.trim().toUpperCase();
    if (code.isEmpty) {
      setState(() => _error = 'Введите код доступа');
      return false;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    // Шаг 1: расшифровка. Неверный код -> мусор -> null.
    final decoded = SyncQr.decodeSecure(widget.payload, code);

    // Фолбэк: старый QR или сырая ссылка из стороннего генератора.
    final legacy = decoded == null ? SyncQr.decodeLegacy(widget.payload) : null;

    if (decoded == null && legacy == null) {
      if (!mounted) return false;
      setState(() {
        _busy = false;
        _error = 'Код неверный или QR повреждён';
      });
      return false;
    }

    final url = decoded?.url ?? legacy!;
    final localOk = AppStorage.instance.isAccessCodeValid(code, url);
    if (!localOk) {
      // Если кода нет в локальной базе, но расшифровка прошла успешно —
      // это новое устройство, а payload мог создать только владелец
      // этого кода (он же ключ шифрования). Доверяем факту расшифровки.
      // Для legacy-ссылки такого доказательства нет, а для известного,
      // но невалидного кода — тем более отказ.
      final knownLocally = AppStorage.instance.accessCodes
          .any((a) => a.code == code);
      if (decoded == null || knownLocally) {
        if (!mounted) return false;
        setState(() {
          _busy = false;
          _error =
          'Код отозван, просрочен или не действует для этой ссылки';
        });
        return false;
      }
    }

    // Шаг 2: сохранение всех настроек.
    await SyncSettings.saveUrl(url);
    if (decoded != null) {
      if (decoded.hasToken) await TokenStorage.save(decoded.token);
      if (decoded.hasClientId) {
        await ConnectionSettings.saveClientId(decoded.clientId);
      }
    }

    if (mounted) Navigator.pop(context, true);
    return true;
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Применить настройки'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'В QR зашифрованы настройки синхронизации. Введите код доступа, '
                'выданный администратором, — он расшифрует и применит их.',
            style: TextStyle(fontSize: 13.5, height: 1.4),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _codeController,
            autofocus: true,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              hintText: 'ACC-XXXX-XXXX',
              errorText: _error,
            ),
            onSubmitted: (_) => _apply(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _busy ? null : _apply,
          child: _busy
              ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Расшифровать и применить'),
        ),
      ],
    );
  }
}

/// Подтверждение подключения по транспортному QR: код уже расшифрован,
/// пользователь видит, что подключается, и подтверждает.
class TransportConfirmDialog extends StatelessWidget {
  const TransportConfirmDialog({super.key, required this.payload});

  final SyncQrTransport payload;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Подключить папку?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Код доступа: ${payload.code}'),
          const SizedBox(height: 4),
          Text('Ссылка: ${payload.url}',
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
          if (payload.hasToken)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('В настройках также сохранены токен и ClientID '
                  'из QR.', style: TextStyle(fontSize: 12.5)),
            ),
          const SizedBox(height: 12),
          const Text('После подключения этот код деактивируется.',
              style: TextStyle(fontSize: 13)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Подключить'),
        ),
      ],
    );
  }
}

/// Применение транспортного payload EXAMSYNC3: проверка одноразовости,
/// подтверждение, сохранение настроек, деактивация кода. Отдельная
/// функция — чтобы тесты могли вызывать её напрямую, без камеры.
Future<bool> applyTransportPayload(
    BuildContext context,
    SyncQrTransport payload,
    ) async {
  void reject(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  final storage = AppStorage.instance;

  // 1. Локальная проверка: устройство уже знает код и тот невалиден
  //    (потрачен или отозван) — второй раз не подключит.
  final knownLocally = storage.accessCodes.any((a) => a.code == payload.code);
  if (knownLocally && !storage.isAccessCodeValid(payload.code, payload.url)) {
    reject('Код уже использован или отозван');
    return false;
  }

  // 2. Удалённая проверка: код мог быть потрачен другим устройством.
  //    null — проверить не удалось: не блокируем, код всё равно
  //    деактивируется на шаге 5.
  final revokedRemotely =
  await remoteAcodRevocationCheck(payload.url, payload.code);
  if (revokedRemotely == true) {
    if (!context.mounted) return false;
    reject('Код уже использован или отозван');
    return false;
  }

  // 3. Подтверждение.
  if (!context.mounted) return false;
  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => TransportConfirmDialog(payload: payload),
  );
  if (confirmed != true || !context.mounted) return false;

  // 4. Сохранение настроек: пустые поля QR локальные не затирают.
  await SyncSettings.saveUrl(payload.url);
  if (payload.hasToken) await TokenStorage.save(payload.token);
  if (payload.hasClientId) {
    await ConnectionSettings.saveClientId(payload.clientId);
  }

  // 5. Деактивация кода: локально — сразу, на Диске — при наличии токена.
  await storage.deactivateAccessCode(payload.code);
  try {
    final token = payload.hasToken ? payload.token : await TokenStorage.read();
    if (token != null) {
      await pushRevokedAcodToDisk(
        AccessCode(
          code: payload.code,
          createdAt: DateTime.now(),
          revoked: true,
        ),
        token,
      );
    }
  } catch (e) {
    // Диск мог быть недоступен. Локальный отзыв уже стоит; другие
    // устройства, знавшие код, узнают о ревоке при ближайшей
    // синхронизации — если отозванный .acod всё же ляжет на Диск.
    debugPrint('TransportQR: revoke on disk failed: $e');
  }

  return true;
}

/// Вход в поток: сканер → ветвление по формату. Возвращает true,
/// если применено.
Future<bool> syncFromQrFlow(BuildContext context) async {
  if (!isScannerSupported) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Камера недоступна на этом устройстве — '
          'введите ссылку вручную.'),
    ));
    return false;
  }

  final raw = await Navigator.push<String>(
    context,
    MaterialPageRoute(builder: (_) => const QrScanScreen()),
  );
  if (raw == null || !context.mounted) return false;

  // ---- Транспортный формат: код едет внутри QR, ручной ввод не нужен ----
  if (SyncQr.isTransport(raw)) {
    final payload = SyncQr.decodeTransport(raw);
    if (payload == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('QR повреждён или содержит неверный формат'),
      ));
      return false;
    }
    final ok = await applyTransportPayload(context, payload);
    if (ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Папка подключена, код деактивирован'),
      ));
    }
    return ok;
  }

  // ---- Старые форматы: EXAMSYNC2 с ручным вводом кода и legacy ----
  final applied = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AccessCodeGateDialog(payload: raw),
  );
  if (applied != true || !context.mounted) return false;

  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
    content: Text('Настройки синхронизации применены'),
  ));
  return true;
}
