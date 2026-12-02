import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/sync_qr.dart';
import '../services/token_storage.dart';
import '../services/connection_settings.dart';
import '../services/sync_settings.dart';
import '../storage.dart';

/// Полноэкранный показ QR с настройками: ссылка + токен + ClientID.
/// Payload шифруется кодом доступа: админ вводит ACC-код, им же
/// расшифровывают на принимающем устройстве.
///
/// ВНИМАНИЕ: QR содержит токен с правами записи в Диск админа.
/// Показывать только в лицо, доверенным устройствам.
class QrCardScreen extends StatefulWidget {
  const QrCardScreen({super.key, required this.link});

  final String link;

  @override
  State<QrCardScreen> createState() => _QrCardScreenState();
}

class _QrCardScreenState extends State<QrCardScreen> {
  bool _loading = true;
  String? _token;
  String? _clientId;
  String? _code; // код, которым зашифрован показанный QR

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final token = await TokenStorage.read();
    final clientId = await ConnectionSettings.getClientId();
    if (!mounted) return;
    setState(() {
      _token = token;
      _clientId = clientId;
      _loading = false;
    });
  }

  Future<void> _askCode() async {
    final ctrl = TextEditingController();
    String? error;
    final code = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Код доступа для шифрования'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Этим кодом QR будет зашифрован. Тот же код вводит '
                    'человек на втором устройстве для расшифровки.',
                style: TextStyle(fontSize: 13.5, height: 1.4),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                autocorrect: false,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  hintText: 'ACC-XXXX-XXXX',
                  errorText: error,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () {
                final c = ctrl.text.trim().toUpperCase();
                if (!AppStorage.instance
                    .isAccessCodeValid(c, widget.link)) {
                  setLocal(() => error = 'Код недействителен для этой ссылки');
                  return;
                }
                Navigator.pop(ctx, c);
              },
              child: const Text('Показать QR'),
            ),
          ],
        ),
      ),
    );
    if (code != null && mounted) setState(() => _code = code);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final code = _code;
    if (code == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('QR настройки синхронизации')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'QR шифруется кодом доступа. Введите действующий ACC-код '
                      'для этой ссылки — его же нужно будет ввести на '
                      'принимающем устройстве.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, height: 1.5),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _askCode,
                  icon: const Icon(Icons.vpn_key_outlined),
                  label: const Text('Ввести код доступа'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final payload = SyncQr.encodeSecure(
      url: widget.link,
      token: _token ?? '',
      clientId: _clientId ?? '',
      key: code,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('QR настройки синхронизации')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: QrImageView(
                  data: payload,
                  size: 280,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'В QR зашифрованы: ссылка, токен и ClientID. Расшифровка — '
                    'тем же кодом доступа на втором устройстве. Покажите QR '
                    'только тому, кому доверяете: вместе с кодом он получит '
                    'токен с правами записи в ваш Диск.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
