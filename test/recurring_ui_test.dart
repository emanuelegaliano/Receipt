import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_app/app_services.dart';
import 'package:receipt_app/art/daily_art.dart';
import 'package:receipt_app/data/database.dart';
import 'package:receipt_app/data/photos.dart';
import 'package:receipt_app/island/island_service.dart';
import 'package:receipt_app/l10n/app_localizations.dart';
import 'package:receipt_app/security/app_lock.dart';
import 'package:receipt_app/security/vault.dart';
import 'package:receipt_app/ui/expense_form_screen.dart';
import 'package:receipt_app/ui/repeat_ui.dart';
import 'package:receipt_app/update/updater.dart';

/// Le spese ricorrenti nel modulo: la riga "Ripeti", la scelta
/// personalizzata e la domanda quando si elimina. Il resto (date, copie,
/// isola) è in recurring_test.dart. Il database usa l'ora vera, come il modulo.
void main() {
  final today = DateTime.now();
  final noon = DateTime(today.year, today.month, today.day, 12);
  late AppDatabase db;
  late IslandService island;
  late int cat, card;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    island = IslandService(db);
    await db.setSetting('update_check', 'off');
    await db.setSetting('daily_art', 'off');
    cat = (await db.allCategories()).first.id;
    card = (await db.watchAccounts().first).first.id;
  });

  Future<int> add(DateTime d, {String merchant = 'Netflix', int? recurrenceId, bool automatic = false}) =>
      db.saveExpense(ExpensesCompanion.insert(
        amountCents: 1399,
        date: d,
        merchant: Value(merchant),
        categoryId: cat,
        accountId: card,
        recurrenceId: Value(recurrenceId),
        automatic: Value(automatic),
      ));

  /// Il database lavora anche fuori dal tempo finto del test: si lascia
  /// correre un attimo il tempo vero tra un frame e l'altro.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 2; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
    }
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1080, 4800);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppServices(
        db: db,
        month: ValueNotifier(monthOf(today)),
        appearance: ValueNotifier(const AppearanceSettings(language: 'it')),
        lock: AppLock(),
        photos: ReceiptPhotos(Future.value(DataKey.random())),
        scanner: () => throw UnimplementedError(),
        updater: Updater(),
        art: DailyArt(db),
        island: island,
        child: MaterialApp(
          locale: const Locale('it'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: home,
        ),
      ),
    );
    await settle(tester);
  }

  /// Una pagina con un pulsante che apre il modulo (che poi si chiude da solo).
  Widget opener({int? expenseId}) => Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () =>
                  Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ExpenseFormScreen(expenseId: expenseId))),
              child: const Text('apri'),
            ),
          ),
        ),
      );

  Future<void> openForm(WidgetTester tester, {int? expenseId}) async {
    await pump(tester, opener(expenseId: expenseId));
    await tester.tap(find.text('apri'));
    await settle(tester);
  }

  Future<void> finish(WidgetTester tester) async {
    island.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  }

  Finder row() => find.byType(RepeatRow);
  Finder inRow(String text) => find.descendant(of: row(), matching: find.text(text));

  testWidgets('nel modulo "Ripeti" → Ogni mese: la riga si colora, dice la prossima e la spesa si ripete', (tester) async {
    await openForm(tester);
    await tester.enterText(find.byType(TextFormField).first, '13,99');
    await tester.enterText(find.byType(TextFormField).at(1), 'Netflix');
    await tester.tap(find.byType(ChoiceChip).first);
    expect(inRow('Ripeti'), findsOneWidget);
    expect(tester.widget<ListTile>(find.descendant(of: row(), matching: find.byType(ListTile))).tileColor, isNull);

    await tester.tap(row());
    await settle(tester);
    for (final option in ['Non si ripete', 'Ogni giorno', 'Ogni settimana', 'Ogni mese', 'Personalizzato…']) {
      expect(find.text(option), findsOneWidget, reason: option);
    }
    await tester.tap(find.text('Ogni mese'));
    await settle(tester);

    expect(inRow('Ogni mese'), findsOneWidget);
    final next = Repeat.monthly.firstAfter(noon, today);
    expect(find.descendant(of: row(), matching: find.textContaining('Prossima: ')), findsOneWidget);
    expect(find.descendant(of: row(), matching: find.textContaining(' ${next.day} ')), findsOneWidget);
    expect(tester.widget<ListTile>(find.descendant(of: row(), matching: find.byType(ListTile))).tileColor, isNotNull);

    await tester.tap(find.text('Salva'));
    await settle(tester);
    final e = (await tester.runAsync(() => db.select(db.expenses).get()))!.single;
    final rec = (await tester.runAsync(() => db.recurrenceById(e.recurrenceId!)))!;
    expect((e.merchant, e.amountCents, e.automatic), ('Netflix', 1399, false));
    expect((rec.unit, rec.every, rec.nextDate), (RepeatUnit.month, 1, next));
    await finish(tester);
  });

  testWidgets('"Personalizzato…": ogni 2 settimane, poi la scelta resta nel foglio', (tester) async {
    await openForm(tester);
    await tester.tap(row());
    await settle(tester);
    await tester.tap(find.text('Personalizzato…'));
    await settle(tester);

    expect(find.text('Ripeti ogni'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'mese'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'mese')).selected, isTrue);
    final before = Repeat.monthly.firstAfter(noon, today);
    expect(find.textContaining('Prossima: '), findsOneWidget);

    await tester.tap(find.byTooltip('Uno in più'));
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'mesi'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'settimane'));
    await tester.pump();
    final after = const Repeat(RepeatUnit.week, 2).firstAfter(noon, today);
    expect(after.isBefore(before), isTrue);
    expect(find.textContaining(' ${after.day} '), findsOneWidget, reason: 'la prossima cambia subito');
    await tester.tap(find.text('Fatto'));
    await settle(tester);
    expect(inRow('Ogni 2 settimane'), findsOneWidget);

    await tester.tap(row());
    await settle(tester);
    final custom = find.descendant(of: find.byType(BottomSheet), matching: find.widgetWithText(ListTile, 'Ogni 2 settimane'));
    expect(custom, findsOneWidget);
    expect(tester.widget<ListTile>(custom).selected, isTrue);
    await tester.tap(find.text('Ogni settimana'));
    await settle(tester);
    expect(inRow('Ogni settimana'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('eliminarla dal modulo chiede "Solo questa" o "Anche le prossime"', (tester) async {
    final first = (await tester.runAsync(() => add(noon.subtract(const Duration(days: 31)))))!;
    await tester.runAsync(() => db.setRepeat(first, Repeat.monthly));
    final recId = (await tester.runAsync(() => db.expenseById(first)))!.recurrenceId!;
    final copy = (await tester.runAsync(() => add(noon, recurrenceId: recId, automatic: true)))!;

    await openForm(tester, expenseId: copy);
    await tester.tap(find.byTooltip('Elimina'));
    await settle(tester);
    expect(find.text('Netflix si ripete ogni mese.'), findsOneWidget);
    expect(find.text('Annulla'), findsOneWidget);
    expect(find.text('Anche le prossime'), findsOneWidget);
    await tester.tap(find.text('Solo questa'));
    await settle(tester);
    expect(await tester.runAsync(() => db.expenseById(copy)), isNull);
    expect((await tester.runAsync(() => db.recurrenceById(recId)))!.nextDate, isNotNull, reason: 'la ripetizione continua');
    await finish(tester);
  });
}
