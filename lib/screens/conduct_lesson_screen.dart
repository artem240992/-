import 'package:material_ui/material_ui.dart';
import '../models.dart';
import '../services/database_service.dart';
import '../storage.dart'; // ← ДОБАВЛЕН ИМПОРТ

class ConductLessonScreen extends StatefulWidget {
  final Lesson? existingLesson;
  const ConductLessonScreen({super.key, this.existingLesson});

  @override
  State<ConductLessonScreen> createState() => _ConductLessonScreenState();
}

class _ConductLessonScreenState extends State<ConductLessonScreen> {
  final _formKey = GlobalKey<FormState>();
  final _groupCtrl = TextEditingController();
  final _subjectCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _studentCtrl = TextEditingController();

  DateTime _date = DateTime.now();
  String _lessonType = 'Лекция';
  int _pairCount = 1;
  String? _selectedTeacher;
  List<Student> _teachers = []; // Список преподавателей
  final List<AttendanceRecord> _students = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();

    // Берем преподавателей напрямую из AppStorage
    _teachers = AppStorage.instance.db.students
        .where((s) => s.isTeacher || s.isAdmin)
        .toList();

    final l = widget.existingLesson;
    if (l != null) {
      _groupCtrl.text = l.group;
      _subjectCtrl.text = l.subject;
      _lessonType = l.lessonType;
      _pairCount = l.pairCount;
      _selectedTeacher = l.teacher;
      _notesCtrl.text = l.notes ?? '';
      _date = l.date;
      _students.addAll(l.records);
    }
  }

  @override
  void dispose() {
    _groupCtrl.dispose();
    _subjectCtrl.dispose();
    _notesCtrl.dispose();
    _studentCtrl.dispose();
    super.dispose();
  }

  String _fmtDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}.'
      '${d.month.toString().padLeft(2, '0')}.${d.year}';

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _loadFromGroup() async {
    final group = _groupCtrl.text.trim();
    if (group.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Сначала укажите группу'),
      ));
      return;
    }

    final students = await DatabaseService.instance.loadStudentsByGroup(group);

    if (students.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('В группе "$group" нет учеников'),
      ));
      return;
    }

    final existingIds = _students.map((s) => s.studentId).toSet();
    setState(() {
      for (final s in students) {
        if (existingIds.contains(s.id)) continue;
        _students.add(AttendanceRecord(
          studentId: s.id,
          studentName: s.name,
          status: AttendanceStatus.present,
        ));
      }
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Добавлено учеников: ${students.length}'),
    ));
  }

  void _addStudentManually() {
    final name = _studentCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _students.add(AttendanceRecord(
        studentId: 'manual_${DateTime.now().microsecondsSinceEpoch}',
        studentName: name,
        status: AttendanceStatus.present,
      ));
      _studentCtrl.clear();
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    if (_students.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Добавьте хотя бы одного ученика'),
      ));
      return;
    }

    setState(() => _saving = true);

    try {
      final lesson = Lesson(
        id: widget.existingLesson?.id ??
            'l_${DateTime.now().microsecondsSinceEpoch}',
        group: _groupCtrl.text.trim(),
        subject: _subjectCtrl.text.trim(),
        lessonType: _lessonType,
        pairCount: _pairCount,
        teacher: _selectedTeacher,
        date: _date,
        notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
        records: List.unmodifiable(_students),
        createdAt: widget.existingLesson?.createdAt ?? DateTime.now(),
      );

      await DatabaseService.instance.saveLesson(lesson);

      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Занятие сохранено'),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Ошибка сохранения: $e'),
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existingLesson != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? 'Редактирование занятия' : 'Проведение занятия'),
        actions: [
          IconButton(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_outlined),
            tooltip: 'Сохранить',
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // ---------- Шапка занятия ----------
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    TextFormField(
                      controller: _groupCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Группа / класс',
                        prefixIcon: Icon(Icons.groups_outlined),
                        border: OutlineInputBorder(),
                      ),
                      textInputAction: TextInputAction.next,
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Укажите группу'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _subjectCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Предмет',
                        prefixIcon: Icon(Icons.menu_book_outlined),
                        border: OutlineInputBorder(),
                      ),
                      textInputAction: TextInputAction.next,
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Укажите предмет'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            initialValue: _lessonType,
                            decoration: const InputDecoration(
                              labelText: 'Вид занятия',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              'Лекция',
                              'Практика',
                              'Лабораторная',
                              'Семинар',
                              'Зачёт/Экзамен'
                            ]
                                .map((e) =>
                                    DropdownMenuItem(value: e, child: Text(e)))
                                .toList(),
                            onChanged: (v) => setState(() => _lessonType = v!),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 1,
                          child: DropdownButtonFormField<int>(
                            initialValue: _pairCount,
                            decoration: const InputDecoration(
                              labelText: 'Кол-во пар',
                              border: OutlineInputBorder(),
                            ),
                            items: [1, 2, 3, 4, 5, 6]
                                .map((e) => DropdownMenuItem(
                                    value: e, child: Text('$e')))
                                .toList(),
                            onChanged: (v) => setState(() => _pairCount = v!),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // ---------- Преподаватель из списка ----------
                    DropdownButtonFormField<String>(
                      initialValue: _selectedTeacher,
                      decoration: const InputDecoration(
                        labelText: 'Преподаватель',
                        prefixIcon: Icon(Icons.person_outline),
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem<String>(
                          value: null,
                          child: Text('Не выбран'),
                        ),
                        ..._teachers.map((t) => DropdownMenuItem(
                              value: t.name,
                              child: Text(t.name),
                            )),
                        if (_selectedTeacher != null &&
                            _teachers.every((t) => t.name != _selectedTeacher))
                          DropdownMenuItem(
                            value: _selectedTeacher,
                            child: Text('$_selectedTeacher (нет в БД)'),
                          ),
                      ],
                      onChanged: (v) => setState(() => _selectedTeacher = v),
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: _pickDate,
                      borderRadius: BorderRadius.circular(13),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Дата занятия',
                          prefixIcon: Icon(Icons.calendar_today_outlined),
                          border: OutlineInputBorder(),
                        ),
                        child: Text(_fmtDate(_date)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // ---------- Управление списком ----------
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _loadFromGroup,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Загрузить из группы'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Всего: ${_students.length}',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.color
                          ?.withValues(alpha: 0.7),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // ---------- Ручное добавление ----------
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _studentCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ФИО ученика (вручную)',
                      border: OutlineInputBorder(),
                    ),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _addStudentManually(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _addStudentManually,
                  icon: const Icon(Icons.person_add_alt_1),
                  tooltip: 'Добавить ученика',
                ),
              ],
            ),
            const SizedBox(height: 12),

            // ---------- Список учеников ----------
            Card(
              child: _students.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Список пуст. Загрузите из группы\nили добавьте учеников вручную.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : Column(
                      children: [
                        for (var i = 0; i < _students.length; i++)
                          _buildStudentRow(i, _students[i]),
                      ],
                    ),
            ),
            const SizedBox(height: 16),

            // ---------- Примечания ----------
            TextFormField(
              controller: _notesCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Примечания к занятию',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 90),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check),
            label: Text(isEdit ? 'Сохранить изменения' : 'Сохранить занятие'),
          ),
        ),
      ),
    );
  }

  Widget _buildStudentRow(int index, AttendanceRecord r) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('${index + 1}. ${r.studentName}',
                    style: const TextStyle(fontWeight: FontWeight.w500)),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                onPressed: () => setState(() => _students.removeAt(index)),
                tooltip: 'Убрать из списка',
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: AttendanceStatus.values.map((s) {
              final selected = r.status == s;
              return ChoiceChip(
                label: Text(s.label),
                avatar: Icon(
                  _iconFor(s),
                  size: 18,
                  color: selected ? Colors.white : _colorFor(s),
                ),
                selected: selected,
                selectedColor: _colorFor(s),
                labelStyle: TextStyle(color: selected ? Colors.white : null),
                onSelected: (_) => setState(() {
                  _students[index] = r.copyWith(status: s);
                }),
              );
            }).toList(),
          ),
          // ---------- ОЦЕНКА ----------
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Text('Оценка:',
                    style: TextStyle(color: theme.textTheme.bodyMedium?.color)),
                const SizedBox(width: 10),
                Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: theme.inputDecorationTheme.fillColor ??
                        theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: theme.dividerColor),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String?>(
                      value: r.grade,
                      hint: Text('Нет',
                          style: TextStyle(
                              fontSize: 13, color: theme.disabledColor)),
                      items: [
                        const DropdownMenuItem(
                            value: null,
                            child: Text('Нет', style: TextStyle(fontSize: 13))),
                        ...[
                          '5',
                          '4',
                          '3',
                          '2',
                          'Зачёт',
                          'Н/А'
                        ].map((e) => DropdownMenuItem(
                              value: e,
                              child:
                                  Text(e, style: const TextStyle(fontSize: 13)),
                            )),
                      ],
                      onChanged: (v) => setState(() {
                        _students[index] = r.copyWith(grade: v);
                      }),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _iconFor(AttendanceStatus s) {
    switch (s) {
      case AttendanceStatus.present:
        return Icons.check_circle_outline;
      case AttendanceStatus.absent:
        return Icons.cancel_outlined;
      case AttendanceStatus.late:
        return Icons.access_time;
      case AttendanceStatus.excused:
        return Icons.info_outline;
    }
  }

  Color _colorFor(AttendanceStatus s) {
    switch (s) {
      case AttendanceStatus.present:
        return Colors.green;
      case AttendanceStatus.absent:
        return Colors.red;
      case AttendanceStatus.late:
        return Colors.orange;
      case AttendanceStatus.excused:
        return Colors.blue;
    }
  }
}
