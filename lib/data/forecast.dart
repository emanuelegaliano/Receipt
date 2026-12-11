/// "A questo ritmo": quanto avrai speso a fine mese, guardando solo i mesi
/// passati (docs/FORECAST.md).
///
/// La previsione è lo speso finora più quello che di solito spendi da oggi a
/// fine mese: la mediana dei mesi passati, contati dallo stesso giorno, senza
/// le spese ricorrenti né quelle grosse. A questo si aggiungono le spese che
/// si sanno già: le copie ricorrenti in arrivo, le spese con una data futura
/// e le spese grosse dello stesso mese dell'anno prima. Con un solo mese
/// chiuso funziona già; migliora da sola con il tempo.
library;

import 'dart:math' as math;

/// Una spesa come la vede la previsione.
class SpendFact {
  final DateTime date;
  final int categoryId;
  final int cents;

  /// Fa parte di una ripetizione: la sua copia del mese è prevista a parte.
  final bool recurring;
  const SpendFact(this.date, this.categoryId, this.cents, {this.recurring = false});
}

/// Una copia ricorrente che l'app aggiungerà più avanti nel mese.
class PlannedCopy {
  final DateTime date;
  final int categoryId;
  final int cents;
  const PlannedCopy(this.date, this.categoryId, this.cents);
}

/// I dati da cui parte la previsione: le spese degli ultimi 13 mesi, la data
/// della prima spesa registrata e le copie ricorrenti ancora da aggiungere.
class ForecastInput {
  final List<SpendFact> facts;
  final DateTime? firstExpense;
  final List<PlannedCopy> upcoming;
  const ForecastInput(this.facts, this.firstExpense, this.upcoming);
}

/// Una categoria con limite: quanto ti resta e quanto spendi di solito da
/// oggi a fine mese.
class CategoryOutlook {
  final int categoryId;
  final int limit;
  final int spent;
  final int usualRest;
  const CategoryOutlook(this.categoryId, this.limit, this.spent, this.usualRest);

  int get left => limit - spent;

  /// Quanto manca per restare nel limite spendendo come al solito (> 0),
  /// o quanto avanza (< 0).
  int get gap => usualRest - left;
}

class MonthForecast {
  final DateTime month;

  /// Il giorno di oggi (1 = primo del mese).
  final int today;

  /// Speso a fine di ogni giorno del mese: fino a [today] quello vero, poi
  /// la previsione. L'ultimo è la previsione di fine mese.
  final List<int> path;

  /// Fascia in cui cade il totale di fine mese otto volte su dieci.
  final int low, high;

  /// Quanti mesi passati ha guardato (da 1 a [forecastMaxHistory]).
  final int historyMonths;

  /// Speso a fine di ogni giorno del mese prima, per confronto.
  final List<int> lastMonth;

  /// Le categorie con limite, nell'ordine ricevuto.
  final List<CategoryOutlook> categories;

  const MonthForecast({
    required this.month,
    required this.today,
    required this.path,
    required this.low,
    required this.high,
    required this.historyMonths,
    required this.lastMonth,
    required this.categories,
  });

  int get expected => path.last;
  int get spent => path[today - 1];
  int get daysInMonth => path.length;
}

/// Al massimo quanti mesi passati guardare.
const forecastMaxHistory = 12;

/// Una spesa è "grossa" da questa quota del mese tipico in su: non entra nella
/// mediana (la sposterebbe a caso) e torna solo come spesa dell'anno prima.
const forecastBigShare = 0.2;

/// Quante volte ricomporre il resto del mese per stimare la fascia.
const forecastSimulations = 1000;

/// La previsione per il mese di [now], o null se non c'è ancora un mese
/// passato da guardare. [limits]: id categoria → limite in centesimi.
/// Un mese passato conta se la prima spesa registrata è entro il suo
/// settimo giorno: prima l'app non si usava ancora.
MonthForecast? forecastMonth(ForecastInput input, DateTime now, Map<int, int> limits) {
  final first = input.firstExpense;
  if (first == null) return null;
  final month = DateTime(now.year, now.month);
  final today = now.day;
  final n = _daysIn(month);

  final history = <DateTime>[
    for (var i = 1; i <= forecastMaxHistory; i++)
      if (first.isBefore(DateTime(month.year, month.month - i, 8))) DateTime(month.year, month.month - i),
  ];
  if (history.isEmpty) return null;

  final byMonth = <int, List<SpendFact>>{};
  for (final f in input.facts) {
    (byMonth[_index(f.date)] ??= []).add(f);
  }
  List<SpendFact> of(DateTime m) => byMonth[_index(m)] ?? const [];

  // Soglia delle spese grosse: una quota del mese tipico (ricorrenti escluse).
  final totals = [for (final h in history) _sum(of(h).where((f) => !f.recurring))];
  final big = math.max(100, (forecastBigShare * _median(totals)).round());
  bool small(SpendFact f) => !f.recurring && f.cents < big;

  // Quello che si sa già, giorno per giorno dopo oggi.
  final current = of(month);
  final sameMonthLastYear = DateTime(month.year - 1, month.month);
  final known = List<int>.filled(n + 1, 0);
  final upcoming = [
    for (final c in input.upcoming)
      if (_index(c.date) == _index(month) && c.date.day > today) c,
  ];
  for (final f in current) {
    if (f.date.day > today) known[f.date.day] += f.cents;
  }
  for (final c in upcoming) {
    known[c.date.day] += c.cents;
  }
  var bigLastYear = 0;
  final bigLastYearBy = <int, int>{};
  if (history.contains(sameMonthLastYear)) {
    for (final f in of(sameMonthLastYear)) {
      if (!f.recurring && f.cents >= big && f.date.day > today) {
        known[math.min(f.date.day, n)] += f.cents;
        bigLastYear += f.cents;
        bigLastYearBy[f.categoryId] = (bigLastYearBy[f.categoryId] ?? 0) + f.cents;
      }
    }
  }

  // Il mese fin qui, giorno per giorno.
  final daily = List<int>.filled(n + 1, 0);
  for (final f in current) {
    if (f.date.day <= today) daily[f.date.day] += f.cents;
  }
  final path = <int>[];
  var run = 0;
  for (var k = 1; k <= today; k++) {
    run += daily[k];
    path.add(run);
  }

  // Dopo oggi: la mediana, giorno per giorno, di quanto i mesi passati hanno
  // speso da oggi a quel giorno, più quello che si sa già.
  final profiles = [for (final h in history) _cumulativeAfter(of(h).where(small), today, n)];
  var knownRun = 0;
  for (var k = today + 1; k <= n; k++) {
    knownRun += known[k];
    path.add(run + _median([for (final p in profiles) p[k]]) + knownRun);
  }

  // La fascia: il resto del mese ricomposto mille volte con giorni passati
  // dello stesso giorno della settimana (con le spese grosse, che possono
  // sempre capitare).
  final pool = List.generate(8, (_) => <int>[]);
  final firstDay = DateTime(first.year, first.month, first.day);
  for (final h in history) {
    final perDay = List<int>.filled(_daysIn(h) + 1, 0);
    for (final f in of(h)) {
      if (!f.recurring) perDay[f.date.day] += f.cents;
    }
    for (var d = 1; d <= _daysIn(h); d++) {
      final date = DateTime(h.year, h.month, d);
      if (!date.isBefore(firstDay)) pool[date.weekday].add(perDay[d]);
    }
  }
  final rnd = math.Random(now.year * 10000 + now.month * 100 + now.day);
  final sims = <int>[];
  for (var s = 0; s < forecastSimulations; s++) {
    var sum = 0;
    for (var k = today + 1; k <= n; k++) {
      final p = pool[DateTime(month.year, month.month, k).weekday];
      if (p.isNotEmpty) sum += p[rnd.nextInt(p.length)];
    }
    sims.add(sum);
  }
  sims.sort();
  final certain = run + knownRun - bigLastYear;
  final expected = path.last;
  final low = math.min(expected, certain + sims[((sims.length - 1) * 0.1).round()]);
  final high = math.max(expected, certain + bigLastYear + sims[((sims.length - 1) * 0.9).round()]);

  final last = DateTime(month.year, month.month - 1);
  final lastDaily = List<int>.filled(_daysIn(last) + 1, 0);
  for (final f in of(last)) {
    lastDaily[f.date.day] += f.cents;
  }
  final lastMonth = <int>[];
  var lastRun = 0;
  for (var k = 1; k <= _daysIn(last); k++) {
    lastRun += lastDaily[k];
    lastMonth.add(lastRun);
  }

  final categories = <CategoryOutlook>[
    for (final MapEntry(key: id, value: limit) in limits.entries)
      CategoryOutlook(
        id,
        limit,
        _sum(current.where((f) => f.categoryId == id)),
        _median([
              for (final h in history) _sum(of(h).where((f) => f.categoryId == id && small(f) && f.date.day > today)),
            ]) +
            upcoming.where((c) => c.categoryId == id).fold<int>(0, (s, c) => s + c.cents) +
            (bigLastYearBy[id] ?? 0),
      ),
  ];

  return MonthForecast(
    month: month,
    today: today,
    path: path,
    low: low,
    high: high,
    historyMonths: history.length,
    lastMonth: lastMonth,
    categories: categories,
  );
}

/// Indice del mese (anni × 12 + mese), per raggruppare.
int _index(DateTime d) => d.year * 12 + d.month - 1;

int _daysIn(DateTime m) => DateTime(m.year, m.month + 1, 0).day;

int _sum(Iterable<SpendFact> xs) => xs.fold(0, (s, f) => s + f.cents);

int _median(List<int> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  final mid = s.length ~/ 2;
  return s.length.isOdd ? s[mid] : ((s[mid - 1] + s[mid]) / 2).round();
}

/// p[k] = speso nei giorni da [after] + 1 a k (k fino a [n]).
List<int> _cumulativeAfter(Iterable<SpendFact> facts, int after, int n) {
  final daily = List<int>.filled(n + 1, 0);
  for (final f in facts) {
    if (f.date.day > after && f.date.day <= n) daily[f.date.day] += f.cents;
  }
  final out = List<int>.filled(n + 1, 0);
  for (var k = after + 1; k <= n; k++) {
    out[k] = out[k - 1] + daily[k];
  }
  return out;
}
