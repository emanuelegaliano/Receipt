import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/common.dart' show CommonDatabase;

import '../island/rules.dart';
import '../security/vault.dart';
import 'forecast.dart';
import 'repeat.dart';

export 'repeat.dart';

part 'database.g.dart';

enum AccountKind { card, cash, other }

/// Da dove arrivano i soldi: carta, contanti, ...
class Accounts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  IntColumn get kind => intEnum<AccountKind>()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
}

class Categories extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get icon => text()(); // chiave in CategoryIcons
  IntColumn get color => integer()(); // ARGB
  /// Parole chiave separate da virgola, usate per indovinare la categoria
  /// di un esercente mai visto (es. "farmacia,pharmacy").
  TextColumn get keywords => text().withDefault(const Constant(''))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
  /// Quanto si vuole spendere al massimo in un mese; null = nessun limite.
  IntColumn get monthlyLimitCents => integer().nullable()();
}

class Expenses extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get amountCents => integer()();
  DateTimeColumn get date => dateTime()();
  TextColumn get merchant => text().withDefault(const Constant(''))();
  IntColumn get categoryId => integer().references(Categories, #id)();
  IntColumn get accountId => integer().references(Accounts, #id)();
  TextColumn get note => text().withDefault(const Constant(''))();
  /// Foto dello scontrino salvata nella cartella dell'app, se presente.
  TextColumn get receiptPath => text().nullable()();
  TextColumn get ocrText => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  /// La ripetizione di cui fa parte (spesa ricorrente), se c'è.
  IntColumn get recurrenceId => integer().nullable().references(Recurrences, #id)();
  /// Aggiunta dall'app, copia di una spesa ricorrente: conta per i limiti,
  /// non come registrazione per l'isola.
  BoolColumn get automatic => boolean().withDefault(const Constant(false))();
}

/// Una spesa ricorrente: ogni quanto si ripete e quando arriva la prossima
/// copia. Le spese della ripetizione la indicano con recurrenceId; ogni
/// copia prende i dati dall'ultima di loro.
class Recurrences extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get unit => intEnum<RepeatUnit>()();
  IntColumn get every => integer().withDefault(const Constant(1))();
  /// Il giorno da cui si contano le copie: un mensile del 31 resta del 31
  /// nei mesi che lo hanno.
  DateTimeColumn get anchor => dateTime()();
  /// Quando aggiungere la prossima copia; null se non si ripete più.
  DateTimeColumn get nextDate => dateTime().nullable()();
}

/// Esercente normalizzato -> categoria, imparato da ciò che salvi.
class MerchantRules extends Table {
  TextColumn get merchantKey => text()();
  IntColumn get categoryId => integer().references(Categories, #id)();
  IntColumn get hits => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {merchantKey};
}

/// Esercente letto sullo scontrino -> nome che hai scelto al suo posto, es.
/// "CDS" -> "Famila": imparato quando correggi il nome proposto.
class MerchantAliases extends Table {
  TextColumn get fromKey => text()();
  TextColumn get name => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {fromKey};
}

/// Una pianta sull'isola (vedi docs/ISLAND.md): al massimo una per mese, nel
/// posto [slot] dell'isola del suo anno.
class Plantings extends Table {
  /// Mese come aaaamm, es. 202610: un numero non si sposta col fuso orario.
  IntColumn get month => integer()();
  /// Chiave nel catalogo (lib/island/catalog.dart), es. "olive".
  TextColumn get plant => text()();
  IntColumn get slot => integer()();
  /// La pianta regalata alla prima apertura dell'isola.
  BoolColumn get gift => boolean().withDefault(const Constant(false))();
  DateTimeColumn get plantedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {month};
}

/// I limiti che contano per l'isola in un mese: quelli alla fine del giorno 5.
class LimitSnapshots extends Table {
  /// aaaamm, come in [Plantings].
  IntColumn get month => integer()();
  /// JSON {"id categoria": centesimi}; {} se quel mese non c'erano limiti.
  TextColumn get limits => text()();

  @override
  Set<Column> get primaryKey => {month};
}

class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Spesa con categoria e conto già uniti, per le liste.
class ExpenseView {
  final Expense expense;
  final Category category;
  final Account account;
  const ExpenseView(this.expense, this.category, this.account);
}

@DriftDatabase(tables: [
  Accounts,
  Categories,
  Expenses,
  MerchantRules,
  MerchantAliases,
  Settings,
  Plantings,
  LimitSnapshots,
  Recurrences,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor, {this.clock = DateTime.now});

  /// L'ora di adesso; nei test una data fissa.
  final DateTime Function() clock;

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _seed();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) await m.addColumn(categories, categories.monthlyLimitCents);
          if (from < 3) {
            await m.createTable(plantings);
            await m.createTable(limitSnapshots);
          }
          if (from < 4) {
            await m.createTable(recurrences);
            await m.addColumn(expenses, expenses.recurrenceId);
            await m.addColumn(expenses, expenses.automatic);
          }
          if (from < 5) await m.createTable(merchantAliases);
          if (from < 6) await _addKeywords05();
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  /// Aggiunge [keywordsAdded05] alle categorie iniziali di chi aveva già
  /// l'app, senza toccare le parole che ha già. La categoria si riconosce dal
  /// nome iniziale, come in categoryLabel; se l'hai rinominata, dall'icona,
  /// purché una sola categoria attiva la usi.
  Future<void> _addKeywords05() async {
    final active = await (select(categories)..where((c) => c.archived.equals(false))).get();
    for (final MapEntry(key: name, value: words) in keywordsAdded05.entries) {
      final icon = defaultCategories.firstWhere((d) => d.name == name).icon;
      final byIcon = active.where((c) => c.icon == icon).toList();
      final target = active.where((c) => c.name == name).firstOrNull ?? (byIcon.length == 1 ? byIcon.single : null);
      if (target == null) continue;
      final have = [for (final k in target.keywords.split(',')) if (k.trim().isNotEmpty) k.trim()];
      final add = [for (final w in words) if (!have.contains(w)) w];
      if (add.isEmpty) continue;
      await (update(categories)..where((c) => c.id.equals(target.id)))
          .write(CategoriesCompanion(keywords: Value([...have, ...add].join(','))));
    }
  }

  Future<void> _seed() async {
    await batch((b) {
      b.insertAll(accounts, [
        AccountsCompanion.insert(name: 'Carta', kind: AccountKind.card, sortOrder: const Value(0)),
        AccountsCompanion.insert(name: 'Contanti', kind: AccountKind.cash, sortOrder: const Value(1)),
      ]);
      var i = 0;
      for (final c in defaultCategories) {
        b.insert(
          categories,
          CategoriesCompanion.insert(
            name: c.name,
            icon: c.icon,
            color: c.color,
            keywords: Value(c.keywords),
            sortOrder: Value(i++),
          ),
        );
      }
    });
  }

  // --- Conti e categorie ---------------------------------------------------

  Stream<List<Account>> watchAccounts() =>
      (select(accounts)..where((a) => a.archived.equals(false))..orderBy([(a) => OrderingTerm(expression: a.sortOrder)]))
          .watch();

  Stream<List<Category>> watchCategories() => (select(categories)
        ..where((c) => c.archived.equals(false))
        ..orderBy([(c) => OrderingTerm(expression: c.sortOrder)]))
      .watch();

  Future<List<Category>> allCategories() => (select(categories)
        ..where((c) => c.archived.equals(false))
        ..orderBy([(c) => OrderingTerm(expression: c.sortOrder)]))
      .get();

  Future<int> saveCategory(CategoriesCompanion c) => transaction(() async {
        // Prima di toccare un limite, i mesi dell'isola già fissati se lo
        // tengono com'era.
        await snapshotLimits();
        if (c.id.present) {
          await (update(categories)..where((t) => t.id.equals(c.id.value))).write(c);
          return c.id.value;
        }
        final maxOrder = await (selectOnly(categories)..addColumns([categories.sortOrder.max()]))
            .map((r) => r.read(categories.sortOrder.max()))
            .getSingleOrNull();
        return into(categories).insert(c.copyWith(sortOrder: Value((maxOrder ?? 0) + 1)));
      });

  Future<int> categoryExpenseCount(int id) async {
    final n = expenses.id.count();
    final q = selectOnly(expenses)
      ..addColumns([n])
      ..where(expenses.categoryId.equals(id));
    return await q.map((r) => r.read(n)).getSingle() ?? 0;
  }

  /// Elimina una categoria. Le sue spese (e gli esercenti imparati) passano
  /// a [moveTo]; senza [moveTo] la categoria deve essere vuota.
  Future<void> deleteCategory(int id, {int? moveTo}) => transaction(() async {
        await snapshotLimits();
        if (moveTo != null) {
          await (update(expenses)..where((e) => e.categoryId.equals(id)))
              .write(ExpensesCompanion(categoryId: Value(moveTo)));
          await (update(merchantRules)..where((r) => r.categoryId.equals(id)))
              .write(MerchantRulesCompanion(categoryId: Value(moveTo)));
        } else {
          await (delete(merchantRules)..where((r) => r.categoryId.equals(id))).go();
        }
        await (delete(categories)..where((c) => c.id.equals(id))).go();
        // Le sue spese ora sono in un'altra categoria: se il suo limite
        // restasse nelle copie, l'isola conterebbe il limite senza le spese.
        // Via limite e spese insieme, anche per il mese in corso.
        for (final s in await select(limitSnapshots).get()) {
          final limits = jsonDecode(s.limits) as Map<String, dynamic>;
          if (limits.remove('$id') == null) continue;
          await (update(limitSnapshots)..where((t) => t.month.equals(s.month)))
              .write(LimitSnapshotsCompanion(limits: Value(jsonEncode(limits))));
        }
      });

  Future<int> saveAccount(AccountsCompanion a) async {
    if (a.id.present) {
      await (update(accounts)..where((t) => t.id.equals(a.id.value))).write(a);
      return a.id.value;
    }
    return into(accounts).insert(a);
  }

  // --- Spese ---------------------------------------------------------------

  Stream<List<ExpenseView>> watchExpenses(DateTime from, DateTime to) {
    final q = select(expenses).join([
      innerJoin(categories, categories.id.equalsExp(expenses.categoryId)),
      innerJoin(accounts, accounts.id.equalsExp(expenses.accountId)),
    ])
      ..where(expenses.date.isBiggerOrEqualValue(from) & expenses.date.isSmallerThanValue(to))
      ..orderBy([OrderingTerm.desc(expenses.date), OrderingTerm.desc(expenses.id)]);
    return q.watch().map((rows) => [
          for (final r in rows) ExpenseView(r.readTable(expenses), r.readTable(categories), r.readTable(accounts)),
        ]);
  }

  Future<Expense?> expenseById(int id) => (select(expenses)..where((e) => e.id.equals(id))).getSingleOrNull();

  /// Le spese [ids] con categoria e conto, in ordine di data.
  Future<List<ExpenseView>> expenseViews(List<int> ids) async {
    final q = select(expenses).join([
      innerJoin(categories, categories.id.equalsExp(expenses.categoryId)),
      innerJoin(accounts, accounts.id.equalsExp(expenses.accountId)),
    ])
      ..where(expenses.id.isIn(ids))
      ..orderBy([OrderingTerm(expression: expenses.date), OrderingTerm(expression: expenses.id)]);
    return [
      for (final r in await q.get()) ExpenseView(r.readTable(expenses), r.readTable(categories), r.readTable(accounts)),
    ];
  }

  Future<int> saveExpense(ExpensesCompanion e) async {
    return transaction(() async {
      final int id;
      if (e.id.present) {
        await (update(expenses)..where((t) => t.id.equals(e.id.value))).write(e);
        id = e.id.value;
      } else {
        id = await into(expenses).insert(e);
      }
      return id;
    });
  }

  /// Speso in una categoria nel mese di [month], esclusa la spesa [exceptId].
  Future<int> categorySpent(int categoryId, DateTime month, {int? exceptId}) async {
    final total = expenses.amountCents.sum();
    final q = selectOnly(expenses)
      ..addColumns([total])
      ..where(expenses.categoryId.equals(categoryId) &
          expenses.date.isBiggerOrEqualValue(DateTime(month.year, month.month)) &
          expenses.date.isSmallerThanValue(DateTime(month.year, month.month + 1)) &
          (exceptId == null ? const Constant(true) : expenses.id.equals(exceptId).not()));
    return await q.map((r) => r.read(total)).getSingle() ?? 0;
  }

  Future<void> deleteExpense(int id) => (delete(expenses)..where((e) => e.id.equals(id))).go();

  Future<Set<String>> receiptPaths() async {
    final q = selectOnly(expenses)
      ..addColumns([expenses.receiptPath])
      ..where(expenses.receiptPath.isNotNull());
    return (await q.map((r) => r.read(expenses.receiptPath)!).get()).toSet();
  }

  /// Reinserisce una spesa appena eliminata (per "Annulla").
  Future<void> restoreExpense(Expense e) => into(expenses).insert(e);

  /// Gli esercenti usati, dal più recente: per il completamento automatico
  /// e per riproporre il nome che hai usato l'ultima volta.
  Future<List<String>> recentMerchants({int limit = 200}) async {
    final last = expenses.date.max();
    final q = selectOnly(expenses)
      ..addColumns([expenses.merchant, last])
      ..where(expenses.merchant.equals('').not())
      ..groupBy([expenses.merchant])
      ..orderBy([OrderingTerm.desc(last)])
      ..limit(limit);
    return q.map((r) => r.read(expenses.merchant)!).get();
  }

  // --- Regole esercente -> categoria ---------------------------------------

  Future<Map<String, int>> loadMerchantRules() async {
    final rows = await select(merchantRules).get();
    return {for (final r in rows) r.merchantKey: r.categoryId};
  }

  Future<void> learnMerchant(String merchantKey, int categoryId) async {
    if (merchantKey.isEmpty) return;
    final existing =
        await (select(merchantRules)..where((r) => r.merchantKey.equals(merchantKey))).getSingleOrNull();
    if (existing == null) {
      await into(merchantRules).insert(MerchantRulesCompanion.insert(merchantKey: merchantKey, categoryId: categoryId));
    } else {
      await (update(merchantRules)..where((r) => r.merchantKey.equals(merchantKey))).write(MerchantRulesCompanion(
        categoryId: Value(categoryId),
        hits: Value(existing.categoryId == categoryId ? existing.hits + 1 : 1),
        updatedAt: Value(DateTime.now()),
      ));
    }
  }

  /// Chiave dell'esercente letto -> nome che hai scelto al suo posto.
  Future<Map<String, String>> loadMerchantAliases() async {
    final rows = await select(merchantAliases).get();
    return {for (final r in rows) r.fromKey: r.name};
  }

  /// La prossima volta che uno scontrino dice [fromKey], proponi [name].
  Future<void> learnMerchantAlias(String fromKey, String name) async {
    if (fromKey.isEmpty || name.trim().isEmpty) return;
    await into(merchantAliases).insertOnConflictUpdate(
      MerchantAliasesCompanion.insert(fromKey: fromKey, name: name.trim(), updatedAt: Value(clock())),
    );
  }

  Future<void> forgetMerchantAlias(String fromKey) =>
      (delete(merchantAliases)..where((a) => a.fromKey.equals(fromKey))).go();

  // --- A questo ritmo (lib/data/forecast.dart) ------------------------------

  /// Quello che serve alla previsione del mese di [today]: le spese dei 12
  /// mesi prima e di questo, la prima spesa registrata e le copie ricorrenti
  /// ancora da aggiungere entro fine mese. Si aggiorna quando cambiano le spese.
  Stream<ForecastInput> watchForecastInput(DateTime today) {
    final from = DateTime(today.year, today.month - forecastMaxHistory);
    final monthEnd = DateTime(today.year, today.month + 1);
    final q = selectOnly(expenses)
      ..addColumns([expenses.date, expenses.categoryId, expenses.amountCents, expenses.recurrenceId])
      ..where(expenses.date.isBiggerOrEqualValue(from) & expenses.date.isSmallerThanValue(monthEnd));
    return q.watch().asyncMap((rows) async {
      final facts = [
        for (final r in rows)
          SpendFact(
            r.read(expenses.date)!,
            r.read(expenses.categoryId)!,
            r.read(expenses.amountCents)!,
            recurring: r.read(expenses.recurrenceId) != null,
          ),
      ];
      return ForecastInput(facts, await firstExpenseDate(), await plannedCopies(today, monthEnd));
    });
  }

  /// Le copie ricorrenti che l'app aggiungerà dopo [after] e prima di [until].
  Future<List<PlannedCopy>> plannedCopies(DateTime after, DateTime until) async {
    final active = await (select(recurrences)
          ..where((r) => r.nextDate.isNotNull() & r.nextDate.isSmallerThanValue(until)))
        .get();
    final out = <PlannedCopy>[];
    for (final r in active) {
      final template = await latestOfRecurrence(r.id);
      if (template == null) continue;
      final repeat = Repeat(r.unit, r.every);
      for (var next = r.nextDate!; next.isBefore(until); next = repeat.firstAfter(r.anchor, next)) {
        if (next.isAfter(after)) out.add(PlannedCopy(next, template.categoryId, template.amountCents));
      }
    }
    return out;
  }

  // --- Isola (docs/ISLAND.md) ---------------------------------------------

  /// I limiti di adesso: id categoria → centesimi.
  Future<Map<int, int>> currentLimits() async {
    final rows = await (select(categories)
          ..where((c) => c.archived.equals(false) & c.monthlyLimitCents.isNotNull()))
        .get();
    return {for (final c in rows) c.id: c.monthlyLimitCents!};
  }

  /// Copia i limiti di ogni mese dell'isola che ha passato il giorno 5 e non
  /// ne ha ancora una copia. I limiti cambiano solo da qui (saveCategory,
  /// deleteCategory, che la chiamano prima di scrivere): così la copia di un
  /// mese è sempre quella della fine del 5, anche se l'app quel giorno non
  /// era aperta.
  Future<void> snapshotLimits() async {
    final start = int.tryParse(await setting(islandStartSetting) ?? '');
    if (start == null) return;
    final now = clock();
    final have = {for (final s in await select(limitSnapshots).get()) s.month};
    final missing = [
      for (final m in monthsBetween(start, monthKey(now)))
        if (!have.contains(m) && !now.isBefore(limitsFixedAt(m))) m,
    ];
    if (missing.isEmpty) return;
    final limits = jsonEncode({for (final e in (await currentLimits()).entries) '${e.key}': e.value});
    await batch((b) {
      for (final m in missing) {
        b.insert(limitSnapshots, LimitSnapshotsCompanion.insert(month: Value(m), limits: limits),
            mode: InsertMode.insertOrIgnore);
      }
    });
  }

  /// Le copie dei limiti, per mese.
  Future<Map<int, Map<int, int>>> limitSnapshotsByMonth() async => {
        for (final s in await select(limitSnapshots).get())
          s.month: {
            for (final e in (jsonDecode(s.limits) as Map<String, dynamic>).entries)
              int.parse(e.key): (e.value as num).toInt(),
          },
      };

  /// Le spese da [from] in poi, ridotte a data, categoria, importo e se le
  /// ha aggiunte l'app, in ordine di data.
  Future<List<ExpenseFact>> expenseFactsSince(DateTime from) async {
    final q = selectOnly(expenses)
      ..addColumns([expenses.date, expenses.categoryId, expenses.amountCents, expenses.automatic])
      ..where(expenses.date.isBiggerOrEqualValue(from))
      ..orderBy([OrderingTerm(expression: expenses.date)]);
    return q
        .map((r) => ExpenseFact(
              r.read(expenses.date)!,
              r.read(expenses.categoryId)!,
              r.read(expenses.amountCents)!,
              automatic: r.read(expenses.automatic)!,
            ))
        .get();
  }

  /// La data della prima spesa registrata (non aggiunta dall'app), null se
  /// non ce ne sono.
  Future<DateTime?> firstExpenseDate() async {
    final first = expenses.date.min();
    return (selectOnly(expenses)
          ..addColumns([first])
          ..where(expenses.automatic.equals(false)))
        .map((r) => r.read(first))
        .getSingle();
  }

  Future<List<Planting>> allPlantings() =>
      (select(plantings)..orderBy([(p) => OrderingTerm(expression: p.month)])).get();

  Future<void> addPlanting(PlantingsCompanion p) => into(plantings).insert(p);

  // --- Spese ricorrenti ---------------------------------------------------

  Future<Recurrence?> recurrenceById(int id) =>
      (select(recurrences)..where((r) => r.id.equals(id))).getSingleOrNull();

  /// L'ultima spesa della ripetizione [id]: quella che la prossima copia ripete.
  Future<Expense?> latestOfRecurrence(int id) => (select(expenses)
        ..where((e) => e.recurrenceId.equals(id))
        ..orderBy([(e) => OrderingTerm.desc(e.date), (e) => OrderingTerm.desc(e.id)])
        ..limit(1))
      .getSingleOrNull();

  Future<int> recurrenceExpenseCount(int id) async {
    final n = expenses.id.count();
    final q = selectOnly(expenses)
      ..addColumns([n])
      ..where(expenses.recurrenceId.equals(id));
    return await q.map((r) => r.read(n)).getSingle() ?? 0;
  }

  /// Mette, cambia o toglie (con null) la ripetizione della spesa
  /// [expenseId]. Mai copie nel passato: la prossima arriva dopo oggi. Se
  /// la ripetizione resta com'era non cambia nulla, nemmeno la prossima data.
  Future<void> setRepeat(int expenseId, Repeat? repeat) => transaction(() async {
        final e = await expenseById(expenseId);
        if (e == null) return;
        final rec = e.recurrenceId == null ? null : await recurrenceById(e.recurrenceId!);
        if (repeat == null) {
          if (rec != null) await stopRecurrence(rec.id);
          return;
        }
        if (rec != null && rec.nextDate != null && Repeat(rec.unit, rec.every) == repeat) return;
        // Si conta dall'ultima spesa della ripetizione (o da questa, se è nuova).
        final anchor = (rec == null ? null : await latestOfRecurrence(rec.id))?.date ?? e.date;
        final next = repeat.firstAfter(anchor, clock());
        if (rec == null) {
          final id = await into(recurrences).insert(RecurrencesCompanion.insert(
            unit: repeat.unit,
            every: Value(repeat.every),
            anchor: anchor,
            nextDate: Value(next),
          ));
          await (update(expenses)..where((t) => t.id.equals(e.id))).write(ExpensesCompanion(recurrenceId: Value(id)));
        } else {
          await (update(recurrences)..where((t) => t.id.equals(rec.id))).write(RecurrencesCompanion(
            unit: Value(repeat.unit),
            every: Value(repeat.every),
            anchor: Value(anchor),
            nextDate: Value(next),
          ));
        }
      });

  /// Non aggiunge più copie della ripetizione [id]; le spese già fatte
  /// restano. Restituisce la prossima data che aveva, per "Annulla".
  Future<DateTime?> stopRecurrence(int id) async {
    final rec = await recurrenceById(id);
    await (update(recurrences)..where((t) => t.id.equals(id)))
        .write(const RecurrencesCompanion(nextDate: Value(null)));
    return rec?.nextDate;
  }

  /// Riprende la ripetizione [id] fermata da [stopRecurrence].
  Future<void> resumeRecurrence(int id, DateTime next) =>
      (update(recurrences)..where((t) => t.id.equals(id))).write(RecurrencesCompanion(nextDate: Value(next)));

  /// Aggiunge le copie delle spese ricorrenti arrivate al loro giorno, fino
  /// a oggi compreso ([clock]), anche più d'una per ripetizione se l'app è
  /// rimasta chiusa. Ogni copia ripete l'ultima spesa della ripetizione,
  /// senza foto. Una ripetizione senza più spese si ferma. Restituisce gli
  /// id delle copie.
  Future<List<int>> addDueRecurring() => transaction(() async {
        final now = clock();
        final tomorrow = DateTime(now.year, now.month, now.day + 1);
        final due = await (select(recurrences)
              ..where((r) => r.nextDate.isNotNull() & r.nextDate.isSmallerThanValue(tomorrow)))
            .get();
        final added = <int>[];
        for (final r in due) {
          final repeat = Repeat(r.unit, r.every);
          final template = await latestOfRecurrence(r.id);
          var next = r.nextDate!;
          while (template != null && next.isBefore(tomorrow)) {
            added.add(await into(expenses).insert(ExpensesCompanion.insert(
              amountCents: template.amountCents,
              date: next,
              merchant: Value(template.merchant),
              categoryId: template.categoryId,
              accountId: template.accountId,
              note: Value(template.note),
              recurrenceId: Value(r.id),
              automatic: const Value(true),
            )));
            next = repeat.firstAfter(r.anchor, next);
          }
          await (update(recurrences)..where((t) => t.id.equals(r.id)))
              .write(RecurrencesCompanion(nextDate: Value(template == null ? null : next)));
        }
        return added;
      });

  // --- Impostazioni --------------------------------------------------------

  Future<String?> setting(String key) async =>
      (await (select(settings)..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<void> setSetting(String key, String value) =>
      into(settings).insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
}

/// Primo mese della prima isola (aaaamm) e mese regalato, se c'è.
const islandStartSetting = 'island_start';
const islandGiftSetting = 'island_gift';

/// Il database dell'app (documenti/spese.sqlite), cifrato con la chiave
/// dei dati. Si apre solo quando [key] è pronta, cioè dopo lo sblocco: le
/// query fatte prima aspettano.
///
/// Un database ancora in chiaro (0.3.4 e prima) viene cifrato qui, la prima
/// volta. Con [keyIsNew] (chiave appena creata alla prima configurazione) un
/// database che la chiave non apre viene spostato da parte invece di
/// bloccare l'app.
QueryExecutor openEncryptedDatabase(Future<DataKey> key, {required bool Function() keyIsNew}) =>
    DatabaseConnection.delayed(Future(() async {
      final passphrase = (await key).databasePassphrase;
      final file = File(p.join((await getApplicationDocumentsDirectory()).path, 'spese.sqlite'));
      final tmp = (await getTemporaryDirectory()).path;
      if (!await encryptDatabaseInPlace(file, passphrase, tempDirectory: tmp) && keyIsNew()) {
        await moveAsideIfUnreadable(file, passphrase);
      }
      return driftDatabase(name: 'spese', native: DriftNativeOptions(setup: _keySetup(passphrase)));
    }));

/// Fuori da [openEncryptedDatabase] perché la funzione passa all'isolate del
/// database: deve portarsi dietro solo la passphrase.
void Function(CommonDatabase) _keySetup(String passphrase) => (db) => db.execute(pragmaKey(passphrase));

class DefaultCategory {
  final String name;
  final String icon;
  final int color;
  final String keywords;
  const DefaultCategory(this.name, this.icon, this.color, this.keywords);
}

/// Categorie iniziali. Le parole chiave coprono scontrini italiani e inglesi.
const defaultCategories = [
  DefaultCategory('Spesa', 'cart', 0xFF2E7D32,
      'supermercato,supermarket,market,alimentari,conad,coop,esselunga,lidl,eurospin,carrefour,despar,'
      'interspar,penny,aldi,md,todis,famila,pam,simply,tigre,crai,sigma,decò,iper,ipercoop,bennet,'
      'grocery,mart,minimarket,hypermarket,tesco,aeon,giant,mydin,lotus,99 speedmart,fresh,frutta,verdura,'
      'macelleria,panificio,forno,salumeria,pescheria,mercato'),
  DefaultCategory('Ristoranti e bar', 'restaurant', 0xFFE65100,
      'ristorante,trattoria,osteria,pizzeria,bar,caffè,caffe,cafe,café,pasticceria,gelateria,pub,birreria,'
      'paninoteca,rosticceria,kebab,sushi,mcdonald,burger king,kfc,starbucks,autogrill,restaurant,'
      'restoran,bistro,coffee,kopitiam,food,makan,mamak,bakery,tavola calda,coperto'),
  DefaultCategory('Trasporti', 'car', 0xFF1565C0,
      'carburante,benzina,gasolio,diesel,eni,agip,q8,esso,tamoil,shell,totalerg,erg,'
      'autostrada,autostrade,pedaggio,telepass,parcheggio,parking,trenitalia,italo,atac,gtt,'
      'taxi,uber,bus,metro,biglietto,fuel,petrol,petronas,caltex,toll,grab,officina,gommista,meccanico,bollo,'
      'aci,assicurazione,rc auto,enilive'),
  DefaultCategory('Casa e bollette', 'home', 0xFF6A1B9A,
      'enel,hera,a2a,iren,acea,edison,gas,luce,acqua,bolletta,affitto,condominio,tim,vodafone,'
      'windtre,iliad,fastweb,internet,ikea,leroy merlin,brico,ferramenta,hardware,electric,utility,plenitude'),
  DefaultCategory('Salute', 'health', 0xFFC62828,
      'farmacia,parafarmacia,pharmacy,ospedale,medico,dentist,ottica,ottico,analisi,ticket,'
      'clinica,poliambulatorio,guardian,watsons,clinic'),
  DefaultCategory('Shopping', 'bag', 0xFFAD1457,
      'abbigliamento,scarpe,calzature,zara,h&m,decathlon,mediaworld,unieuro,euronics,amazon,'
      'libreria,feltrinelli,mondadori,profumeria,sephora,douglas,stationery,book,fashion,shoes,'
      'electronics,mall,store,boutique,ovs'),
  DefaultCategory('Svago', 'movie', 0xFF00838F,
      'cinema,teatro,museo,concerto,palestra,gym,piscina,netflix,spotify,steam,playstation,'
      'giochi,lotto,tabacchi,viaggio,hotel,albergo,b&b,airbnb,booking,ticketone'),
  DefaultCategory('Altro', 'other', 0xFF546E7A, 'barbiere,parrucchiere,lavanderia,poste,regalo'),
];

/// Le parole chiave aggiunte alle categorie iniziali nella 0.5. Chi installa
/// l'app le trova già in [defaultCategories]; chi l'aveva le riceve passando
/// allo schema 6 ([AppDatabase._addKeywords05]).
const keywordsAdded05 = {
  'Spesa': ['mercato'],
  'Trasporti': ['officina', 'gommista', 'meccanico', 'bollo', 'aci', 'assicurazione', 'rc auto', 'enilive'],
  'Casa e bollette': ['plenitude'],
  // «dentist» trova anche «dentistico»; «dentista» resta, non fa danni.
  'Salute': ['dentist'],
  'Shopping': ['ovs'],
  'Svago': ['ticketone'],
  'Altro': ['barbiere', 'parrucchiere', 'lavanderia', 'poste', 'regalo'],
};
