import 'package:flutter/material.dart';

import '../app_services.dart';
import '../data/database.dart';
import '../data/forecast.dart';
import '../data/weekdays.dart';
import 'floating_bar.dart';
import 'floating_top_bar.dart';
import 'forecast_ui.dart';
import 'l10n.dart';
import 'weekday_card.dart';
import 'widgets.dart';

/// La scheda Andamento: dove arriverà il mese, se resti nei limiti e in quali
/// giorni spendi di più. Guarda sempre il mese in corso, non quello scelto nel
/// Riepilogo: la previsione ha senso solo per il mese che non è finito.
class TrendsScreen extends StatefulWidget {
  const TrendsScreen({super.key});

  @override
  State<TrendsScreen> createState() => _TrendsScreenState();
}

class _TrendsScreenState extends State<TrendsScreen> {
  Stream<ForecastInput>? _input;
  Stream<List<Category>>? _categories;
  late DateTime _now;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_input != null) return;
    final db = AppServices.of(context).db;
    _now = db.clock();
    _input = db.watchForecastInput(_now);
    _categories = db.watchCategories();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: FloatingAppBar(title: l.navTrends),
      body: EdgeFade(
        child: StreamBuilder<List<Category>>(
          stream: _categories,
          builder: (context, catSnap) => StreamBuilder<ForecastInput>(
            stream: _input,
            builder: (context, snap) {
              final input = snap.data;
              final categories = catSnap.data;
              if (input == null || categories == null) return const SizedBox.shrink();
              final limits = {
                for (final c in categories)
                  if (!c.archived && c.monthlyLimitCents != null) c.id: c.monthlyLimitCents!,
              };
              final forecast = forecastMonth(input, _now, limits);
              // Le spese dell'input bastano: coprono gli ultimi 12 mesi.
              final first = input.firstExpense;
              final weekdays = first == null ? null : weekdaySpending(input.facts, first: first, end: _now);
              if (forecast == null && weekdays == null) {
                return ListView(
                  padding: EdgeInsets.only(top: topClearance(context), bottom: bottomClearance(context)),
                  children: [
                    EmptyState(icon: Icons.insights_outlined, title: l.trendsEmptyTitle, message: l.trendsEmptyMessage),
                  ],
                );
              }
              return ListView(
                padding: EdgeInsets.fromLTRB(16, topClearance(context), 16, bottomClearance(context)),
                children: [
                  ForecastCard(forecast: forecast),
                  if (forecast != null && forecast.categories.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    LimitsCard(forecast: forecast, categories: categories),
                  ],
                  if (weekdays != null) ...[
                    const SizedBox(height: 16),
                    WeekdayCard(spending: weekdays),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
