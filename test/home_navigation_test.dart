import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_app/app_services.dart';
import 'package:receipt_app/art/daily_art.dart';
import 'package:receipt_app/data/database.dart';
import 'package:receipt_app/data/demo_data.dart';
import 'package:receipt_app/data/photos.dart';
import 'package:receipt_app/island/island_service.dart';
import 'package:receipt_app/l10n/app_localizations.dart';
import 'package:receipt_app/security/app_lock.dart';
import 'package:receipt_app/security/vault.dart';
import 'package:receipt_app/ui/categories_screen.dart';
import 'package:receipt_app/ui/dashboard_screen.dart';
import 'package:receipt_app/ui/expense_form_screen.dart';
import 'package:receipt_app/ui/expenses_screen.dart';
import 'package:receipt_app/ui/floating_bar.dart';
import 'package:receipt_app/ui/floating_top_bar.dart';
import 'package:receipt_app/ui/home_shell.dart';
import 'package:receipt_app/ui/trends_screen.dart';
import 'package:receipt_app/ui/widgets.dart';
import 'package:receipt_app/update/updater.dart';

/// La home senza la scheda Movimenti: i movimenti si aprono da "Vedi tutti"
/// o toccando una categoria nel Riepilogo.
void main() {
  final now = DateTime(2026, 11, 29, 20);
  late AppDatabase db;
  late IslandService island;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(), clock: () => now);
    island = IslandService(db);
    // Già risposto alle domande della prima apertura.
    await db.setSetting('update_check', 'off');
    await db.setSetting('daily_art', 'off');
    await loadDemoData(db, DateTime(2026, 11));
  });

  Future<void> pumpHome(WidgetTester tester, {Size size = const Size(1080, 4800)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppServices(
        db: db,
        month: ValueNotifier(monthOf(now)),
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
          home: const HomeShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    island.dispose();
    await tester.pumpWidget(const SizedBox());
    // Le query in ascolto del Riepilogo si chiudono con un timer: chiuso nel
    // tempo finto del test, il database aspetterebbe per sempre.
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  }

  Finder dashboardScroll() => find.descendant(of: find.byType(DashboardScreen), matching: find.byType(Scrollable)).first;
  Finder tilesInList() => find.descendant(of: find.byType(ExpensesScreen), matching: find.byType(ExpenseTile));
  Finder appBarTitle(String text) => find.descendant(of: find.byType(AppBar), matching: find.text(text));
  Finder tab(String label) => find.descendant(of: find.byType(FloatingNavBar), matching: find.text(label));

  testWidgets('nella barra Riepilogo, Andamento e Categorie; "Vedi tutti" apre i movimenti e si torna indietro', (tester) async {
    await pumpHome(tester);
    for (final label in ['Riepilogo', 'Andamento', 'Categorie']) {
      expect(tab(label), findsOneWidget);
    }
    expect(tab('Movimenti'), findsNothing);

    await tester.scrollUntilVisible(find.text('Vedi tutti'), 300, scrollable: dashboardScroll());
    await tester.tap(find.text('Vedi tutti'));
    await tester.pumpAndSettle();
    expect(appBarTitle('Movimenti'), findsOneWidget);
    expect(tilesInList(), findsWidgets);
    expect(find.byType(FloatingNavBar), findsNothing, reason: 'una pagina, non una scheda');
    // Indietro in un cerchio sospeso; senza quadro la "i" non c'è e non resta
    // una capsula vuota a destra.
    final bar = find.descendant(of: find.byType(ExpensesScreen), matching: find.byType(FloatingAppBar));
    expect(find.descendant(of: bar, matching: find.byType(FloatingActions)), findsOneWidget);
    final circle = find.ancestor(of: find.byType(BackButton), matching: find.byType(FloatingActions));
    expect(tester.getSize(circle), const Size(48, 48));
    // Le spese di ogni giorno in una card.
    expect(find.ancestor(of: tilesInList().first, matching: find.byType(Card)), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(ExpensesScreen), findsNothing);
    expect(find.byType(FloatingNavBar), findsOneWidget);
    await finish(tester);
  });

  testWidgets('la previsione e "Quando spendi" stanno in Andamento, non nel Riepilogo', (tester) async {
    await pumpHome(tester);
    expect(find.text('A questo ritmo', skipOffstage: false), findsOneWidget, reason: 'solo nella scheda nascosta');
    expect(find.descendant(of: find.byType(DashboardScreen), matching: find.textContaining('A questo ritmo')), findsNothing);
    expect(find.descendant(of: find.byType(DashboardScreen), matching: find.text('Quando spendi')), findsNothing);

    await tester.tap(tab('Andamento'));
    await tester.pumpAndSettle();
    final trends = find.byType(TrendsScreen);
    expect(find.descendant(of: trends, matching: find.text('A questo ritmo')), findsOneWidget);
    expect(find.descendant(of: trends, matching: find.textContaining('A fine mese circa')), findsOneWidget);
    expect(find.descendant(of: trends, matching: find.text('Per restare nei limiti')), findsOneWidget);
    expect(find.descendant(of: trends, matching: find.text('Quando spendi')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('toccando una categoria si vedono solo le sue spese del mese', (tester) async {
    await pumpHome(tester);
    // Nel mese della demo, Spesa: Esselunga (due volte), Lidl, Conad, Mercato rionale.
    await tester.tap(find.widgetWithText(InkWell, 'Spesa').first);
    await tester.pumpAndSettle();
    expect(appBarTitle('Spesa'), findsOneWidget);
    expect(tilesInList(), findsNWidgets(5));
    for (final merchant in ['Lidl', 'Conad', 'Mercato rionale']) {
      expect(find.descendant(of: find.byType(ExpensesScreen), matching: find.text(merchant)), findsOneWidget);
    }
    expect(find.descendant(of: find.byType(ExpensesScreen), matching: find.text('Bar Centrale')), findsNothing);
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Spesa')).selected, isTrue);

    // Tolto il filtro, tutti i movimenti del mese.
    await tester.tap(find.widgetWithText(FilterChip, 'Spesa'));
    await tester.pumpAndSettle();
    expect(appBarTitle('Movimenti'), findsOneWidget);
    expect(tilesInList().evaluate().length, greaterThan(5));
    await finish(tester);
  });

  testWidgets('una categoria con il limite ma senza spese: filtro visibile, nessun risultato', (tester) async {
    await tester.runAsync(() async {
      await db.saveCategory(
        CategoriesCompanion.insert(name: 'Vuota', icon: 'other', color: 0, monthlyLimitCents: const Value(5000)),
      );
    });
    await pumpHome(tester);
    await tester.scrollUntilVisible(find.widgetWithText(InkWell, 'Vuota'), 300, scrollable: dashboardScroll());
    // Ancora un po', che non resti sotto la barra.
    await tester.drag(dashboardScroll(), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(InkWell, 'Vuota'));
    await tester.pumpAndSettle();
    expect(appBarTitle('Vuota'), findsOneWidget);
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Vuota')).selected, isTrue);
    expect(tilesInList(), findsNothing);
    expect(find.text('Nessun risultato'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('la barra sospesa: la scheda scelta è segnata', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpHome(tester);
    void selected(String label, bool yes) =>
        expect(tester.getSemantics(tab(label)), isSemantics(isSelected: yes, isButton: true, hasTapAction: true), reason: label);
    selected('Riepilogo', true);
    selected('Andamento', false);

    await tester.tap(tab('Categorie'));
    await tester.pumpAndSettle();
    selected('Categorie', true);
    selected('Riepilogo', false);
    expect(appBarTitle('Categorie'), findsOneWidget);

    semantics.dispose();
    await finish(tester);
  });

  testWidgets('il + apre il suo menu: prima le icone, poi le scritte; si chiude con la × e indietro', (tester) async {
    await pumpHome(tester);
    double fade(Finder of) => tester.widget<FadeTransition>(find.ancestor(of: of, matching: find.byType(FadeTransition)).first).opacity.value;

    await tester.tap(find.byTooltip('Aggiungi'));
    // Un fotogramma per la foto della pagina (il vetro del menu), uno per aprirlo.
    await tester.pump();
    await tester.pump();
    // A 70 ms dei 250 dell'apertura: il cerchio della fotocamera c'è già, la sua scritta non ancora.
    await tester.pump(const Duration(milliseconds: 70));
    expect(fade(find.byIcon(Icons.photo_camera_outlined)), greaterThan(0.5));
    expect(fade(find.text('Fotografa uno scontrino')), 0);
    await tester.pumpAndSettle();
    for (final label in ['Fotografa uno scontrino', 'Scegli dalla galleria', 'Inserisci a mano']) {
      expect(fade(find.text(label)), 1, reason: label);
    }

    // La × al posto del + chiude.
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    expect(find.text('Inserisci a mano'), findsNothing);

    // Anche indietro.
    await tester.tap(find.byTooltip('Aggiungi'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Inserisci a mano'), findsNothing);
    expect(find.byType(FloatingNavBar), findsOneWidget);

    // Una scelta chiude il menu e fa la sua cosa.
    await tester.tap(find.byTooltip('Aggiungi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inserisci a mano'));
    await tester.pumpAndSettle();
    // Il modulo legge le categorie dal database: lasciamo finire la lettura vera.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byType(ExpenseFormScreen), findsOneWidget);
    expect(find.text('Fotografa uno scontrino'), findsNothing);
    // Il modulo comincia sotto la barra in alto, non ci finisce sotto.
    final formBar = find.descendant(of: find.byType(ExpenseFormScreen), matching: find.byType(AppBar));
    final formList = find.descendant(of: find.byType(ExpenseFormScreen), matching: find.byType(ListView)).first;
    expect((tester.widget<ListView>(formList).padding! as EdgeInsets).top, greaterThanOrEqualTo(tester.getBottomLeft(formBar).dy));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ExpenseFormScreen), findsNothing);
    await finish(tester);
  });


  testWidgets('in cima e in fondo alle tre schede resta lo spazio delle barre: le card non ci finiscono sotto', (tester) async {
    // Un telefono normale, 360 x 640.
    await pumpHome(tester, size: const Size(1080, 1920));
    final barTop = tester.getTopLeft(find.byType(FloatingNavBar)).dy;
    expect(barTop, lessThan(640 - FloatingNavBar.height), reason: 'staccata dal fondo');
    for (final (label, screen) in [('Riepilogo', DashboardScreen), ('Andamento', TrendsScreen), ('Categorie', CategoriesScreen)]) {
      await tester.tap(tab(label));
      await tester.pumpAndSettle();
      final list = tester.widget<ListView>(find.descendant(of: find.byType(screen), matching: find.byType(ListView)).first);
      expect((list.padding! as EdgeInsets).bottom, greaterThanOrEqualTo(640 - barTop + 8), reason: label);
      // In cima lo stesso con la barra in alto: il contenuto parte sotto il titolo e ci scorre sotto, sfumando.
      final appBar = find.descendant(of: find.byType(screen), matching: find.byType(AppBar));
      expect((list.padding! as EdgeInsets).top, greaterThanOrEqualTo(tester.getBottomLeft(appBar).dy), reason: label);
      expect(tester.widget<Scaffold>(find.ancestor(of: appBar, matching: find.byType(Scaffold)).first).extendBodyBehindAppBar, isTrue);
      expect(find.ancestor(of: find.byType(ListView).first, matching: find.byType(EdgeFade)), findsWidgets);
    }
    await finish(tester);
  });
}
