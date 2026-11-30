import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:exam_app/models.dart';
import 'package:exam_app/storage.dart';
// Путь поправьте под свою структуру: exam_screen.dart лежит на уровень
// ниже lib (рядом с settings_screen.dart).
import 'package:exam_app/screens/exam_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final storage = AppStorage.instance;
    await storage.load();
    await storage.register(
      name: 'Тест Тестов',
      group: 'ИС-21',
      login: 'tester',
      password: 'pass1234',
    );
  });

  ExamResult? _result;

  /// Рисует стартовый экран с кнопкой, которая открывает экзамен
  /// и сохраняет возвращённый результат. Контекст захватываем Builder'ом —
  /// у функции самого теста своего контекста нет.
  Future<void> _pumpHome(WidgetTester tester, Ticket ticket) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => FilledButton(
              onPressed: () async {
                _result = await Navigator.push<ExamResult>(
                  context,
                  MaterialPageRoute(builder: (_) => ExamScreen(ticket: ticket)),
                );
              },
              child: const Text('СТАРТ'),
            ),
          ),
        ),
      ),
    ));
  }

  Future<void> _openExam(WidgetTester tester) async {
    _result = null;
    await tester.tap(find.text('СТАРТ'));
    await tester.pump(); // строится экран экзамена
    await tester.pump(const Duration(milliseconds: 400)); // анимация перехода
  }

  /// Порядок вариантов на экране: по вертикальной позиции текстов.
  /// Позволяет сравнить порядок между попытками.
  List<String> _visibleOrder(WidgetTester tester, List<String> opts) {
    final pairs = <MapEntry<double, String>>[];
    for (final o in opts) {
      final finder = find.text(o);
      expect(finder, findsOneWidget,
          reason: 'вариант «$o» должен быть виден на экране');
      pairs.add(MapEntry(tester.getTopLeft(finder).dy, o));
    }
    pairs.sort((a, b) => a.key.compareTo(b.key));
    return pairs.map((e) => e.value).toList();
  }

  Ticket _oneQuestionTicket() => Ticket(
        id: 't1',
        title: 'Тестовый билет',
        questions: [
          Question(
              text: 'Сколько будет 2+2?',
              options: ['три', 'четыре', 'пять'],
              correct: 1),
        ],
      );

  group('Экзамен', () {
    testWidgets('верный ответ засчитывается независимо от перемешивания',
        (tester) async {
      final t = _oneQuestionTicket();
      await _pumpHome(tester, t);
      await _openExam(tester);

      // Правильный вариант ищем по тексту — его позиция после перемешивания
      // неизвестна, но сам вариант обязан быть на экране.
      await tester.tap(find.text('четыре'));
      await tester.pump();

      await tester.tap(find.text('Завершить тест'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));

      expect(_result, isNotNull);
      expect(_result!.percent, equals(100));
      expect(_result!.passed, isTrue);
      expect(_result!.answers[0], equals(t.questions[0].correct),
          reason: 'в answers должен попасть реальный индекс, а не позиция '
              'на экране');
    });

    testWidgets('неверный ответ даёт ноль и провал', (tester) async {
      final t = _oneQuestionTicket();
      await _pumpHome(tester, t);
      await _openExam(tester);

      await tester.tap(find.text('три'));
      await tester.pump();

      await tester.tap(find.text('Завершить тест'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));

      expect(_result, isNotNull);
      expect(_result!.percent, equals(0));
      expect(_result!.passed, isFalse);
    });

    testWidgets('порядок вариантов меняется между попытками', (tester) async {
      final t = _oneQuestionTicket();
      await _pumpHome(tester, t);

      final opts = const ['три', 'четыре', 'пять'];
      final orders = <List<String>>[];

      for (var attempt = 0; attempt < 8; attempt++) {
        await _openExam(tester);
        orders.add(_visibleOrder(tester, opts));

        await tester.tap(find.text('Завершить тест'));
        await tester.pump(const Duration(milliseconds: 300)); // открылся диалог
        await tester.tap(find.text('Завершить')); // подтвердили
        await tester.pump(const Duration(milliseconds: 300)); // диалог закрылся
        await tester.pump(const Duration(milliseconds: 400)); // экран закрылся
        expect(_result, isNotNull);
      }

      // Вероятность, что все 8 попыток дадут одинаковый порядок из трёх
      // вариантов — (1/6)^7, пренебрежимо мала.
      var identical = true;
      for (final o in orders) {
        if (o.join('|') != orders.first.join('|')) identical = false;
      }
      expect(identical, isFalse,
          reason: 'перемешивание должно давать разные порядки');
    });

    testWidgets('порядок вариантов сохраняется при возврате к вопросу',
        (tester) async {
      final t = Ticket(
        id: 't2',
        title: 'Два вопроса',
        questions: [
          Question(text: 'Первый?', options: ['а', 'б'], correct: 0),
          Question(text: 'Второй?', options: ['в', 'г'], correct: 1),
        ],
      );
      await _pumpHome(tester, t);
      await _openExam(tester);

      // Первый вопрос, идём вперёд.
      await tester.tap(find.text('Далее'));
      await tester.pump();

      final before = _visibleOrder(tester, ['в', 'г']);

      // Возвращаемся назад и снова вперёд.
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pump();
      await tester.tap(find.text('Далее'));
      await tester.pump();

      final after = _visibleOrder(tester, ['в', 'г']);
      expect(after, equals(before),
          reason: 'перемешивание — на попытку, а не на показ вопроса');
    });

    testWidgets(
        'Подтверждение выхода: «Продолжить» остаётся, '
        '«Прервать» выходит без результата', (tester) async {
      final t = _oneQuestionTicket();
      await _pumpHome(tester, t);
      await _openExam(tester);

      // Крестик — диалог.
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Прервать экзамен?'), findsOneWidget);

      // «Продолжить» — остаёмся на экзамене.
      await tester.tap(find.text('Продолжить'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Вопрос 1 из 1'), findsOneWidget);
      expect(_result, isNull);

      // Снова крестик, теперь «Прервать» — выходим без результата.
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Прервать'));
      await tester
          .pump(const Duration(milliseconds: 300)); // диалог закрывается
      await tester
          .pump(const Duration(milliseconds: 500)); // экзамен закрывается

      expect(find.text('Вопрос 1 из 1'), findsNothing);
      expect(_result, isNull, reason: 'прерванная попытка не сохраняется');
    });

    testWidgets('сданный билет не открывается повторно', (tester) async {
      final storage = AppStorage.instance;
      final t = _oneQuestionTicket();

      // Студент уже сдал этот билет.
      await storage.addResult(ExamResult(
        id: 'r1',
        studentId: storage.currentUser!.id,
        ticketId: t.id,
        score: 1,
        total: 1,
        percent: 100,
        passed: true,
        date: DateTime.now(),
        answers: const [],
      ));

      await _pumpHome(tester, t);
      await _openExam(tester);

      expect(find.text('Билет уже сдан'), findsOneWidget);

      await tester.tap(find.text('Понятно'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Вопрос 1 из 1'), findsNothing,
          reason: 'экзамен должен закрыться');
      expect(_result, isNull);
    });

    testWidgets('проваленный билет можно пересдать', (tester) async {
      final storage = AppStorage.instance;
      final t = _oneQuestionTicket();

      await storage.addResult(ExamResult(
        id: 'r1',
        studentId: storage.currentUser!.id,
        ticketId: t.id,
        score: 0,
        total: 1,
        percent: 0,
        passed: false,
        date: DateTime.now(),
        answers: const [],
      ));

      await _pumpHome(tester, t);
      await _openExam(tester);

      expect(find.text('Билет уже сдан'), findsNothing);
      expect(find.text('Вопрос 1 из 1'), findsOneWidget);
    });

    testWidgets('завершение с неотвеченными вопросами требует подтверждения',
        (tester) async {
      final t = Ticket(
        id: 't3',
        title: 'Два вопроса',
        questions: [
          Question(text: 'Первый?', options: ['а', 'б'], correct: 0),
          Question(text: 'Второй?', options: ['в', 'г'], correct: 1),
        ],
      );
      await _pumpHome(tester, t);
      await _openExam(tester);

      await tester.tap(find.text('Далее'));
      await tester.pump();
      await tester.tap(find.text('Завершить тест'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Завершить тест?'), findsOneWidget);
      expect(find.text('Без ответа осталось вопросов: 2.'), findsOneWidget);

      await tester.tap(find.text('Завершить'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 500));

      expect(_result, isNotNull);
      expect(_result!.percent, equals(0));
    });

    testWidgets('время вышло — экзамен завершается автоматически',
        (tester) async {
      final t = _oneQuestionTicket(); // 30 секунд на 1 вопрос
      await _pumpHome(tester, t);
      await _openExam(tester);

      // Прокручиваем фейковое время за пределы таймера.
      await tester.pump(const Duration(seconds: 35));
      await tester.pump(const Duration(milliseconds: 500));

      expect(_result, isNotNull,
          reason: 'экзамен должен завершиться сам по истечении времени');
      expect(_result!.percent, equals(0));
      expect(find.text('Вопрос 1 из 1'), findsNothing);
    });
  });
}
