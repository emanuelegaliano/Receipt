import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_app/ui/add_menu.dart';
import 'package:receipt_app/ui/app_theme.dart';
import 'package:receipt_app/ui/floating_bar.dart';
import 'package:receipt_app/ui/floating_sheet.dart';
import 'package:receipt_app/ui/floating_top_bar.dart';
import 'package:receipt_app/ui/glass.dart';

/// I pezzi sospesi del nuovo aspetto: i fogli dal basso staccati dai bordi, la
/// barra in alto delle pagine che si aprono sopra, le card e i campi del tema.
void main() {
  const screen = Size(400, 800);
  const gestures = 24.0;

  Future<BuildContext> pumpApp(WidgetTester tester, {Brightness brightness = Brightness.light}) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: gestures);
    addTearDown(tester.view.reset);
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      theme: appTheme(const Color(0xFF2E7D32), brightness),
      home: Builder(builder: (context) {
        ctx = context;
        return const Scaffold(body: SizedBox.expand());
      }),
    ));
    return ctx;
  }

  testWidgets('il foglio dal basso è staccato dai bordi e sopra la barra dei gesti; il trattino lo chiude', (tester) async {
    final context = await pumpApp(tester);
    showFloatingSheet<void>(context: context, builder: (_) => const ListTile(title: Text('Ogni 2 settimane')));
    await tester.pumpAndSettle();

    final card = find.descendant(of: find.byType(FloatingSheet), matching: find.byType(GlassSurface));
    final rect = tester.getRect(card);
    expect(rect.left, 12);
    expect(rect.right, screen.width - 12);
    expect(rect.bottom, screen.height - gestures - 12);
    final shape = tester.widget<GlassSurface>(card).shape as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(sheetRadius), reason: 'tondo su tutti gli angoli');
    expect(_isGlass(tester, card), isTrue, reason: 'sotto il foglio c\'è la pagina');

    // Per TalkBack il trattino è un pulsante che chiude il foglio.
    final dragHandle = find.descendant(
      of: card,
      matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Dismiss'),
    );
    final props = tester.widget<Semantics>(dragHandle).properties;
    expect(props.button, isTrue);
    props.onTap!();
    await tester.pumpAndSettle();
    expect(find.text('Ogni 2 settimane'), findsNothing);
  });

  testWidgets('le capsule in alto sono di vetro solo sopra il quadro; con il contrasto elevato niente vetro', (tester) async {
    Future<void> pump({required bool art, bool highContrast = false}) async {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(highContrast: highContrast),
          child: GlassScope(
            art: art,
            child: Scaffold(
              body: Column(children: [
                FloatingActions(children: [IconButton(onPressed: () {}, icon: const Icon(Icons.info_outline))]),
                // Come la barra in basso: il contenuto ci passa sotto.
                const GlassSurface(shape: StadiumBorder(), tint: Colors.grey, child: SizedBox(width: 100, height: 64)),
              ]),
            ),
          ),
        ),
      ));
    }

    final top = find.descendant(of: find.byType(FloatingActions), matching: find.byType(GlassSurface));
    final bottom = find.byType(GlassSurface).last;

    await pump(art: false);
    expect(_isGlass(tester, top), isFalse, reason: 'su un fondo tutto uguale sarebbe un disco grigio');
    expect(_isGlass(tester, bottom), isTrue);

    await pump(art: true);
    expect(_isGlass(tester, top), isTrue);

    await pump(art: true, highContrast: true);
    expect(_isGlass(tester, top), isFalse);
    expect(_isGlass(tester, bottom), isFalse);
  });

  testWidgets('cambiando scheda la pillola si allunga verso la nuova e poi ci si ritira sopra', (tester) async {
    var selected = 0;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(
        builder: (context, setState) => Scaffold(
          bottomNavigationBar: FloatingNavBar(
            items: const [
              FloatingNavItem(icon: Icons.pie_chart_outline, selectedIcon: Icons.pie_chart, label: 'Uno'),
              FloatingNavItem(icon: Icons.show_chart, selectedIcon: Icons.show_chart, label: 'Due'),
              FloatingNavItem(icon: Icons.category_outlined, selectedIcon: Icons.category, label: 'Tre'),
            ],
            selectedIndex: selected,
            onSelected: (i) => setState(() => selected = i),
            addLabel: 'Aggiungi',
            addItems: const [],
          ),
        ),
      ),
    ));
    final pillFinder = find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration is ShapeDecoration);
    Rect pill() => tester.getRect(pillFinder);
    double centerOf(String label) => tester.getCenter(find.text(label)).dx;

    final start = pill();
    expect(start.center.dx, moreOrLessEquals(centerOf('Uno'), epsilon: 1));

    await tester.tap(find.text('Tre'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(pill().width, greaterThan(start.width * 1.5), reason: 'a metà corsa è allungata come una goccia');

    await tester.pumpAndSettle();
    expect(pill().width, moreOrLessEquals(start.width, epsilon: 0.5));
    expect(pill().center.dx, moreOrLessEquals(centerOf('Tre'), epsilon: 1));
  });

  testWidgets('il menu del + ha un solo vetro: la pagina sfocata una volta, e sopra solo veli', (tester) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var chosen = 0;
    await tester.pumpWidget(MaterialApp(
      theme: appTheme(const Color(0xFF2E7D32), Brightness.light),
      builder: (context, child) => FrostSource(child: child!),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showAddMenu(
                context,
                anchor: const Rect.fromLTWH(320, 700, 64, 64),
                items: [AddMenuItem(icon: Icons.edit, label: 'A mano', hint: '', onSelected: () => chosen++)],
              ),
              child: const Text('Apri'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();

    // Dietro i pezzi c'è la foto della pagina, già sfocata.
    final photo = tester.widget<RawImage>(find.descendant(of: find.byType(FrostedBackdrop), matching: find.byType(RawImage)));
    expect(photo.image, isNotNull);
    // I pezzi del menu non hanno un vetro loro: nessun filtro sullo sfondo.
    final menu = find.byType(FrostedBehind);
    expect(find.descendant(of: menu, matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Backdrop')), findsNothing);
    expect(find.descendant(of: menu, matching: find.byType(GlassSurface)), findsNWidgets(3));

    await tester.tap(find.text('A mano'));
    await tester.pumpAndSettle();
    expect(find.byType(FrostedBackdrop), findsNothing);
    expect(chosen, 1);
  });

  testWidgets('con la tastiera aperta il foglio le sta sopra', (tester) async {
    final context = await pumpApp(tester);
    showFloatingSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const Padding(padding: EdgeInsets.all(16), child: TextField()),
    );
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    final field = tester.getRect(find.byType(TextField));
    expect(field.bottom, lessThanOrEqualTo(screen.height - 300 - 12));
  });

  testWidgets('nelle pagine aperte sopra, indietro sta in un cerchio sospeso e la capsula vuota non c\'è', (tester) async {
    final context = await pumpApp(tester);
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(
        extendBodyBehindAppBar: true,
        appBar: FloatingAppBar(title: 'Impostazioni'),
        body: EdgeFade(child: SizedBox.expand()),
      ),
    ));
    await tester.pumpAndSettle();
    final circle = find.ancestor(of: find.byType(BackButton), matching: find.byType(FloatingActions));
    expect(circle, findsOneWidget);
    expect(tester.getSize(circle), const Size(48, 48));
    expect(find.byType(FloatingActions), findsOneWidget, reason: 'senza azioni, a destra niente');
    // Il titolo comincia dopo il cerchio.
    expect(tester.getTopLeft(find.text('Impostazioni')).dx, greaterThan(tester.getTopRight(circle).dx));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Impostazioni'), findsNothing);
  });

  testWidgets('nella prima pagina niente indietro', (tester) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(appBar: FloatingAppBar(title: 'Riepilogo'), body: SizedBox.expand()),
    ));
    expect(find.byType(BackButton), findsNothing);
    expect(find.byType(FloatingActions), findsNothing);
  });

  for (final brightness in Brightness.values) {
    test('card morbide e campi pieni e tondi (${brightness.name})', () {
      final theme = appTheme(const Color(0xFF2E7D32), brightness);
      final shape = theme.cardTheme.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(cardRadius));
      expect(shape.side, BorderSide.none, reason: 'niente bordo');
      expect(theme.cardTheme.color, raisedSurface(theme.colorScheme));
      // La card si stacca dallo sfondo: più chiara in entrambi i temi.
      expect(theme.cardTheme.color!.computeLuminance(), greaterThan(theme.colorScheme.surface.computeLuminance()));
      expect(theme.inputDecorationTheme.filled, isTrue);
      final field = theme.inputDecorationTheme.enabledBorder! as UnderlineInputBorder;
      expect(field.borderRadius, BorderRadius.circular(fieldRadius));
      expect(field.borderSide, BorderSide.none);
      expect((theme.inputDecorationTheme.focusedBorder! as UnderlineInputBorder).borderSide.color, theme.colorScheme.primary);
    });
  }
}

/// Di vetro: il Material sotto [surface] è un velo, senza ombra sua. Piena:
/// colore pieno e ombra.
bool _isGlass(WidgetTester tester, Finder surface) {
  final material = tester.widget<Material>(find.descendant(of: surface, matching: find.byType(Material)).first);
  return material.elevation == 0 && material.color!.a < 1;
}
