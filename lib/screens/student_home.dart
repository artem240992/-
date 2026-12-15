import 'dart:async';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/database_service.dart';
import '../services/export_service.dart';
import '../services/outbox_service.dart';
import '../services/public_sync_service.dart';
import '../services/token_storage.dart';
import '../services/yandex_disk_api.dart';
import '../storage.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/skeleton.dart';
import '../widgets/sync_progress_banner.dart';
import 'exam_screen.dart';
import 'result_screen.dart';
import 'settings_screen.dart';
import '../services/service_locator.dart';

class StudentHome extends StatefulWidget {
  const StudentHome({super.key});

  @override
  State<StudentHome> createState() => _StudentHomeState();
}

class _StudentHomeState extends State<StudentHome> with WidgetsBindingObserver {
  int _index = 0;
  bool _syncing = false;
  bool _syncError = false;
  bool _loadingTickets = true;
  Timer? _syncTimer;

  String _searchQuery = '';
  final _searchController = TextEditingController();

  List<Ticket> _tickets = const [];

  static const _titles = [
    'Экзаменационные билеты',
    'История попыток',
    'Профиль'
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadTickets();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncData(silent: true);
    });

    _syncTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      _syncData(silent: true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncData(silent: true);
    }
  }

  Future<void> _loadTickets() async {
    if (mounted) setState(() => _loadingTickets = true);
    try {
      var list = await DatabaseService.instance.loadTickets();
      final group = AppStorage.instance.currentUser?.group ?? '';
      if (group.isNotEmpty) {
        list = list.where((t) => t.allowedGroups.contains(group)).toList();
      } else {
        list = const [];
      }
      if (!mounted) return;
      setState(() {
        _tickets = list;
        _loadingTickets = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingTickets = false);
    }
  }

  Future<void> _syncData({bool silent = false}) async {
    if (_syncing) return;

    setState(() {
      _syncing = true;
      _syncError = false;
    });

    if (!silent) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Обновление данных...')),
      );
    }

    try {
      final stats = await PublicSyncService.syncFromPublicUrl(
          PublicSyncService.encodedDefault);
      await _loadTickets();
      if (!mounted) return;

      if (!silent) {
        final c = AppColors.of(context);
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          backgroundColor: c.success,
          content: Text(
              'Обновлено: билетов — ${stats.tickets}, студентов — ${stats.students}'),
        ));
      }
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      setState(() => _syncError = true);
      if (silent) return;

      String errorText = 'Ошибка синхронизации';
      final errStr = e.toString().toLowerCase();
      if (errStr.contains('socket') ||
          errStr.contains('internet') ||
          errStr.contains('timeout')) {
        errorText = 'Нет интернета. Проверьте подключение.';
      } else if (errStr.contains('http') || errStr.contains('сервер')) {
        errorText = 'Сервер временно недоступен. Попробуйте позже.';
      } else if (errStr.contains('код') || errStr.contains('доступ')) {
        errorText = 'Неверный код доступа.';
      }

      final c = AppColors.of(context);
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: c.danger,
        content: Text(errorText),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: 'Повторить',
          textColor: Colors.white,
          onPressed: () => _syncData(),
        ),
      ));
    } finally {
      _syncing = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _startExam(Ticket ticket) async {
    final storage = AppStorage.instance;
    final user = storage.currentUser!;

    var ticketResults = storage
        .resultsFor(user.id)
        .where((r) => r.ticketId == ticket.id)
        .toList();

    if (ticketResults.isNotEmpty) {
      if (ticketResults.any((r) => r.passed)) {
        _showSnack('Вы уже успешно сдали этот билет.', isError: false);
        return;
      }

      if (!ticketResults.any((r) => r.isRetakeAllowed)) {
        _showSnack('Проверка доступа...', isError: false);
        try {
          await PublicSyncService.syncFromPublicUrl(
              PublicSyncService.encodedDefault);
        } catch (_) {}

        ticketResults = storage
            .resultsFor(user.id)
            .where((r) => r.ticketId == ticket.id)
            .toList();

        if (!ticketResults.any((r) => r.isRetakeAllowed)) {
          if (mounted) {
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            _showSnack('Ожидайте разрешения преподавателя на пересдачу.',
                isError: true);
          }
          return;
        }
        if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
      }

      await storage.consumeRetake(user.id, ticket.id);
    }

    final shuffledTicket = ticket.shuffled();

    final result = await Navigator.of(context).push<ExamResult>(
      MaterialPageRoute(builder: (_) => ExamScreen(ticket: shuffledTicket)),
    );
    if (result == null || !mounted) return;

    await AppStorage.instance.addResult(result);

// Offline-first: кладём результат в outbox, чтобы отправить на Диск
// при появлении сети. Фоновая отправка уже идёт в main.dart,
// но если сети нет — запись останется в очереди до следующего прохода.
    await OutboxService.instance.enqueue(
      OutboxKind.result,
      {
        'student_id': result.studentId,
        'ticket_id': result.ticketId,
        'date': result.date.toIso8601String(),
        'result': result.toDiskJson(),
      },
    );
    try {
      await OutboxService.instance.processPending(
        ServiceLocator.instance.yandexDiskApi,
      );
    } catch (_) {
      // нет сети — уйдёт позже
    }

    if (!mounted) return;

    setState(() {});
  }

  void _showSnack(String text, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: isError
          ? AppColors.of(context).danger
          : AppColors.of(context).success,
      content: Text(text),
    ));
  }

  Future<void> _exportResults() async {
    final user = AppStorage.instance.currentUser!;
    final err = await ExportService.exportStudentResults(user);
    if (!mounted) return;
    final c = AppColors.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: err == null ? c.success : c.danger,
      content: Text(err ?? 'Результаты выгружены в JSON-файл'),
    ));
  }

  Widget _buildSearchBar() {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
      child: TextField(
        controller: _searchController,
        onChanged: (v) => setState(() => _searchQuery = v.toLowerCase()),
        decoration: InputDecoration(
          hintText: 'Поиск по билетам...',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          fillColor: c.surface,
          contentPadding: const EdgeInsets.symmetric(vertical: 0),
        ),
      ),
    );
  }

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
              '${user.name} · ${user.group}',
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
                : Icon(Icons.cloud_download,
                    color: _syncError ? c.danger : null),
            tooltip: 'Обновить данные',
            onPressed: _syncing ? null : () => _syncData(),
          ),
          IconButton(
            icon: const Icon(Icons.file_download_outlined),
            tooltip: 'Выгрузить результаты',
            onPressed: _exportResults,
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Настройки',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: AppStorage.instance,
        builder: (context, _) {
          return Column(
            children: [
              const SyncProgressBanner(),
              if (_index == 0) _buildSearchBar(),
              Expanded(
                child: IndexedStack(
                  index: _index,
                  children: [
                    _TicketsTab(
                        onStart: _startExam,
                        tickets: _tickets,
                        searchQuery: _searchQuery,
                        isLoading: _loadingTickets),
                    const _HistoryTab(),
                    const _ProfileTab(),
                  ],
                ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          _index = i;
          _searchController.clear();
          _searchQuery = '';
        }),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book),
              label: 'Билеты'),
          NavigationDestination(
              icon: Icon(Icons.bar_chart_outlined),
              selectedIcon: Icon(Icons.bar_chart),
              label: 'История'),
          NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Профиль'),
        ],
      ),
    );
  }
}

// ==================== БИЛЕТЫ ====================
class _TicketsTab extends StatelessWidget {
  final void Function(Ticket) onStart;
  final List<Ticket> tickets;
  final String searchQuery;
  final bool isLoading;

  const _TicketsTab({
    required this.onStart,
    required this.tickets,
    required this.searchQuery,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) return const SkeletonList(count: 6, height: 96);

    final c = AppColors.of(context);
    final storage = AppStorage.instance;
    final user = storage.currentUser!;
    final results = storage.resultsFor(user.id);
    final best = storage.bestResultsFor(user.id);

    final filteredTickets = tickets
        .where((t) =>
            searchQuery.isEmpty || t.title.toLowerCase().contains(searchQuery))
        .toList();

    final resultsByTicket = <String, List<ExamResult>>{};
    for (final r in results) {
      resultsByTicket.putIfAbsent(r.ticketId, () => []).add(r);
    }
    for (final list in resultsByTicket.values) {
      list.sort((a, b) => b.date.compareTo(a.date));
    }

    final passedCount =
        filteredTickets.where((t) => best[t.id]?.passed == true).length;
    final avg = results.isEmpty
        ? 0
        : (results.map((r) => r.percent).reduce((a, b) => a + b) /
                results.length)
            .round();

    if (filteredTickets.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          const SizedBox(height: 80),
          Center(
            child: Text(
              'Билеты не найдены',
              textAlign: TextAlign.center,
              style:
                  TextStyle(color: c.textSecondary, fontSize: 14, height: 1.5),
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Row(
          children: [
            _StatCard(
                value: '$passedCount/${filteredTickets.length}',
                label: 'Сдано'),
            const SizedBox(width: 9),
            _StatCard(value: '${results.length}', label: 'Попыток'),
            const SizedBox(width: 9),
            _StatCard(value: '$avg%', label: 'Средний'),
          ],
        ),
        const _SectionTitle('Выберите билет'),
        ...List.generate(filteredTickets.length, (i) {
          final t = filteredTickets[i];
          final b = best[t.id];
          final ticketResults = resultsByTicket[t.id] ?? const [];
          final latest = ticketResults.isNotEmpty ? ticketResults.first : null;

          return _TicketTile(
            number: i + 1,
            ticket: t,
            bestResult: b,
            latestResult: latest,
            onTap: () => onStart(t),
          );
        }),
      ],
    );
  }
}

class _TicketTile extends StatelessWidget {
  final int number;
  final Ticket ticket;
  final ExamResult? bestResult;
  final ExamResult? latestResult;
  final VoidCallback onTap;

  const _TicketTile({
    required this.number,
    required this.ticket,
    required this.bestResult,
    required this.latestResult,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final b = bestResult;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(17),
        child: InkWell(
          borderRadius: BorderRadius.circular(17),
          onTap: ticket.questions.isEmpty ? null : onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(17),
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
                    '$number',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: c.primary),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ticket.title,
                        style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            height: 1.3),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        ticket.questions.isEmpty
                            ? 'Нет вопросов — обратитесь к преподавателю'
                            : '${ticket.questions.length} вопросов · ${kTimeLimit ~/ 60} мин'
                                '${b != null ? ' · лучший: ${b.percent}%' : ''}',
                        style: TextStyle(
                          fontSize: 12,
                          color: ticket.questions.isEmpty
                              ? c.danger
                              : c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _StatusBadge(result: b, latestResult: latestResult),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final ExamResult? result;
  final ExamResult? latestResult;

  const _StatusBadge({required this.result, this.latestResult});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    Color bg;
    Color fg;
    String text;

    if (result != null && result!.passed) {
      bg = c.successBg;
      fg = c.success;
      text = 'Сдан';
    } else if (latestResult != null && latestResult!.isRetakeAllowed) {
      bg = c.dangerBg;
      fg = c.danger;
      text = 'Не сдан';
    } else if (latestResult != null && !latestResult!.passed) {
      bg = Colors.orange.shade100;
      fg = Colors.orange.shade900;
      text = 'Ожидает';
    } else if (result != null) {
      bg = c.dangerBg;
      fg = c.danger;
      text = 'Не сдан';
    } else {
      bg = c.surfaceAlt;
      fg = c.textSecondary;
      text = 'Не начат';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(text,
          style:
              TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String value;
  final String label;

  const _StatCard({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: c.border),
        ),
        child: Column(
          children: [
            Text(value,
                style:
                    const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(label,
                style: TextStyle(fontSize: 10.5, color: c.textSecondary)),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: AppColors.of(context).textSecondary,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

// ==================== ИСТОРИЯ ====================
class _HistoryTab extends StatelessWidget {
  const _HistoryTab();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final storage = AppStorage.instance;

    final results = [...storage.resultsFor(storage.currentUser!.id)]
      ..sort((a, b) => b.date.compareTo(a.date));

    if (results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('📭', style: TextStyle(fontSize: 40)),
              const SizedBox(height: 10),
              Text(
                'Вы ещё не проходили ни одного билета',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.textSecondary, fontSize: 14),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      itemCount: results.length,
      itemBuilder: (context, i) {
        final r = results[i];
        final ticket = storage.ticketById(r.ticketId);
        final passed = r.passed;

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
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: passed ? c.successBg : c.dangerBg,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${r.percent}%',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: passed ? c.success : c.danger,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ticket?.title ?? 'Билет удалён',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${r.score} из ${r.total} · ${fmtDate(r.date)}',
                        style:
                            TextStyle(fontSize: 11.5, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                _StatusBadge(result: r),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ==================== ПРОФИЛЬ ====================
class _ProfileTab extends StatelessWidget {
  const _ProfileTab();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final storage = AppStorage.instance;
    final user = storage.currentUser!;
    final results = storage.resultsFor(user.id);
    final avg = results.isEmpty
        ? 0
        : (results.map((r) => r.percent).reduce((a, b) => a + b) /
                results.length)
            .round();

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
                  Text(
                    user.name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'Студент · группа ${user.group}',
                style: TextStyle(fontSize: 13, color: c.textSecondary),
              ),
              const SizedBox(height: 6),
              Text(
                'Логин: ${user.login}',
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _StatCard(value: '${results.length}', label: 'Попыток'),
            const SizedBox(width: 9),
            _StatCard(
                value: '${results.where((r) => r.passed).length}',
                label: 'Сдано'),
            const SizedBox(width: 9),
            _StatCard(value: '$avg%', label: 'Средний'),
          ],
        ),
        const _SectionTitle('О приложении'),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.border),
          ),
          child: Text(
            'Тестирование по экзаменационным билетам.\n'
            'Проходной балл — 60%, на билет даётся 30 секунд на вопрос.\n'
            'Результаты сохраняются на устройстве.',
            style:
                TextStyle(fontSize: 13.5, color: c.textSecondary, height: 1.6),
          ),
        ),
        const SizedBox(height: 16),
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
