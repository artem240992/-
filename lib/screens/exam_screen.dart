import 'package:material_ui/material_ui.dart';
import 'dart:async';
import 'dart:math';

import '../models.dart';
import '../storage.dart';
import '../theme.dart';
import '../utils.dart';
import 'settings_screen.dart';

class ExamScreen extends StatefulWidget {
  final Ticket ticket;
  const ExamScreen({super.key, required this.ticket});

  @override
  State<ExamScreen> createState() => _ExamScreenState();
}

class _ExamScreenState extends State<ExamScreen> {
  static const int _secondsPerQuestion = 30;

  late final List<int?> _answers;
  int _current = 0;
  late final int _totalTime; // общее время на весь тест
  int _remaining = 0;
  Timer? _timer;
  bool _finished = false;

  /// План перемешивания: для каждого вопроса — порядок отображения
  /// вариантов. order[i] — реальный индекс варианта, показанного на
  /// позиции i. Перемешивается один раз на попытку (в initState),
  /// поэтому при возврате к вопросу варианты не «прыгают».
  /// В _answers пишутся реальные индексы, так что подсчёт результата
  /// (_answers[i] == q.correct) работает без изменений.
  late final List<List<int>> _optionOrders;

  @override
  void initState() {
    super.initState();

    // Запрет повторной сдачи уже сданного билета. Проверка быстрая,
    // но показ диалога требует локализаций, недоступных в initState, —
    // откладываем до первого кадра.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkAlreadyPassed();
    });

    _answers = List<int?>.filled(widget.ticket.questions.length, null);
    _optionOrders = [
      for (final q in widget.ticket.questions)
        List<int>.generate(q.options.length, (i) => i)..shuffle(Random()),
    ];
    // Общее время: 30 секунд на каждый вопрос билета.
    _totalTime = widget.ticket.questions.length * _secondsPerQuestion;
    _remaining = _totalTime;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _remaining--);
      if (_remaining <= 0) {
        // Время вышло — завершаем экзамен с тем, что успели ответить.
        _finish();
      }
    });
  }

  /// Запрет повторной сдачи уже сданного билета: если в результатах
  /// есть попытка этого студента по этому билету с passed == true,
  /// показываем диалог и выходим. Пересдача проваленного разрешена.
  /// Проверка по локальной базе — пока студент не синхронизировался,
  /// на другом устройстве запрет не сработает (ограничение архитектуры
  /// синхронизации через Диск).
  Future<void> _checkAlreadyPassed() async {
    final storage = AppStorage.instance;
    final user = storage.currentUser;
    if (user == null) return;

    final passed = storage.db.results.any((r) =>
        r.studentId == user.id && r.ticketId == widget.ticket.id && r.passed);
    if (!passed) return;

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Билет уже сдан'),
        content: Text('Экзамен «${widget.ticket.title}» вы уже успешно '
            'сдали. Повторное прохождение недоступно.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _select(int index) {
    setState(() => _answers[_current] = index);
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    _timer?.cancel();

    final questions = widget.ticket.questions;
    var score = 0;
    for (var i = 0; i < questions.length; i++) {
      if (_answers[i] == questions[i].correct) score++;
    }
    final total = questions.length;
    final percent = total == 0 ? 0 : ((score / total) * 100).round();

    final result = ExamResult(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      studentId: AppStorage.instance.currentUser!.id,
      ticketId: widget.ticket.id,
      score: score,
      total: total,
      percent: percent,
      passed: percent >= kPassPercent,
      date: DateTime.now(),
      answers: List<int?>.from(_answers),
    );

    Navigator.of(context).pop(result);
  }

  Future<void> _confirmExit() async {
    final exit = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Прервать экзамен?'),
        content: const Text('Результат не будет сохранён.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Продолжить')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Прервать',
                style: TextStyle(color: AppColors.of(ctx).danger)),
          ),
        ],
      ),
    );
    if (exit == true && mounted) {
      _finished = true;
      _timer?.cancel();
      Navigator.of(context).pop();
    }
  }

  Future<void> _finishWithConfirm() async {
    final unanswered = _answers.where((a) => a == null).length;
    if (unanswered > 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Завершить тест?'),
          content: Text('Без ответа осталось вопросов: $unanswered.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Вернуться')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Завершить')),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (mounted) _finish();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final questions = widget.ticket.questions;
    if (questions.isEmpty) {
      return const Scaffold(body: Center(child: Text('В билете нет вопросов')));
    }

    final q = questions[_current];
    final order = _optionOrders[_current];
    final answered = _answers.where((a) => a != null).length;
    final isLast = _current == questions.length - 1;

    // Подсветка таймера: последние 20% времени — жёлтый, последние 10% — красный
    final warnThreshold = (_totalTime * 0.2).ceil();
    final dangerThreshold = (_totalTime * 0.1).ceil();
    final isDanger = _remaining <= dangerThreshold;
    final isWarn = !isDanger && _remaining <= warnThreshold;
    final timerColor = isDanger
        ? c.danger
        : isWarn
            ? c.warning
            : c.textSecondary;
    final timerBg = isDanger
        ? c.dangerBg
        : isWarn
            ? c.warningBg
            : c.surfaceAlt;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_finished) _confirmExit();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: _confirmExit,
          ),
          title: Text(
            widget.ticket.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                  decoration: BoxDecoration(
                    color: timerBg,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    fmtTime(_remaining),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: timerColor,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Container(
              color: c.surface,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(
                children: [
                  // Полоса общего времени — тает по мере расхода таймера
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: _remaining / _totalTime,
                      minHeight: 5,
                      backgroundColor: c.border,
                      valueColor: AlwaysStoppedAnimation(
                        isDanger ? c.danger : c.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: questions.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 7),
                      itemBuilder: (context, i) {
                        final isCur = i == _current;
                        final isDone = _answers[i] != null;
                        return GestureDetector(
                          onTap: () => setState(() => _current = i),
                          child: Container(
                            width: 38,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isCur
                                  ? c.primary
                                  : isDone
                                      ? c.successBg
                                      : c.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isCur
                                    ? c.primary
                                    : isDone
                                        ? c.successBorder
                                        : c.border,
                              ),
                            ),
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: isCur
                                    ? Colors.white
                                    : isDone
                                        ? c.success
                                        : c.textSecondary,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
                children: [
                  Text(
                    'Вопрос ${_current + 1} из ${questions.length}',
                    style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    q.text,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w600, height: 1.4),
                  ),

                  // Блок подсказки
                  if (q.hint != null && q.hint!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Row(
                                children: [
                                  Icon(Icons.lightbulb_outline,
                                      color: c.warning),
                                  const SizedBox(width: 8),
                                  const Text('Подсказка'),
                                ],
                              ),
                              content: Text(q.hint!),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('Понятно'),
                                ),
                              ],
                            ),
                          );
                        },
                        icon: Icon(Icons.lightbulb, size: 18, color: c.warning),
                        label: Text(
                          'Показать подсказку',
                          style: TextStyle(
                              color: c.warning, fontWeight: FontWeight.w600),
                        ),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          backgroundColor: c.warning.withOpacity(0.1),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 18),
                  // Варианты отображаются в перемешанном порядке: на
                  // позиции i показан реальный вариант order[i]. Буквы
                  // (А, Б, В...) идут по позиции на экране, а в _answers
                  // пишется реальный индекс — результат считается верно.
                  ...List.generate(q.options.length, (i) {
                    final realIndex = order[i];
                    final selected = _answers[_current] == realIndex;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: Material(
                        color: selected ? c.primarySoft : c.surface,
                        borderRadius: BorderRadius.circular(15),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(15),
                          onTap: () => _select(realIndex),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(
                                color: selected ? c.primary : c.border,
                                width: selected ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 29,
                                  height: 29,
                                  decoration: BoxDecoration(
                                    color: selected ? c.primary : c.surfaceAlt,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    kLetters[i],
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: selected
                                          ? Colors.white
                                          : c.textSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    q.options[realIndex],
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      height: 1.35,
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: c.surface,
                border: Border(top: BorderSide(color: c.border)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    OutlinedButton(
                      onPressed: _current == 0
                          ? null
                          : () => setState(() => _current--),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(64, 50),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Icon(Icons.arrow_back),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: isLast
                            ? _finishWithConfirm
                            : () => setState(() => _current++),
                        child: Text(isLast ? 'Завершить тест' : 'Далее'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
