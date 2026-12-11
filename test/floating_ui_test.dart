import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_app/ui/app_theme.dart';
import 'package:receipt_app/ui/floating_sheet.dart';
import 'package:receipt_app/ui/floating_top_bar.dart';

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

    final card = find.descendant(of: find.byType(FloatingSheet), matching: find.byType(Material)).first;
    final rect = tester.getRect(card);
    expect(rect.left, 12);
    expect(rect.right, screen.width - 12);
    expect(rect.bottom, screen.height - gestures - 12);
    final shape = tester.widget<Material>(card).shape! as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(sheetRadius), reason: 'tondo su tutti gli angoli');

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
