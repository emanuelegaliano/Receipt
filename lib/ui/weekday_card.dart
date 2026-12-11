import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/weekdays.dart';
import 'format.dart';
import 'l10n.dart';

/// "Quando spendi": una colonna per giorno della settimana, alta quanto spendi
/// in media quel giorno; in evidenza il giorno in cui spendi di più.
class WeekdayCard extends StatelessWidget {
  final WeekdaySpending spending;
  const WeekdayCard({super.key, required this.spending});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final locale = context.localeTag;
    // Il primo giorno della settimana come nella lingua dell'app (0 = domenica).
    final first = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final days = [for (var i = 0; i < 7; i++) (first + i + 6) % 7 + 1];
    // Il 1° gennaio 2024 era lunedì: il giorno d ha weekday d.
    DateTime sample(int weekday) => DateTime(2024, 1, weekday);
    final top = spending.top;
    final maxCents = spending.perDay[top];
    final values = NumberFormat.decimalPattern(locale);

    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.weekdaysTitle, style: text.titleMedium),
            const SizedBox(height: 2),
            Text(
              l.weekdaysSubtitle(spending.weeks),
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Text(
              l.weekdaysTop(DateFormat.EEEE(locale).format(sample(top)), formatWholeEuros(context, maxCents)),
              style: text.bodyMedium,
            ),
            const SizedBox(height: 12),
            Semantics(
              label: [
                for (final d in days)
                  '${DateFormat.EEEE(locale).format(sample(d))} ${formatWholeEuros(context, spending.perDay[d])}',
              ].join(', '),
              excludeSemantics: true,
              child: Column(
                children: [
                  SizedBox(
                    height: 72,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final d in days)
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                width: 22,
                                height: maxCents == 0 || spending.perDay[d] == 0
                                    ? 0
                                    : (72 * spending.perDay[d] / maxCents).clamp(2.0, 72.0),
                                decoration: BoxDecoration(
                                  color: d == top ? scheme.primary : scheme.primary.withValues(alpha: 0.35),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: scheme.outlineVariant),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      for (final d in days)
                        Expanded(
                          child: Text(
                            values.format((spending.perDay[d] / 100).round()),
                            textAlign: TextAlign.center,
                            style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                    ],
                  ),
                  Row(
                    children: [
                      for (final d in days)
                        Expanded(
                          child: Text(
                            DateFormat.EEEEE(locale).format(sample(d)).toUpperCase(),
                            textAlign: TextAlign.center,
                            style: text.labelMedium?.copyWith(fontWeight: d == top ? FontWeight.w700 : null),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
