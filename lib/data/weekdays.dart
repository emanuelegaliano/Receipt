/// "Quando spendi": quanto spendi in media in ogni giorno della settimana,
/// nelle ultime settimane. Le spese ricorrenti non contano: arrivano in un
/// giorno fisso e non dicono niente delle tue abitudini.
library;

import 'dart:math' as math;

import 'forecast.dart';

/// Quante settimane guardare al massimo.
const weekdayWindowDays = 84;

/// Sotto questi giorni di storia la media non dice ancora niente.
const weekdayMinDays = 14;

class WeekdaySpending {
  /// Centesimi al giorno in media, per DateTime.weekday (1 = lunedì … 7 =
  /// domenica); l'indice 0 non si usa.
  final List<int> perDay;

  /// Quanti giorni ha guardato.
  final int days;
  const WeekdaySpending(this.perDay, this.days);

  int get weeks => math.max(1, (days / 7).round());

  /// Il giorno della settimana in cui spendi di più.
  int get top {
    var best = 1;
    for (var d = 2; d <= 7; d++) {
      if (perDay[d] > perDay[best]) best = d;
    }
    return best;
  }
}

/// Le medie dei giorni da [first] (la prima spesa registrata) a [end]
/// compreso, al massimo le ultime [weekdayWindowDays]; null se sono meno di
/// [weekdayMinDays] giorni o se non hai speso niente.
WeekdaySpending? weekdaySpending(Iterable<SpendFact> facts, {required DateTime first, required DateTime end}) {
  final last = DateTime(end.year, end.month, end.day);
  final window = DateTime(last.year, last.month, last.day - (weekdayWindowDays - 1));
  final firstDay = DateTime(first.year, first.month, first.day);
  final start = firstDay.isAfter(window) ? firstDay : window;
  // In UTC, così il cambio dell'ora non toglie o aggiunge un giorno.
  final span = DateTime.utc(last.year, last.month, last.day).difference(DateTime.utc(start.year, start.month, start.day));
  final days = span.inDays + 1;
  if (days < weekdayMinDays) return null;

  final count = List<int>.filled(8, 0), sum = List<int>.filled(8, 0);
  for (var i = 0; i < days; i++) {
    count[DateTime(start.year, start.month, start.day + i).weekday]++;
  }
  final next = DateTime(last.year, last.month, last.day + 1);
  for (final f in facts) {
    if (f.recurring || f.date.isBefore(start) || !f.date.isBefore(next)) continue;
    sum[f.date.weekday] += f.cents;
  }
  if (sum.every((s) => s == 0)) return null;
  return WeekdaySpending([for (var d = 0; d < 8; d++) count[d] == 0 ? 0 : (sum[d] / count[d]).round()], days);
}
