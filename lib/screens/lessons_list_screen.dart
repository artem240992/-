import 'package:material_ui/material_ui.dart';
import '../models.dart';
import '../services/database_service.dart';
import 'conduct_lesson_screen.dart';

class LessonsListScreen extends StatefulWidget {
  static const routeName = '/lessons';
  const LessonsListScreen({super.key});

  @override
  State<LessonsListScreen> createState() => _LessonsListScreenState();
}

class _LessonsListScreenState extends State<LessonsListScreen> {
  List<Lesson> _lessons = [];
  List<String> _groups = [];
  String? _filterGroup;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final lessons = await DatabaseService.instance.loadLessons(group: _filterGroup);
    final groups = await DatabaseService.instance.loadGroups();
    if (!mounted) return;
    setState(() {
      _lessons = lessons;
      _groups = groups;
      _loading = false;
    });
  }

  String _fmtDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.'
          '${d.month.toString().padLeft(2, '0')}.${d.year}';

  Future<void> _open([Lesson? lesson]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ConductLessonScreen(existingLesson: lesson)),
    );
    if (saved == true) _load();
  }

  Future<void> _delete(Lesson lesson) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить занятие?'),
        content: Text('${lesson.subject} — ${lesson.group}\n${_fmtDate(lesson.date)}\n\nДействие необратимо.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await DatabaseService.instance.deleteLesson(lesson.id);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Проведённые занятия'),
        actions: [
          if (_groups.isNotEmpty)
            PopupMenuButton<String?>(
              icon: const Icon(Icons.filter_list),
              tooltip: 'Фильтр по группе',
              initialValue: _filterGroup,
              onSelected: (g) {
                setState(() => _filterGroup = g);
                _load();
              },
              itemBuilder: (_) => [
                const PopupMenuItem<String?>(value: null, child: Text('Все группы')),
                for (final g in _groups)
                  PopupMenuItem<String?>(value: g, child: Text(g)),
              ],
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
        onRefresh: _load,
        child: _lessons.isEmpty
            ? ListView(
          children: [
            const SizedBox(height: 120),
            Icon(Icons.event_note, size: 64, color: Theme.of(context).disabledColor),
            const SizedBox(height: 12),
            Center(
              child: Text(
                _filterGroup == null
                    ? 'Занятий пока нет'
                    : 'В группе "$_filterGroup" занятий нет',
                style: TextStyle(color: Theme.of(context).disabledColor),
              ),
            ),
          ],
        )
            : ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: _lessons.length,
          itemBuilder: (_, i) {
            final l = _lessons[i];
            return Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                leading: CircleAvatar(
                  child: Text(l.date.day.toString().padLeft(2, '0')),
                ),
                title: Text('${l.subject} — ${l.group}'),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${l.lessonType} · ${l.pairCount} пара(ы)',
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_fmtDate(l.date)}  ·  '
                            '✓ ${l.presentCount}   '
                            '✗ ${l.absentCount}   '
                            '⏱ ${l.lateCount}',
                      ),
                    ],
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _open(l),
                      tooltip: 'Редактировать',
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                      onPressed: () => _delete(l),
                      tooltip: 'Удалить',
                    ),
                  ],
                ),
                onTap: () => _open(l),
              ),
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(),
        icon: const Icon(Icons.add),
        label: const Text('Провести занятие'),
      ),
    );
  }
}