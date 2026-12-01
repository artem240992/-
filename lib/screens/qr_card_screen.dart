import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/sync_qr.dart';

/// Полноэкранный показ QR с текущей ссылкой синхронизации.
/// QR содержит только ссылку — код доступа в него не зашивается.
class QrCardScreen extends StatelessWidget {
  const QrCardScreen({super.key, required this.link});

  final String link;

  @override
  Widget build(BuildContext context) {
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
                  data: SyncQr.encode(link),
                  size: 260,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Покажите этот QR на устройстве, которому передаёте '
                'настройку. После сканирования там потребуется ввести '
                'код доступа — он в QR не содержится.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.5),
              ),
              const SizedBox(height: 8),
              Text(
                link,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
