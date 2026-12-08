import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/database_service.dart';
import '../services/yandex_disk_service.dart';
import '../storage.dart';
import '../theme.dart';

/// Управление доступом билетов к группам.
/// Пустой список групп у билета = билет не доступен ни одной группе.
/// При сохранении билет выгружается на Диск (если настроен токен),
/// чтобы настройка доступа разошлась на все устройства при синхронизации.
class TicketGroupsScreen extends StatefulWidget {
  const TicketGroupsScreen({super.key});

  @override
  State<TicketGroupsScreen> createState() => _TicketGroupsScreenState();
}

class _TicketGroupsScreenState extends State<TicketGroupsScreen> {
  /// Билеты, доступные текущему преподавателю.
  /// Если у преподавателя не заданы группы — видит все билеты.
  /// Иначе — только те, что ещё не привязаны ни к одной группе,
  /// либо привязаны хотя бы к одной из его групп.
  List<Ticket> get _tickets {
    final teacher = AppStorage.instance.currentUser!;
    final all = AppStorage.instance.db.tickets;
    if (teacher.allowedGroups.isEmpty) return List<Ticket>.from(all);

    return all.where((t) {
      if (t.allowedGroups.isEmpty) return true; // ещё не настроен
      return t.allowedGroups.any((g) => teacher.allowedGroups.contains(g));
    }).toList();
  }

  /// Группы, доступные текущему преподавателю для привязки.
  /// Если у преподавателя нет ограничений — все группы из базы.
  List<String> _allGroups() {
    final teacher = AppStorage.instance.currentUser!;
    final set = <String>{};
    for (final s in AppStorage.instance.db.students) {
      final g = s.group.trim();
      if (g.isNotEmpty) set.add(g);
    }
    final all = set.toList()..sort();
    if (teacher.allowedGroups.isEmpty) return all;
    return all.where((g) => teacher.allowedGroups.contains(g)).toList();
  }

  Future<void> _editGroups(Ticket ticket) async {
    final groups = _allGroups();
    if (!mounted) return;
    if (groups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Нет доступных групп для привязки. '
              'Обратитесь к администратору, чтобы он выдал вам группы.'),
        ),
      );
      return;
    }

    final selected = ticket.allowedGroups.toSet();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Группы билета «${ticket.title}»'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Отметьте группы, которым открыт билет. '
                      'Если не отметить ни одной — билет будет '
                      'недоступен всем.',
                  style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: AppColors.of(ctx).textSecondary),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final g in groups)
                        CheckboxListTile(
                          value: selected.contains(g),
                          title: Text(g),
                          onChanged: (v) => setDialogState(() {
                            v == true ? selected.add(g) : selected.remove(g);
                          }),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );

    if (saved != true) return;
    final updated = ticket.copyWith(allowedGroups: selected.toList()..sort());

    // Сохраняем в SQLite
    await DatabaseService.instance.saveTicket(updated);

    // Сохраняем в SharedPreferences + уведомляем UI
    await AppStorage.instance.updateTicket(updated);

    debugPrint('SAVED GROUPS for ${updated.id}: ${updated.allowedGroups}');

    if (!mounted) return;
    setState(() {});

    // Публикуем билет с новым списком групп, чтобы настройка
    // разошлась на все устройства.
    try {
      await YandexDiskService().uploadTicket(updated);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Доступ сохранён и опубликован'),
          backgroundColor: AppColors.of(context).success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Сохранено локально, выгрузка на Диск не удалась: $e'),
          backgroundColor: AppColors.of(context).warning,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final tickets = _tickets;
    return Scaffold(
      appBar: AppBar(title: const Text('Доступ билетов к группам')),
      body: tickets.isEmpty
          ? const Center(child: Text('Билетов пока нет'))
          : ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: tickets.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final t = tickets[i];
          final groups = t.allowedGroups;
          return Card(
            child: ListTile(
              title: Text(t.title,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                groups.isEmpty
                    ? 'Недоступен ни одной группе'
                    : 'Доступен: ${groups.join(", ")}',
                style: TextStyle(
                  fontSize: 13,
                  color: groups.isEmpty ? c.danger : c.textSecondary,
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _editGroups(t),
            ),
          );
        },
      ),
    );
  }
}