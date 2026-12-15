import 'package:material_ui/material_ui.dart';

import '../services/public_sync_service.dart';
import '../theme.dart';

class SyncProgressBanner extends StatelessWidget {
  const SyncProgressBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ValueListenableBuilder<SyncProgress>(
      valueListenable: PublicSyncService.progress,
      builder: (context, p, _) {
        if (!p.isActive) return const SizedBox.shrink();

        String label;
        switch (p.phase) {
          case 'scan':
            label = 'Сканирование папки...';
            break;
          case 'download':
            label = p.total > 0
                ? 'Загрузка файлов: ${p.current} из ${p.total}'
                : 'Загрузка...';
            break;
          case 'apply':
            label = 'Применение изменений...';
            break;
          default:
            label = 'Синхронизация...';
        }

        return Container(
          margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (p.currentFile.isNotEmpty)
                    Flexible(
                      child: Text(
                        p.currentFile,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: c.textTertiary),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value:
                      p.phase == 'download' && p.total > 0 ? p.fraction : null,
                  minHeight: 4,
                  backgroundColor: c.surfaceAlt,
                  color: c.primary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
