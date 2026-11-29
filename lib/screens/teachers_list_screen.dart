import 'package:flutter/material.dart';

import '../storage.dart';

/// Админский список преподавателей: имя и логин, удаление.
class TeachersListScreen extends StatefulWidget {
  const TeachersListScreen({super.key});

  @override
  State<TeachersListScreen> createState() => _TeachersListScreenState();
}

class _TeachersListScreenState extends State<TeachersListScreen> {
  List _teachers() =>
      AppStorage.instance.db.students.where((s) => s.isTeacher).toList();

  Future<void> _remove(s) async {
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
              backgroundColor: Theme.of(ctx).colorScheme.error,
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
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE6E9EF)),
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
                                style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF64748B))),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: Color(0xFFEF4444)),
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