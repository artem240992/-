import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/sync_qr.dart';

/// Экран сканирования QR с настройками синхронизации.
/// Возвращает распознанную ссылку (через Navigator.pop) или null,
/// если пользователь закрыл экран без сканирования.
class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key});

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  // mobile_scanner стреляет onDetect много раз подряд на один и тот же
  // QR — флаг не даёт открыть несколько поп-ов подряд.
  bool _handled = false;
  final _controller = MobileScannerController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled || !mounted) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value == null) continue;
      final link = SyncQr.decode(value);
      if (link == null) continue;

      _handled = true;
      Navigator.pop(context, link);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Сканирование QR')),
      body: Column(
        children: [
          Expanded(
            child: MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Наведите камеру на QR со ссылкой синхронизации.\n'
              'После распознавания потребуется код доступа.',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
