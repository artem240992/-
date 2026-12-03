import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../storage.dart';
import '../theme.dart';

/// Админский список преподавателей: имя и логин, удаление.
class TeachersListScreen extends StatefulWidget {
  const TeachersListScreen({super.key});

  @override
  State<TeachersListScreen> createState() => _TeachersListScreenState();
}

class _TeachersListScreenState extends State<TeachersListScreen> {
  List<Student> _teachers() => AppStorage.instance.db.students
      .where((s) => s.isTeacher || s.isAdmin)
      .toList();

  Future<void> _remove(Student s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить преподавателя?'),
        content: Text('${s.name} (логин: ${s.login})'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.of(ctx).danger,
            ),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await AppStorage.instance.deleteStudent(s.id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final teachers = _teachers();
    return Scaffold(
      appBar: AppBar(title: const Text('Преподаватели')),
      body: teachers.isEmpty
          ? const Center(
              child: Text('Пока нет зарегистрированных преподавателей'),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: teachers.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final t = teachers[i];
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
                      const CircleAvatar(
                        radius: 18,
                        child: Icon(Icons.person_outline, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            Text('Логин: ${t.login}',
                                style: TextStyle(
                                    fontSize: 12.5, color: c.textSecondary)),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.delete_outline, color: c.danger),
                        onPressed: () => _remove(t),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
