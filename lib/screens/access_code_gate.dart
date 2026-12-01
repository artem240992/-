import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/sync_qr.dart';
import '../services/sync_settings.dart';
import '../storage.dart';
import 'qr_scan_screen.dart';

/// Поддержка камеры: Android и iOS — да, десктоп и web — нет.
/// mobile_scanner на Windows не работает, поэтому там показываем
/// подсказку и оставляем ручной ввод ссылки.
bool get isScannerSupported =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Диалог-«ворота»: применяется ссылка из QR только после ввода
/// корректного кода доступа. Возвращает true, если ссылка сохранена.
///
/// Код требуется ВСЕМ, включая администратора: QR можно отсканировать
/// с чужого экрана, и поблажка админу здесь стала бы обходом проверки.
/// Ручное сохранение через поле настроек работает по-старому.
class AccessCodeGateDialog extends StatefulWidget {
  const AccessCodeGateDialog({super.key, required this.link});

  final String link;

  @override
  State<AccessCodeGateDialog> createState() => _AccessCodeGateDialogState();
}

class _AccessCodeGateDialogState extends State<AccessCodeGateDialog> {
  final _codeController = TextEditingController();
  String? _error;
  bool _busy = false;

  /// Проверка кода доступа для конкретной ссылки.
  /// isAccessCodeValid учитывает отзыв, срок действия и привязку
  /// allowedUrl: код, выданный под другую ссылку, применить нельзя.
  Future<bool> _validateAccessCode(String raw) async {
    final normalized = raw.trim().toUpperCase();
    if (normalized.isEmpty) return false;
    return AppStorage.instance.isAccessCodeValid(normalized, widget.link);
  }

  Future<void> _apply() async {
    setState(() {
      _busy = true;
      _error = null;
    });

    final ok = await _validateAccessCode(_codeController.text);

    if (!mounted) return;
    if (!ok) {
      setState(() {
        _busy = false;
        _error = 'Код не найден, отозван или не действует для этой ссылки';
      });
      return;
    }

    await SyncSettings.saveUrl(widget.link);
    if (mounted) Navigator.pop(context, true);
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
          const Text('Ссылка из QR:'),
          Text(widget.link,
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
          const SizedBox(height: 12),
          const Text('Для применения введите код доступа:'),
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
              : const Text('Применить'),
        ),
      ],
    );
  }
}

/// Удобный вход: показать сканер и, если найдена ссылка, спросить код.
/// Возвращает true — настройка применена.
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

  final link = SyncQr.decode(raw);
  if (link == null) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('В этом QR нет ссылки синхронизации'),
    ));
    return false;
  }

  final applied = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AccessCodeGateDialog(link: link),
  );
  if (applied != true || !context.mounted) return false;

  ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Настройки синхронизации применены')));
  return true;
}
