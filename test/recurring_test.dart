import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:receipt_app/data/backup.dart';
import 'package:receipt_app/data/database.dart';
import 'package:receipt_app/data/recurring.dart';
import 'package:receipt_app/island/rules.dart';

DateTime day(int y, int m, int d) => DateTime(y, m, d, 12);

void main() {
  group('date delle copie', () {
    test('un mensile del 31 cade il 30 ad aprile e torna al 31 a maggio', () {
      expect([for (var k = 0; k < 5; k++) Repeat.monthly.occurrence(day(2027, 1, 31), k)],
          [day(2027, 1, 31), day(2027, 2, 28), day(2027, 3, 31), day(2027, 4, 30), day(2027, 5, 31)]);
    });

    test('il 29 febbraio, ogni anno, cade il 28 negli anni che non ce l\'hanno', () {
      const yearly = Repeat(RepeatUnit.year);
      expect(yearly.occurrence(day(2028, 2, 29), 1), day(2029, 2, 28));
      expect(yearly.occurrence(day(2028, 2, 29), 4), day(2032, 2, 29));
    });

    test('ogni N giorni, settimane, mesi', () {
      expect(const Repeat(RepeatUnit.day, 3).occurrence(day(2026, 12, 30), 1), day(2027, 1, 2));
      expect(const Repeat(RepeatUnit.week, 2).occurrence(day(2026, 12, 7), 2), day(2027, 1, 4));
      expect(const Repeat(RepeatUnit.month, 2).occurrence(day(2026, 12, 31), 1), day(2027, 2, 28));
      // Ogni giorno anche quando cambia l'ora legale (25 ottobre 2026 in Italia).
      expect(Repeat.daily.occurrence(day(2026, 10, 24), 2), day(2026, 10, 26));
    });

    test('la prima dopo oggi: mai oggi stesso, mai la spesa stessa', () {
      final now = DateTime(2026, 12, 11, 20);
      expect(Repeat.monthly.firstAfter(day(2026, 11, 10), now), day(2027, 1, 10));
      expect(Repeat.monthly.firstAfter(day(2026, 11, 11), now), day(2027, 1, 11), reason: 'oggi è passato');
      expect(Repeat.monthly.firstAfter(day(2026, 11, 12), now), day(2026, 12, 12));
      expect(Repeat.daily.firstAfter(day(2026, 12, 11), now), day(2026, 12, 12));
      expect(Repeat.weekly.firstAfter(day(2026, 12, 7), now), day(2026, 12, 14));
      expect(const Repeat(RepeatUnit.month, 2).firstAfter(day(2026, 1, 31), now), day(2027, 1, 31));
      expect(const Repeat(RepeatUnit.year).firstAfter(day(2026, 12, 11), now), day(2027, 12, 11));
      // Da molto lontano si arriva lo stesso al giorno giusto.
      expect(Repeat.daily.firstAfter(day(2001, 3, 1), now), day(2026, 12, 12));
      expect(Repeat.monthly.firstAfter(day(2001, 3, 31), now), day(2026, 12, 31));
    });

    test('le scelte pronte e quelle personalizzate', () {
      expect(Repeat.monthly.isStandard, isTrue);
      expect(const Repeat(RepeatUnit.month, 2).isStandard, isFalse);
      expect(const Repeat(RepeatUnit.year).isStandard, isFalse);
      expect(const Repeat(RepeatUnit.week), Repeat.weekly);
    });
  });

  test('un database della 0.4 (schema 3) passa al 4 e tiene le spese', () async {
    final v3 = File('test/fixtures/schema_v3.sql').readAsStringSync();
    final db = AppDatabase(NativeDatabase.memory(setup: (raw) {
      if (raw.userVersion != 0) return;
      raw.execute(v3);
      raw.execute("INSERT INTO accounts (name, kind) VALUES ('Carta', 0)");
      raw.execute("INSERT INTO categories (name, icon, color) VALUES ('Svago', 'movie', 0)");
      raw.execute('INSERT INTO expenses (amount_cents, date, merchant, category_id, account_id) '
          "VALUES (1399, ${DateTime(2026, 11, 10, 12).millisecondsSinceEpoch ~/ 1000}, 'Netflix', 1, 1)");
      raw.userVersion = 3;
    }), clock: () => DateTime(2026, 12, 11, 9));
    addTearDown(db.close);

    final e = (await db.select(db.expenses).get()).single;
    expect((e.merchant, e.date, e.recurrenceId, e.automatic), ('Netflix', day(2026, 11, 10), null, false));
    await db.setRepeat(e.id, Repeat.monthly);
    expect((await db.recurrenceById((await db.expenseById(e.id))!.recurrenceId!))!.nextDate, day(2027, 1, 10));
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 6);
    expect(await db.loadMerchantAliases(), isEmpty);
    expect((await db.allCategories()).single.keywords, 'ticketone');
  });

  group('nel database', () {
    late DateTime now;
    late AppDatabase db;
    late int cat, otherCat, card;

    setUp(() async {
      now = DateTime(2026, 12, 11, 9);
      db = AppDatabase(NativeDatabase.memory(), clock: () => now);
      final cats = await db.allCategories();
      cat = cats.first.id;
      otherCat = cats[1].id;
      card = (await db.watchAccounts().first).first.id;
    });
    tearDown(() => db.close());

    Future<int> add(DateTime d, {int cents = 1399, String merchant = 'Netflix', String? photo}) =>
        db.saveExpense(ExpensesCompanion.insert(
          amountCents: cents,
          date: d,
          merchant: Value(merchant),
          categoryId: cat,
          accountId: card,
          note: const Value('abbonamento'),
          receiptPath: Value(photo),
        ));

    Future<List<Expense>> ofRecurrence(int id) =>
        (db.select(db.expenses)..where((e) => e.recurrenceId.equals(id))..orderBy([(e) => OrderingTerm(expression: e.date)]))
            .get();

    test('nessuna copia nel passato: la prima arriva dopo oggi', () async {
      final id = await add(day(2026, 11, 10));
      await db.setRepeat(id, Repeat.monthly);
      final e = (await db.expenseById(id))!;
      final rec = (await db.recurrenceById(e.recurrenceId!))!;
      expect((rec.unit, rec.every, rec.anchor, rec.nextDate), (RepeatUnit.month, 1, day(2026, 11, 10), day(2027, 1, 10)));
      expect(e.automatic, isFalse);
      expect(await db.addDueRecurring(), isEmpty, reason: 'il 10 dicembre è passato senza copia');
    });

    test('le copie arrivano al loro giorno, anche più d\'una se l\'app è rimasta chiusa', () async {
      final id = await add(day(2026, 12, 11), photo: '/foto/netflix.jpg');
      await db.setRepeat(id, Repeat.monthly);
      final recId = (await db.expenseById(id))!.recurrenceId!;

      now = DateTime(2027, 1, 11, 0, 5);
      final jan = await db.addDueRecurring();
      expect(jan, hasLength(1));
      now = DateTime(2027, 4, 2, 8);
      final more = await db.addDueRecurring();
      expect(more, hasLength(2), reason: 'febbraio e marzo');
      expect(await db.addDueRecurring(), isEmpty, reason: 'una volta sola');

      final all = await ofRecurrence(recId);
      expect(all.map((e) => e.date), [day(2026, 12, 11), day(2027, 1, 11), day(2027, 2, 11), day(2027, 3, 11)]);
      for (final copy in all.skip(1)) {
        expect((copy.amountCents, copy.merchant, copy.categoryId, copy.accountId, copy.note),
            (1399, 'Netflix', cat, card, 'abbonamento'));
        expect(copy.automatic, isTrue);
        expect(copy.receiptPath, isNull, reason: 'la foto è di quello scontrino, non delle copie');
      }
      expect((await db.recurrenceById(recId))!.nextDate, day(2027, 4, 11));

      final views = await db.expenseViews(more);
      expect(views.map((v) => (v.expense.date, v.category.id)), [(day(2027, 2, 11), cat), (day(2027, 3, 11), cat)]);
    });

    test('ogni copia ripete l\'ultima spesa; cambiarne una vecchia cambia solo quella', () async {
      final id = await add(day(2026, 12, 11));
      await db.setRepeat(id, Repeat.monthly);
      final recId = (await db.expenseById(id))!.recurrenceId!;
      now = DateTime(2027, 2, 20);
      await db.addDueRecurring();
      var all = await ofRecurrence(recId);
      // L'ultima (febbraio) aumenta, quella di dicembre cambia categoria.
      await db.saveExpense(ExpensesCompanion(id: Value(all.last.id), amountCents: const Value(1599)));
      await db.saveExpense(ExpensesCompanion(id: Value(all.first.id), categoryId: Value(otherCat)));

      now = DateTime(2027, 3, 11, 7);
      await db.addDueRecurring();
      all = await ofRecurrence(recId);
      expect(all.map((e) => e.amountCents), [1399, 1399, 1599, 1599]);
      expect(all.map((e) => e.categoryId), [otherCat, cat, cat, cat]);
    });

    test('una copia eliminata non torna; fermata non ne arrivano altre, ripresa sì', () async {
      final id = await add(day(2026, 12, 11));
      await db.setRepeat(id, Repeat.weekly);
      final recId = (await db.expenseById(id))!.recurrenceId!;
      now = DateTime(2026, 12, 18, 10);
      final copy = (await db.addDueRecurring()).single;
      await db.deleteExpense(copy);
      expect(await db.addDueRecurring(), isEmpty);
      expect((await ofRecurrence(recId)).map((e) => e.id), [id]);

      final next = await db.stopRecurrence(recId);
      expect(next, day(2026, 12, 25));
      now = DateTime(2027, 1, 20);
      expect(await db.addDueRecurring(), isEmpty);

      // "Annulla": riparte da dove era, con le copie arretrate.
      await db.resumeRecurrence(recId, next!);
      expect(await db.addDueRecurring(), hasLength(4), reason: '25/12, 1/1, 8/1, 15/1');
    });

    test('cambiare la frequenza vale dalla prossima copia; "Non si ripete" la ferma', () async {
      final id = await add(day(2026, 12, 1));
      await db.setRepeat(id, Repeat.monthly);
      final recId = (await db.expenseById(id))!.recurrenceId!;
      expect((await db.recurrenceById(recId))!.nextDate, day(2027, 1, 1));

      // La stessa scelta non tocca niente.
      now = DateTime(2026, 12, 20);
      await db.setRepeat(id, Repeat.monthly);
      expect((await db.recurrenceById(recId))!.nextDate, day(2027, 1, 1));

      await db.setRepeat(id, Repeat.weekly);
      var rec = (await db.recurrenceById(recId))!;
      expect((rec.unit, rec.nextDate), (RepeatUnit.week, day(2026, 12, 22)), reason: 'dall\'1, dopo oggi');

      await db.setRepeat(id, null);
      rec = (await db.recurrenceById(recId))!;
      expect(rec.nextDate, isNull);
      expect((await db.expenseById(id))!.recurrenceId, recId, reason: 'le spese fatte restano della ripetizione');

      // Rimessa più tardi: conta dall'ultima spesa, sempre dopo oggi.
      now = DateTime(2027, 3, 5);
      await db.setRepeat(id, Repeat.monthly);
      rec = (await db.recurrenceById(recId))!;
      expect((rec.unit, rec.nextDate), (RepeatUnit.month, day(2027, 4, 1)));
    });

    test('senza più spese la ripetizione si ferma', () async {
      final id = await add(day(2026, 12, 11));
      await db.setRepeat(id, Repeat.daily);
      final recId = (await db.expenseById(id))!.recurrenceId!;
      await db.deleteExpense(id);
      now = DateTime(2026, 12, 13);
      expect(await db.addDueRecurring(), isEmpty);
      expect((await db.recurrenceById(recId))!.nextDate, isNull);
    });

    test('aperture e ritorni all\'app insieme non fanno doppioni', () async {
      final id = await add(day(2026, 12, 11));
      await db.setRepeat(id, Repeat.daily);
      now = DateTime(2026, 12, 14, 9);
      final service = RecurringService(db);
      await Future.wait([service.catchUp(), service.catchUp(), service.catchUp()]);
      expect(service.added.value.map((v) => v.expense.date), [day(2026, 12, 12), day(2026, 12, 13), day(2026, 12, 14)]);
      expect(await db.select(db.expenses).get(), hasLength(4));
    });

    test('per l\'isola le copie contano nei limiti ma non come registrazioni', () async {
      now = DateTime(2026, 11, 1, 9);
      final first = await add(day(2026, 11, 1), cents: 500, merchant: 'Bar');
      await db.setRepeat(first, Repeat.daily);
      now = DateTime(2026, 11, 30, 21);
      expect(await db.addDueRecurring(), hasLength(29));

      final facts = await db.expenseFactsSince(DateTime(2026, 11));
      expect(facts.where((f) => f.automatic), hasLength(29));
      MonthResult evaluate(List<ExpenseFact> expenses, DateTime? firstRecord) => evaluateMonth(
          month: 202611, limits: {cat: 100000}, expenses: expenses, firstRecord: firstRecord, until: now);
      final result = evaluate(facts, await db.firstExpenseDate());
      expect(result.spent, 30 * 500, reason: 'nei limiti contano tutte');
      expect(result.recording.ok, isFalse, reason: 'registrata una spesa sola, il primo novembre');
      // Le stesse spese registrate a mano, una al giorno, andrebbero bene.
      final byHand = [for (final f in facts) ExpenseFact(f.date, f.categoryId, f.cents)];
      expect(evaluate(byHand, day(2026, 11, 1)).recording.ok, isTrue);

      // Senza la prima resta solo quello che ha aggiunto l'app: nessuna registrazione.
      await db.deleteExpense(first);
      expect(await db.firstExpenseDate(), isNull);
    });

    test('un backup porta con sé le ripetizioni', () async {
      final tmp = await Directory.systemTemp.createTemp('recurring_backup');
      addTearDown(() => tmp.delete(recursive: true));
      final id = await add(day(2026, 12, 11));
      await db.setRepeat(id, const Repeat(RepeatUnit.month, 3));
      final zip = await exportBackupTo(db, tmp.path, now: now);

      final other = AppDatabase(NativeDatabase.memory(), clock: () => now);
      addTearDown(other.close);
      final preview = await openBackup(zip, tmpDir: tmp.path, currentSchema: other.schemaVersion);
      await restore(other, preview, receiptsDir: p.join(tmp.path, 'receipts'));
      await preview.dispose();
      final e = (await other.expenseById(id))!;
      final rec = (await other.recurrenceById(e.recurrenceId!))!;
      expect((rec.unit, rec.every, rec.nextDate), (RepeatUnit.month, 3, day(2027, 3, 11)));
    });
  });
}
