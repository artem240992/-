import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../services/yandex_disk_service.dart';
import '../storage.dart';
import '../theme.dart';

/// Админский экран: выдача кодов доступа к ссылке (бессрочно или
/// на срок), отзыв и удаление, выгрузка/удаление файлов на Диске.
class AccessCodesScreen extends StatefulWidget {
  const AccessCodesScreen({super.key});

  @override
  State<AccessCodesScreen> createState() => _AccessCodesScreenState();
}

class _AccessCodesScreenState extends State<AccessCodesScreen> {
  bool _busy = false;

  /// Возвращает Duration (если на срок), null (если бессрочно).
  /// Бросает исключение _CancelledException, если пользователь закрыл меню.
  Future<Duration?> _pickValidity() async {
    final result = await showModalBottomSheet<Object>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Срок действия кода',
                  style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            ListTile(
              leading: const Icon(Icons.all_inclusive),
              title: const Text('Бессрочно'),
              // Возвращаем специальный маркер вместо null
              onTap: () => Navigator.pop(ctx, 'UNLIMITED'),
            ),
            ListTile(
              leading: const Icon(Icons.looks_one_outlined),
              title: const Text('1 день'),
              onTap: () => Navigator.pop(ctx, const Duration(days: 1)),
            ),
            ListTile(
              leading: const Icon(Icons.date_range),
              title: const Text('7 дней'),
              onTap: () => Navigator.pop(ctx, const Duration(days: 7)),
            ),
            ListTile(
              leading: const Icon(Icons.event),
              title: const Text('30 дней'),
              onTap: () => Navigator.pop(ctx, const Duration(days: 30)),
            ),
          ],
        ),
      ),
    );

    if (result == null) throw Exception('Cancelled');
    if (result == 'UNLIMITED') return null; // Бессрочно
    return result as Duration;
  }

  Future<void> _generate() async {
    Duration? validity;
    try {
      validity = await _pickValidity();
    } catch (_) {
      return; // Пользователь закрыл меню
    }
    await _doGenerate(validity: validity);
  }

  Future<void> _doGenerate({Duration? validity}) async {
    setState(() => _busy = true);
    try {
      final code = await AppStorage.instance
          .generateAccessCode(validity: validity, url: null);
      // Выгружаем на Диск, чтобы остальные устройства получили код
      // при синхронизации.
      await YandexDiskService()
          .uploadAccessCode(AppStorage.instance.accessCodes.last);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Код создан'),
          content: SelectableText(
            code,
            style: const TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 1.2),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Код скопирован')),
                );
              },
              child: const Text('Скопировать'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Готово'),
            ),
          ],
        ),
      );
      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ошибка: $e'),
          backgroundColor: AppColors.of(context).danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke(AccessCode code) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Отозвать код?'),
        content: Text('${code.code}\nОн перестанет действовать на всех '
            'устройствах после их синхронизации.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.of(ctx).danger),
            child: const Text('Отозвать'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await AppStorage.instance.revokeAccessCode(code.code);
      await YandexDiskService().deleteAccessCode(code.code);
    } catch (_) {
      // файл мог уже не существовать — не критично
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _status(AccessCode code) {
    if (code.revoked) return 'Отозван';
    if (code.isExpired) return 'Просрочен';
    if (code.isUnlimited) return 'Бессрочный';
    final d = code.expiresAt!;
    final dd = d.toLocal();
    return 'До ${dd.day.toString().padLeft(2, '0')}.'
        '${dd.month.toString().padLeft(2, '0')}.${dd.year}';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final codes = AppStorage.instance.accessCodes;
    return Scaffold(
      appBar: AppBar(title: const Text('Коды доступа')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _generate,
        icon: const Icon(Icons.add),
        label: const Text('Выдать код'),
      ),
      body: codes.isEmpty
          ? const Center(child: Text('Кодов доступа пока нет'))
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              itemCount: codes.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final code = codes[i];
                final dead = code.revoked || code.isExpired;
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(code.code,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1)),
                            const SizedBox(height: 2),
                            Text(_status(code),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: dead ? c.danger : c.success,
                                )),
                          ],
                        ),
                      ),
                      if (!dead)
                        IconButton(
                          icon: Icon(Icons.block_outlined, color: c.danger),
                          tooltip: 'Отозвать',
                          onPressed: _busy ? null : () => _revoke(code),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}