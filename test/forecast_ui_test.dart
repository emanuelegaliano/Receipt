import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:receipt_app/data/database.dart';
import 'package:receipt_app/data/forecast.dart';
import 'package:receipt_app/data/weekdays.dart';
import 'package:receipt_app/l10n/app_localizations.dart';
import 'package:receipt_app/ui/forecast_ui.dart';
import 'package:receipt_app/ui/weekday_card.dart';

DateTime day(int y, int m, int d) => DateTime(y, m, d, 12);

Widget app(Widget child) => MaterialApp(
      locale: const Locale('it'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  testWidgets('andamento: previsione, fascia, mesi guardati e limiti', (tester) async {
    const spesa = Category(
        id: 1, name: 'Spesa', icon: 'cart', color: 0, keywords: '', sortOrder: 0, archived: false, monthlyLimitCents: 10000);
    final f = forecastMonth(
      ForecastInput(
        [
          for (var d = 1; d <= 30; d++) SpendFact(day(2026, 11, d), 1, d.isEven ? 300 : 900),
          SpendFact(day(2026, 12, 3), 1, 7000),
        ],
        day(2026, 11, 1),
        [],
      ),
      DateTime(2026, 12, 11, 9),
      {1: 10000},
    )!;
    await tester.pumpWidget(app(Column(children: [ForecastCard(forecast: f), LimitsCard(forecast: f, categories: const [spesa])])));

    expect(find.text('A questo ritmo'), findsOneWidget);
    expect(find.textContaining('A fine mese circa'), findsOneWidget);
    expect(find.textContaining('Probabilmente tra'), findsOneWidget);
    expect(find.text('Guarda solo il mese scorso: migliora con il tempo'), findsOneWidget);
    expect(find.text('Per restare nei limiti'), findsOneWidget);
    expect(find.textContaining('mancano'), findsOneWidget, reason: 'restano 30 €, di solito ne spendi di più');

    final chart = find.byWidgetPredicate((w) => w is CustomPaint && w.size.height == 220);
    await tester.tapAt(tester.getTopLeft(chart) + const Offset(60, 100));
    await tester.pump();
    expect(find.textContaining('dicembre: speso'), findsOneWidget);
  });

  testWidgets('senza un mese intero la previsione dice quando arriva', (tester) async {
    await tester.pumpWidget(app(const ForecastCard(forecast: null)));
    expect(find.text('A questo ritmo'), findsOneWidget);
    expect(find.textContaining('Arriva dopo il primo mese intero'), findsOneWidget);
  });

  testWidgets('quando spendi: il giorno in cui spendi di più', (tester) async {
    final s = weekdaySpending(
      [for (var w = 0; w < 4; w++) SpendFact(day(2026, 11, 2 + 7 * w), 1, 1700)],
      first: day(2026, 11, 2),
      end: day(2026, 11, 29),
    )!;
    await tester.pumpWidget(app(WeekdayCard(spending: s)));
    expect(find.text('Quando spendi'), findsOneWidget);
    expect(find.text('Media al giorno, ultime 4 settimane'), findsOneWidget);
    expect(find.textContaining('lunedì'), findsOneWidget);
    expect(find.text('17'), findsOneWidget);
  });
}
