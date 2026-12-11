import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_app/data/budget.dart';
import 'package:receipt_app/data/database.dart';
import 'package:receipt_app/data/demo_data.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('fasce del limite', () {
    expect(budgetLevel(7999, 10000), BudgetLevel.ok);
    expect(budgetLevel(8000, 10000), BudgetLevel.near);
    expect(budgetLevel(10000, 10000), BudgetLevel.reached);
    expect(budgetLevel(500, 0), BudgetLevel.ok);
  });

  test('avvisi: al passaggio di soglia e oltre il limite', () {
    BudgetAlert? alert(int before, int after) =>
        budgetAlert(category: 'Svago', limit: 10000, before: before, after: after);

    expect(alert(1000, 5000), isNull);
    expect(alert(7000, 8500)!.level, BudgetLevel.near);
    expect(alert(8500, 9000), isNull, reason: 'già avvisato all\'80%');
    final reached = alert(9000, 11089)!;
    expect((reached.level, reached.crossed, reached.over), (BudgetLevel.reached, true, 1089));
    final again = alert(11089, 12000)!;
    expect((again.level, again.crossed), (BudgetLevel.reached, false));
    expect(alert(12000, 11000), isNull, reason: 'una spesa ridotta non avvisa');
    expect(budgetAlert(category: 'Altro', limit: null, before: 0, after: 99999), isNull);
  });

  group('database', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('speso per categoria nel mese, escludendo una spesa', () async {
      await loadDemoData(db, DateTime(2026, 10));
      final cats = {for (final c in await db.allCategories()) c.name: c};
      final svago = cats['Svago']!;
      expect(svago.monthlyLimitCents, 10000);
      expect(await db.categorySpent(svago.id, DateTime(2026, 10)), 11089);
      expect(await db.categorySpent(svago.id, DateTime(2026, 9)), 1600);
      expect(await db.categorySpent(cats['Salute']!.id, DateTime(2026, 11)), 0);

      final any = (await db.watchExpenses(DateTime(2026, 10), DateTime(2026, 11)).first)
          .firstWhere((e) => e.category.id == svago.id);
      expect(await db.categorySpent(svago.id, DateTime(2026, 10), exceptId: any.expense.id),
          11089 - any.expense.amountCents);
    });

    test('eliminare una categoria sposta spese ed esercenti', () async {
      await loadDemoData(db, DateTime(2026, 10));
      final cats = {for (final c in await db.allCategories()) c.name: c};
      final svago = cats['Svago']!, altro = cats['Altro']!;
      await db.learnMerchant('CINEMA ODEON', svago.id);
      final n = await db.categoryExpenseCount(svago.id);
      expect(n, 6);
      final before = await db.categoryExpenseCount(altro.id);

      await db.deleteCategory(svago.id, moveTo: altro.id);
      expect((await db.allCategories()).map((c) => c.name), isNot(contains('Svago')));
      expect(await db.categoryExpenseCount(altro.id), before + n);
      expect((await db.loadMerchantRules())['CINEMA ODEON'], altro.id);

      // Vuota: si elimina direttamente.
      final vuota = await db.saveCategory(CategoriesCompanion.insert(name: 'Vuota', icon: 'other', color: 0));
      await db.deleteCategory(vuota);
      expect((await db.allCategories()).map((c) => c.name), isNot(contains('Vuota')));
    });

    test('togliere il limite', () async {
      final c = (await db.allCategories()).first;
      await db.saveCategory(CategoriesCompanion(id: Value(c.id), monthlyLimitCents: const Value(5000)));
      await db.saveCategory(CategoriesCompanion(id: Value(c.id), monthlyLimitCents: const Value(null)));
      expect((await db.allCategories()).first.monthlyLimitCents, isNull);
    });
  });

  test('un database della versione 1 viene aggiornato senza perdere dati', () async {
    final dir = await Directory.systemTemp.createTemp('migr');
    final file = File('${dir.path}/db.sqlite');

    // Il database com'era nella versione 1: quello della 0.4 (schema 3) senza
    // i limiti e senza le tabelle dell'isola.
    final raw = sqlite3.open(file.path);
    for (final sql in File('test/fixtures/schema_v3.sql').readAsLinesSync()) {
      if (!sql.contains('plantings') && !sql.contains('limit_snapshots')) raw.execute(sql);
    }
    raw.execute('ALTER TABLE categories DROP COLUMN monthly_limit_cents');
    raw.execute("INSERT INTO accounts (name, kind) VALUES ('Carta', 0)");
    raw.execute("INSERT INTO categories (name, icon, color) VALUES ('Spesa', 'cart', 0)");
    raw.execute('INSERT INTO expenses (amount_cents, date, category_id, account_id) '
        'VALUES (1234, ${DateTime(2026, 10, 1).millisecondsSinceEpoch ~/ 1000}, 1, 1)');
    raw.execute('PRAGMA user_version = 1');
    raw.close();

    final db = AppDatabase(NativeDatabase(file));
    expect(await db.categorySpent(1, DateTime(2026, 10)), 1234);
    expect((await db.allCategories()).first.monthlyLimitCents, isNull);
    await db.close();
    await dir.delete(recursive: true);
  });
}
