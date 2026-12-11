/// Ogni quanto si ripete una spesa ricorrente e in che giorni cadono le sue
/// copie. Senza database né interfaccia: si prova da solo.
library;

import 'dart:math' as math;

enum RepeatUnit { day, week, month, year }

/// Ogni [every] [unit]: ogni giorno, ogni 2 mesi, ogni anno.
class Repeat {
  final RepeatUnit unit;
  final int every;
  const Repeat(this.unit, [this.every = 1]) : assert(every >= 1);

  static const daily = Repeat(RepeatUnit.day);
  static const weekly = Repeat(RepeatUnit.week);
  static const monthly = Repeat(RepeatUnit.month);

  /// Le scelte già pronte; le altre si fanno con "Personalizzato".
  static const standard = [daily, weekly, monthly];
  bool get isStandard => standard.contains(this);

  /// Il numero più alto nella scelta personalizzata.
  static const maxEvery = 99;

  /// La data numero [k] contando da [anchor] (0 è [anchor] stessa), a
  /// mezzogiorno come le spese. Mesi e anni tengono il giorno di [anchor]:
  /// un mensile del 31 cade il 30 ad aprile e torna al 31 a maggio; il 29
  /// febbraio, negli anni che non ce l'hanno, cade il 28.
  DateTime occurrence(DateTime anchor, int k) {
    final n = k * every;
    return switch (unit) {
      RepeatUnit.day => DateTime(anchor.year, anchor.month, anchor.day + n, 12),
      RepeatUnit.week => DateTime(anchor.year, anchor.month, anchor.day + 7 * n, 12),
      RepeatUnit.month => _clamped(anchor.year, anchor.month + n, anchor.day),
      RepeatUnit.year => _clamped(anchor.year + n, anchor.month, anchor.day),
    };
  }

  /// La prima data contando da [anchor] che cade dopo il giorno di [after]
  /// (non quel giorno stesso), mai [anchor].
  DateTime firstAfter(DateTime anchor, DateTime after) {
    final limit = _day(after);
    // Un passo un po' più lungo del vero (31 giorni per un mese, 366 per un
    // anno) dà una stima per difetto: da lì si va avanti una data alla volta.
    final step = every * switch (unit) {
      RepeatUnit.day => 1,
      RepeatUnit.week => 7,
      RepeatUnit.month => 31,
      RepeatUnit.year => 366,
    };
    final days = DateTime.utc(limit.year, limit.month, limit.day)
        .difference(DateTime.utc(anchor.year, anchor.month, anchor.day))
        .inDays;
    var k = math.max(1, days ~/ step);
    while (!_day(occurrence(anchor, k)).isAfter(limit)) {
      k++;
    }
    return occurrence(anchor, k);
  }

  @override
  bool operator ==(Object other) => other is Repeat && other.unit == unit && other.every == every;

  @override
  int get hashCode => Object.hash(unit, every);

  @override
  String toString() => 'Repeat($every ${unit.name})';
}

/// Il giorno [day] di [month] (anche oltre 12: si passa all'anno dopo), o
/// l'ultimo del mese se non ce l'ha.
DateTime _clamped(int year, int month, int day) {
  final last = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, math.min(day, last), 12);
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
