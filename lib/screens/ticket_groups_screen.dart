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
  List<Ticket> get _tickets =>
      List<Ticket>.from(AppStorage.instance.db.tickets);

  /// Все группы, встречающиеся у студентов.
  List<String> _allGroups() {
    final set = <String>{};
    for (final s in AppStorage.instance.db.students) {
      final g = s.group.trim();
      if (g.isNotEmpty) set.add(g);
    }
    return set.toList()..sort();
  }

  Future<void> _editGroups(Ticket ticket) async {
    final groups = _allGroups();
    if (!mounted) return;
    if (groups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Нет ни одной группы у студентов — сначала заведите '
              'студентов с группами во вкладке «Студенты»'),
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
                      color: AppColors.of(ctx).textSecondary), // Исправлено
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
    await DatabaseService.instance.saveTicket(updated);

    // Обновляем in-memory базу: TeacherHome и этот экран читают билеты
    // именно из AppStorage, а не из SQLite. Без этого карточка билета
    // показывает старое состояние («Недоступен ни одной группе»),
    // хотя фильтр у студентов уже работает.
    final tickets = AppStorage.instance.db.tickets;
    final idx = tickets.indexWhere((t) => t.id == updated.id);
    if (idx >= 0) {
      tickets[idx] = updated;
    } else {
      tickets.add(updated);
    }

    if (!mounted) return;
    setState(() {});

    // Публикуем билет с новым списком групп, чтобы настройка
    // разошлась на все устройства. Без токена — только локально.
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
