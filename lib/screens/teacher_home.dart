import 'package:material_ui/material_ui.dart';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';

import '../models.dart';
import '../services/database_service.dart';
import '../services/export_service.dart';
import '../services/public_sync_service.dart';
import '../services/yandex_disk_service.dart';
import '../storage.dart';
import '../theme.dart';
import '../utils.dart';
import 'conduct_lesson_screen.dart';
import 'lessons_list_screen.dart';
import 'ticket_editor.dart';
import 'ticket_groups_screen.dart';
import 'settings_screen.dart';

class TeacherHome extends StatefulWidget {
  const TeacherHome({super.key});

  @override
  State<TeacherHome> createState() => _TeacherHomeState();
}

class _TeacherHomeState extends State<TeacherHome> {
  int _index = 0;
  bool _syncing = false;

  /// Ключ к вкладке «Занятия» — нужен, чтобы обновлять список после
  /// сохранения/удаления занятия из дочерних экранов.
  final GlobalKey<_LessonsTabState> _lessonsKey = GlobalKey<_LessonsTabState>();

  static const _titles = [
    'Студенты',
    'Билеты',
    'Занятия',
    'Результаты',
    'Профиль',
  ];

  // ==================== СИНХРОНИЗАЦИЯ ====================
  Future<void> _syncData() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final c = AppColors.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Обновление данных...'),
          duration: Duration(minutes: 1)),
    );
    try {
      final stats = await PublicSyncService.syncFromPublicUrl(
          await PublicSyncService.resolveDefaultEncoded());

      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: c.success,
        content: Text(
            'Обновлено: билетов — ${stats.tickets}, студентов — ${stats.students}'),
      ));
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: c.danger,
        content: Text('Ошибка синхронизации: $e'),
      ));
    } finally {
      _syncing = false;
      if (mounted) setState(() {});
    }
  }

  // ==================== СТУДЕНТЫ ====================
  Future<void> _addStudent() async {
    final nameCtrl = TextEditingController();
    final groupCtrl = TextEditingController();
    final loginCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Новый студент'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'ФИО'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Введите ФИО' : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: groupCtrl,
                    decoration: const InputDecoration(labelText: 'Группа'),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Введите группу'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: loginCtrl,
                    decoration: const InputDecoration(labelText: 'Логин'),
                    autocorrect: false,
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Введите логин'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: passCtrl,
                    decoration: const InputDecoration(labelText: 'Пароль'),
                    validator: (v) => (v == null || v.length < 4)
                        ? 'Минимум 4 символа'
                        : null,
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(error!,
                        style: TextStyle(
                            color: AppColors.of(ctx).danger, fontSize: 13)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена')),
            FilledButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final err = await AppStorage.instance.addStudent(
                  name: nameCtrl.text.trim(),
                  group: groupCtrl.text.trim(),
                  login: loginCtrl.text.trim(),
                  password: passCtrl.text,
                );
                if (err != null) {
                  setDialogState(() => error = err);
                  return;
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Добавить'),
            ),
          ],
        ),
      ),
    );

    Future.delayed(const Duration(milliseconds: 300), () {
      nameCtrl.dispose();
      groupCtrl.dispose();
      loginCtrl.dispose();
      passCtrl.dispose();
    });

    if (mounted) setState(() {});
  }

  Future<void> _deleteStudent(Student st) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить студента?'),
        content: Text('«${st.name}» и все его результаты будут удалены.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Удалить',
                style: TextStyle(color: AppColors.of(ctx).danger)),
          ),
        ],
      ),
    );
    if (ok == true) {
      await AppStorage.instance.deleteStudent(st.id);
      if (mounted) setState(() {});
    }
  }

  // ==================== ИМПОРТ СТУДЕНТОВ ====================
  Future<void> _importStudentsJson() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );

      if (result != null && result.files.single.bytes != null) {
        final content = utf8.decode(result.files.single.bytes!);

        if (mounted) {
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => const Center(child: CircularProgressIndicator()),
          );
        }

        final error = await AppStorage.instance.importStudentsFromJson(content);

        if (mounted) Navigator.pop(context);

        if (error == null) {
          if (mounted) {
            final c = AppColors.of(context);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: const Text('Студенты успешно загружены!'),
                  backgroundColor: c.success),
            );
            setState(() {});
          }
        } else {
          if (mounted) {
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Ошибка импорта'),
                content: Text(error),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Ок')),
                ],
              ),
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Не удалось открыть файл: $e'),
              backgroundColor: AppColors.of(context).danger),
        );
      }
    }
  }

  void _showStudentJsonTemplate() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Формат JSON (Студенты)'),
        content: const SingleChildScrollView(
          child: Text(
            '[\n'
            '  {\n'
            '    "name": "Иванов Иван",\n'
            '    "group": "ИС-21",\n'
            '    "login": "ivanov",\n'
            '    "password": "1234"\n'
            '  }\n'
            ']',
            style: TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Понятно')),
        ],
      ),
    );
  }

  // ==================== БИЛЕТЫ ====================
  Future<void> _createTicket() async {
    final ctrl = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новый билет'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Название билета',
            hintText: 'Билет 7. Тема',
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
            onPressed: () {
              final t = ctrl.text.trim();
              if (t.isEmpty) return;
              Navigator.pop(ctx, t);
            },
            child: const Text('Создать'),
          ),
        ],
      ),
    );
    Future.delayed(const Duration(milliseconds: 300), () => ctrl.dispose());

    if (title == null || !mounted) return;

    final ticket = await AppStorage.instance.createTicket(title);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TicketEditorScreen(ticketId: ticket.id),
    ));
    if (mounted) setState(() {});
  }

  Future<void> _deleteTicket(Ticket t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить билет?'),
        content: Text('«${t.title}» и все связанные результаты будут удалены.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Удалить',
                style: TextStyle(color: AppColors.of(ctx).danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await AppStorage.instance.deleteTicket(t.id);
    try {
      await YandexDiskService().deleteTicket(t.id);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Widget _buildTicketsTab() {
    final c = AppColors.of(context);
    final tickets = AppStorage.instance.db.tickets;

    if (tickets.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
        children: [
          const _TicketAccessCard(),
          const SizedBox(height: 40),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('📚', style: TextStyle(fontSize: 40)),
                const SizedBox(height: 10),
                Text(
                  'Билетов пока нет.\nНажмите «+ Билет», чтобы создать первый.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: c.textSecondary, fontSize: 14, height: 1.5),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
      itemCount: tickets.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) return const _TicketAccessCard();

        final t = tickets[i - 1];
        final groups = t.allowedGroups;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: c.surface,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => TicketEditorScreen(ticketId: t.id),
                ));
                if (mounted) setState(() {});
              },
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: c.border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c.primarySoft,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '$i',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: c.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                height: 1.3),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            t.questions.isEmpty
                                ? 'Нет вопросов'
                                : '${t.questions.length} вопросов',
                            style: TextStyle(
                              fontSize: 12,
                              color: t.questions.isEmpty
                                  ? c.danger
                                  : c.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            groups.isEmpty
                                ? 'Недоступен ни одной группе'
                                : 'Открыт группам: ${groups.join(", ")}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: groups.isEmpty ? c.danger : c.success,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.group_outlined,
                          color: c.primary, size: 20),
                      onPressed: () async {
                        await Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const TicketGroupsScreen(),
                        ));
                        if (mounted) setState(() {});
                      },
                      tooltip: 'Группы доступа',
                    ),
                    IconButton(
                      icon:
                          Icon(Icons.delete_outline, color: c.danger, size: 20),
                      onPressed: () => _deleteTicket(t),
                      tooltip: 'Удалить',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _importJson() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );

      if (result != null && result.files.single.bytes != null) {
        final content = utf8.decode(result.files.single.bytes!);

        if (mounted) {
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => const Center(child: CircularProgressIndicator()),
          );
        }

        final error = await AppStorage.instance.importTicketsFromJson(content);

        if (mounted) Navigator.pop(context);

        if (error == null) {
          if (mounted) {
            final c = AppColors.of(context);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: const Text('Билеты успешно загружены!'),
                  backgroundColor: c.success),
            );
            setState(() {});
          }
        } else {
          if (mounted) {
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Ошибка импорта'),
                content: Text(error),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Ок')),
                ],
              ),
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Не удалось открыть файл: $e'),
              backgroundColor: AppColors.of(context).danger),
        );
      }
    }
  }

  void _showJsonTemplate() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Формат JSON (Билеты)'),
        content: const SingleChildScrollView(
          child: Text(
            '[\n'
            '  {\n'
            '    "id": "t1",\n'
            '    "title": "Билет 7. Тема",\n'
            '    "allowed_groups": ["ИС-21", "ИС-22"],\n'
            '    "questions": [\n'
            '      {\n'
            '        "text": "Текст вопроса?",\n'
            '        "options": ["А", "Б", "В", "Г"],\n'
            '        "correct": 0,\n'
            '        "hint": "Необязательная подсказка"\n'
            '      }\n'
            '    ]\n'
            '  }\n'
            ']',
            style: TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );
  }

  // ==================== ЗАНЯТИЯ ====================
  Future<void> _openConductLesson() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const ConductLessonScreen()),
    );
    if (saved == true) _lessonsKey.currentState?.reload();
  }

  Future<void> _openLessonsJournal() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const LessonsListScreen()),
    );
    _lessonsKey.currentState?.reload();
  }

  // ==================== BUILD ====================
  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final user = AppStorage.instance.currentUser!;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_titles[_index]),
            Text(
              'Панель преподавателя',
              style: TextStyle(
                  fontSize: 11.5,
                  color: c.textSecondary,
                  fontWeight: FontWeight.w500),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: _syncing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.cloud_download),
            tooltip: 'Обновить данные',
            onPressed: _syncing ? null : _syncData,
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Настройки',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
          if (_index == 0) ...[
            IconButton(
              icon: Icon(Icons.help_outline, color: c.textSecondary),
              onPressed: _showStudentJsonTemplate,
              tooltip: 'Формат JSON',
            ),
            IconButton(
              icon: Icon(Icons.upload_file, color: c.primary),
              onPressed: _importStudentsJson,
              tooltip: 'Загрузить из JSON',
            ),
            const SizedBox(width: 8),
          ],
          if (_index == 1) ...[
            IconButton(
              icon: Icon(Icons.help_outline, color: c.textSecondary),
              onPressed: _showJsonTemplate,
              tooltip: 'Формат JSON',
            ),
            IconButton(
              icon: Icon(Icons.upload_file, color: c.primary),
              onPressed: _importJson,
              tooltip: 'Загрузить из JSON',
            ),
            const SizedBox(width: 8),
          ],
          if (_index == 2) ...[
            IconButton(
              icon: Icon(Icons.filter_list, color: c.primary),
              onPressed: _openLessonsJournal,
              tooltip: 'Полный журнал занятий',
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
      floatingActionButton: switch (_index) {
        0 => FloatingActionButton.extended(
            onPressed: _addStudent,
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Студент'),
          ),
        1 => FloatingActionButton.extended(
            onPressed: _createTicket,
            icon: const Icon(Icons.add),
            label: const Text('Билет'),
          ),
        2 => FloatingActionButton.extended(
            onPressed: _openConductLesson,
            icon: const Icon(Icons.event_note),
            label: const Text('Занятие'),
          ),
        _ => null,
      },
      body: IndexedStack(
        index: _index,
        children: [
          _StudentsTab(onDelete: _deleteStudent),
          _buildTicketsTab(),
          _LessonsTab(key: _lessonsKey),
          const _TeacherResultsTab(), // <-- Обновлено
          _TeacherProfileTab(user: user),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.people_outline),
              selectedIcon: Icon(Icons.people),
              label: 'Студенты'),
          NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book),
              label: 'Билеты'),
          NavigationDestination(
              icon: Icon(Icons.event_note_outlined),
              selectedIcon: Icon(Icons.event_note),
              label: 'Занятия'),
          NavigationDestination(
              icon: Icon(Icons.bar_chart_outlined),
              selectedIcon: Icon(Icons.bar_chart),
              label: 'Результаты'),
          NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Профиль'),
        ],
      ),
    );
  }
}

/// Плитка-переход к экрану управления доступом билетов к группам.
class _TicketAccessCard extends StatelessWidget {
  const _TicketAccessCard();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const TicketGroupsScreen()),
          ),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                Icon(Icons.group_outlined, color: c.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Доступ билетов к группам',
                        style: TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Каким группам открыт каждый билет',
                        style: TextStyle(fontSize: 12, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: c.textTertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ==================== ВКЛАДКА СТУДЕНТОВ ====================
class _StudentsTab extends StatelessWidget {
  final void Function(Student) onDelete;

  const _StudentsTab({required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final storage = AppStorage.instance;
    final students =
        storage.db.students.where((s) => s.role == 'student').toList();
    final ticketsCount = storage.db.tickets.length;

    if (students.isEmpty) {
      return Center(
        child: Text('Студентов пока нет',
            style: TextStyle(color: c.textSecondary)),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
      itemCount: students.length,
      itemBuilder: (context, i) {
        final s = students[i];
        final results = storage.resultsFor(s.id);
        final best = storage.bestResultsFor(s.id);
        final passed = best.values.where((r) => r.passed).length;
        final avg = results.isEmpty
            ? 0
            : (results.map((r) => r.percent).reduce((a, b) => a + b) /
                    results.length)
                .round();

        return Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: c.primarySoft,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        initials(s.name),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: c.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 14.5, fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${s.group} · ${s.login}',
                            style:
                                TextStyle(fontSize: 12, color: c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => onDelete(s),
                      icon:
                          Icon(Icons.delete_outline, color: c.danger, size: 20),
                      tooltip: 'Удалить',
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _MiniStat(label: 'Попыток', value: '${results.length}'),
                    _MiniStat(label: 'Сдано', value: '$passed/$ticketsCount'),
                    _MiniStat(label: 'Средний', value: '$avg%'),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;

  const _MiniStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Expanded(
      child: Column(
        children: [
          Text(value,
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          Text(label, style: TextStyle(fontSize: 10.5, color: c.textSecondary)),
        ],
      ),
    );
  }
}

// ==================== ВКЛАДКА РЕЗУЛЬТАТОВ ====================
class _TeacherResultsTab extends StatefulWidget {
  const _TeacherResultsTab();

  @override
  State<_TeacherResultsTab> createState() => _TeacherResultsTabState();
}

class _TeacherResultsTabState extends State<_TeacherResultsTab> {
  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final storage = AppStorage.instance;
    final results = [...storage.db.results]
      ..sort((a, b) => b.date.compareTo(a.date));

    if (results.isEmpty) {
      return Center(
        child: Text('Попыток пока не было',
            style: TextStyle(color: c.textSecondary)),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      itemCount: results.length,
      itemBuilder: (context, i) {
        final r = results[i];
        final student = storage.db.students.firstWhere(
          (s) => s.id == r.studentId,
          orElse: () => const Student(
            id: '',
            login: '',
            password: '',
            name: '—',
            group: '—',
            role: 'student',
          ),
        );
        final ticket = storage.ticketById(r.ticketId);

        return Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: r.passed ? c.successBg : c.dangerBg,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${r.percent}%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: r.passed ? c.success : c.danger,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        student.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${ticket?.title ?? '—'} · ${r.score}/${r.total}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: 11.5, color: c.textSecondary),
                      ),
                      Text(
                        fmtDate(r.date),
                        style: TextStyle(fontSize: 11, color: c.textTertiary),
                      ),
                    ],
                  ),
                ),
                if (!r.passed && !r.isRetakeAllowed)
                  IconButton(
                    icon: Icon(Icons.lock_open, color: c.primary),
                    tooltip: 'Разрешить пересдачу',
                    onPressed: () async {
                      // 1. Обновляем локально
                      await storage.allowRetake(r.id);

                      // 2. Отправляем на Яндекс.Диск
                      try {
                        final updatedResult =
                            storage.db.results.firstWhere((e) => e.id == r.id);
                        await PublicSyncService.publishRetake(updatedResult);
                      } catch (e) {
                        debugPrint('Ошибка отправки пересдачи на Диск: $e');
                      }

                      if (mounted) setState(() {});
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: c.success,
                            content: Text(
                                'Пересдача для ${student.name} разрешена и отправлена на сервер'),
                          ),
                        );
                      }
                    },
                  )
                else if (!r.passed && r.isRetakeAllowed)
                  Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: Text(
                      'Разрешено',
                      style: TextStyle(
                        fontSize: 12,
                        color: c.success,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ==================== ВКЛАДКА ЗАНЯТИЙ ====================
class _LessonsTab extends StatefulWidget {
  const _LessonsTab({super.key});

  @override
  State<_LessonsTab> createState() => _LessonsTabState();
}

class _LessonsTabState extends State<_LessonsTab> {
  List<Lesson> _lessons = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    setState(() => _loading = true);
    final lessons = await DatabaseService.instance.loadLessons();
    if (!mounted) return;
    setState(() {
      _lessons = lessons;
      _loading = false;
    });
  }

  Future<void> _edit(Lesson lesson) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
          builder: (_) => ConductLessonScreen(existingLesson: lesson)),
    );
    if (saved == true) reload();
  }

  Future<void> _delete(Lesson lesson) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить занятие?'),
        content: Text(
            '${lesson.subject} — ${lesson.group}\n${_fmtDate(lesson.date)}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Удалить',
                style: TextStyle(color: AppColors.of(ctx).danger)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await DatabaseService.instance.deleteLesson(lesson.id);
      reload();
    }
  }

  String _fmtDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}.'
      '${d.month.toString().padLeft(2, '0')}.${d.year}';

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);

    if (_loading) return const Center(child: CircularProgressIndicator());

    if (_lessons.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
        children: [
          const SizedBox(height: 60),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.event_note, size: 56, color: c.textTertiary),
                const SizedBox(height: 12),
                Text(
                  'Занятий пока нет.\nНажмите «+ Занятие», чтобы провести первое.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: c.textSecondary, fontSize: 14, height: 1.5),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return RefreshIndicator(
      onRefresh: reload,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
        itemCount: _lessons.length,
        itemBuilder: (context, i) {
          final l = _lessons[i];
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: c.surface,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => _edit(l),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: c.primarySoft,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          l.date.day.toString().padLeft(2, '0'),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: c.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${l.subject} — ${l.group}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 14.5, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${l.lessonType} · ${l.pairCount} пара(ы)',
                              style: TextStyle(fontSize: 12, color: c.primary),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${_fmtDate(l.date)}  ·  '
                              '✓ ${l.presentCount}   '
                              '✗ ${l.absentCount}   '
                              '⏱ ${l.lateCount}   '
                              'ⓘ ${l.excusedCount}',
                              style: TextStyle(
                                  fontSize: 11.5, color: c.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.delete_outline,
                            color: c.danger, size: 20),
                        onPressed: () => _delete(l),
                        tooltip: 'Удалить',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ==================== ПРОФИЛЬ ====================
class _TeacherProfileTab extends StatelessWidget {
  final Student user;

  const _TeacherProfileTab({required this.user});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final storage = AppStorage.instance;
    final students =
        storage.db.students.where((s) => s.role == 'student').length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 22),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.border),
          ),
          child: Column(
            children: [
              Container(
                width: 74,
                height: 74,
                decoration: BoxDecoration(
                  color: c.primarySoft,
                  borderRadius: BorderRadius.circular(24),
                ),
                alignment: Alignment.center,
                child: Text(
                  initials(user.name),
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: c.primary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(user.name,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                user.isAdmin ? 'Администратор' : 'Преподаватель',
                style: TextStyle(fontSize: 13, color: c.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _MiniStat(label: 'Студентов', value: '$students'),
            _MiniStat(label: 'Билетов', value: '${storage.db.tickets.length}'),
            _MiniStat(label: 'Попыток', value: '${storage.db.results.length}'),
          ],
        ),
        const SizedBox(height: 18),

        // --- Выгрузка билетов и студентов (старая кнопка) ---
        FilledButton.icon(
          onPressed: () async {
            final err = await ExportService.exportTeacherData();
            if (!context.mounted) return;
            final cc = AppColors.of(context);
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              backgroundColor: err == null ? cc.success : cc.danger,
              content: Text(err ?? 'Билеты и студенты выгружены в JSON-файл'),
            ));
          },
          icon: const Icon(Icons.file_download_outlined, size: 18),
          label: const Text('Выгрузить билеты и студентов'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 10), // Отступ между кнопками

        // --- Выгрузка занятий (новая кнопка) ---
        OutlinedButton.icon(
          onPressed: () async {
            final result = await ExportService.exportLessons();
            if (!context.mounted) return;
            final cc = AppColors.of(context);

            final isError = result != null &&
                (result.startsWith('Ошибка') || result.startsWith('Нет'));

            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              backgroundColor: isError ? cc.danger : cc.success,
              content: Text(result ?? 'Занятия успешно выгружены в JSON-файл'),
              duration: Duration(seconds: isError ? 4 : 6),
            ));
          },
          icon: const Icon(Icons.event_note_outlined, size: 18),
          label: const Text('Выгрузить занятия (JSON)'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 18),

        // --- Выход ---
        OutlinedButton.icon(
          onPressed: storage.logout,
          icon: const Icon(Icons.logout, size: 18),
          label: const Text('Выйти из аккаунта'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            foregroundColor: c.danger,
            side: BorderSide(color: c.dangerBorder),
            backgroundColor: c.dangerBg,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ],
    );
  }
}
