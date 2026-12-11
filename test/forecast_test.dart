import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_app/data/database.dart';
import 'package:receipt_app/data/forecast.dart';
import 'package:receipt_app/data/weekdays.dart';

DateTime day(int y, int m, int d) => DateTime(y, m, d, 12);

/// Una spesa da [cents] ogni giorno del mese.
List<SpendFact> everyDay(int y, int m, int cents, {int category = 1}) => [
      for (var d = 1; d <= DateTime(y, m + 1, 0).day; d++) SpendFact(day(y, m, d), category, cents),
    ];

void main() {
  final now = DateTime(2026, 12, 11, 9);

  group('a questo ritmo', () {
    test('con un solo mese passato segue quel mese da oggi in poi', () {
      final input = ForecastInput([...everyDay(2026, 11, 500), SpendFact(day(2026, 12, 5), 1, 2000)], day(2026, 11, 1), []);
      final f = forecastMonth(input, now, {})!;
      expect((f.historyMonths, f.today, f.daysInMonth, f.spent), (1, 11, 31, 2000));
      expect(f.path[11], 2500, reason: 'il 12 come il 12 novembre');
      expect(f.expected, 2000 + 19 * 500, reason: 'dal 12 al 30 novembre');
      expect(f.low <= f.expected && f.expected <= f.high, isTrue);
      expect(f.lastMonth.last, 30 * 500);
    });

    test('niente previsione senza un mese passato usato dalla prima settimana', () {
      expect(forecastMonth(ForecastInput(everyDay(2026, 11, 500), null, []), now, {}), isNull);
      final late = ForecastInput(everyDay(2026, 11, 500).skip(19).toList(), day(2026, 11, 20), []);
      expect(forecastMonth(late, now, {}), isNull);
    });

    test('le ricorrenti in arrivo entrano nel loro giorno, non nella mediana', () {
      final input = ForecastInput(
        [
          ...everyDay(2026, 11, 500),
          SpendFact(day(2026, 11, 15), 2, 40000, recurring: true),
          SpendFact(day(2026, 12, 3), 1, 1000),
        ],
        day(2026, 11, 1),
        [PlannedCopy(day(2026, 12, 15), 2, 40000), PlannedCopy(day(2027, 1, 15), 2, 40000)],
      );
      final f = forecastMonth(input, now, {2: 50000})!;
      expect(f.expected, 1000 + 19 * 500 + 40000);
      expect(f.path[14] - f.path[13], 500 + 40000, reason: 'il 15');
      expect(f.categories.single.usualRest, 40000);
    });

    test('le spese grosse tornano solo dallo stesso mese dell\'anno prima, e solo dopo oggi', () {
      final facts = [
        for (var m = 0; m < 12; m++) ...everyDay(2025, 12 + m, 500),
        SpendFact(day(2025, 12, 5), 1, 30000),
        SpendFact(day(2025, 12, 20), 1, 20000),
        SpendFact(day(2026, 6, 20), 1, 25000),
        SpendFact(day(2026, 12, 2), 1, 1000),
      ];
      final f = forecastMonth(ForecastInput(facts, day(2025, 12, 1), []), now, {})!;
      expect(f.historyMonths, 12);
      expect(f.path[19] - f.path[18], 500 + 20000, reason: 'il 20, come l\'anno scorso');
      expect(f.expected, 1000 + 10000 + 20000);
      expect(f.high, greaterThanOrEqualTo(f.expected));
    });

    test('per categoria: quanto ti resta contro quanto spendi di solito', () {
      final input = ForecastInput(
        [...everyDay(2026, 11, 300), ...everyDay(2026, 11, 200, category: 2), SpendFact(day(2026, 12, 3), 1, 9000)],
        day(2026, 11, 1),
        [],
      );
      final f = forecastMonth(input, now, {1: 10000, 2: 10000})!;
      final [one, two] = f.categories;
      expect((one.categoryId, one.left, one.usualRest, one.gap), (1, 1000, 19 * 300, 19 * 300 - 1000));
      expect((two.categoryId, two.left, two.usualRest, two.gap), (2, 10000, 19 * 200, 19 * 200 - 10000));
    });

    test('la fascia contiene la previsione e non cambia nello stesso giorno', () {
      final rnd = math.Random(3);
      final facts = [
        for (var m = 9; m <= 11; m++)
          for (var d = 1; d <= 28; d++) SpendFact(day(2026, m, d), 1, rnd.nextInt(3000)),
      ];
      final input = ForecastInput(facts, day(2026, 9, 1), []);
      final a = forecastMonth(input, now, {})!, b = forecastMonth(input, now.add(const Duration(hours: 5)), {})!;
      expect((a.low, a.high), (b.low, b.high));
      expect(a.low <= a.expected && a.expected <= a.high && a.low < a.high, isTrue);
    });

    test('dal database: spese, prima spesa e copie ricorrenti in arrivo', () async {
      final db = AppDatabase(NativeDatabase.memory(), clock: () => now);
      addTearDown(db.close);
      final cat = (await db.allCategories()).first.id, acc = (await db.watchAccounts().first).first.id;
      await db.saveExpense(ExpensesCompanion.insert(amountCents: 700, date: day(2026, 11, 2), categoryId: cat, accountId: acc));
      final netflix = await db.saveExpense(ExpensesCompanion.insert(
          amountCents: 1399, date: day(2026, 12, 4), categoryId: cat, accountId: acc, merchant: const Value('Netflix')));
      await db.setRepeat(netflix, Repeat.weekly);

      final input = await db.watchForecastInput(now).first;
      expect(input.firstExpense, day(2026, 11, 2));
      expect(input.facts.map((f) => (f.cents, f.recurring)), unorderedEquals([(700, false), (1399, true)]));
      expect(input.upcoming.map((c) => (c.date, c.cents)), [(day(2026, 12, 18), 1399), (day(2026, 12, 25), 1399)]);
    });
  });

  group('quando spendi', () {
    test('media per giorno della settimana, senza le ricorrenti', () {
      // Dal lunedì 2 novembre alla domenica 29: quattro giorni di ogni tipo.
      final facts = [
        for (var w = 0; w < 4; w++) ...[
          SpendFact(day(2026, 11, 2 + 7 * w), 1, 1000),
          SpendFact(day(2026, 11, 7 + 7 * w), 1, 400),
          SpendFact(day(2026, 11, 3 + 7 * w), 1, 9999, recurring: true),
        ],
      ];
      final s = weekdaySpending(facts, first: day(2026, 11, 2), end: day(2026, 11, 29))!;
      expect((s.days, s.weeks, s.top), (28, 4, DateTime.monday));
      expect((s.perDay[DateTime.monday], s.perDay[DateTime.saturday], s.perDay[DateTime.tuesday]), (1000, 400, 0));
    });

    test('servono almeno due settimane e qualcosa di speso', () {
      expect(weekdaySpending([SpendFact(day(2026, 11, 21), 1, 100)], first: day(2026, 11, 20), end: day(2026, 11, 29)), isNull);
      expect(weekdaySpending(const [], first: day(2026, 11, 1), end: day(2026, 11, 29)), isNull);
    });

    test('guarda al massimo le ultime 12 settimane', () {
      final facts = [
        SpendFact(day(2026, 3, 2), 1, 70000),
        // Ogni lunedì dal 7 settembre (con il cambio dell'ora di mezzo).
        for (var w = 0; w < 12; w++) SpendFact(day(2026, 9, 7 + 7 * w), 1, 1000),
      ];
      final s = weekdaySpending(facts, first: day(2026, 1, 1), end: day(2026, 11, 29))!;
      expect((s.days, s.perDay[DateTime.monday]), (84, 1000));
    });
  });
}
