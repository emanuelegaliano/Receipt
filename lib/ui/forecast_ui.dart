import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../data/database.dart';
import '../data/forecast.dart';
import 'format.dart';
import 'l10n.dart';

/// "A questo ritmo", nella scheda Andamento: dove arriverà il mese, con la
/// fascia e la curva. Finché non c'è un mese intero da guardare dice quando
/// arriva.
class ForecastCard extends StatelessWidget {
  final MonthForecast? forecast;
  const ForecastCard({super.key, required this.forecast});

  @override
  Widget build(BuildContext context) {
    final f = forecast;
    final l = context.l10n;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final muted = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.forecastTitle, style: text.titleMedium),
            const SizedBox(height: 2),
            if (f == null)
              Text(l.forecastNotYet, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant))
            else ...[
              Text(l.forecastExpected(formatWholeEuros(context, f.expected)), style: text.titleLarge),
              if (f.high > f.low)
                Text(
                  l.forecastRange(formatWholeEuros(context, f.low), formatWholeEuros(context, f.high)),
                  style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              Text(l.forecastBasedOn(f.historyMonths), style: muted),
              const SizedBox(height: 16),
              Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  _LineKey(color: scheme.primary, label: l.forecastThisMonth),
                  _LineKey(color: scheme.primary, dashed: true, label: l.forecastLegend),
                  _LineKey(
                    color: scheme.onSurfaceVariant,
                    dashed: true,
                    thin: true,
                    label: capitalized(
                      DateFormat.MMMM(context.localeTag).format(DateTime(f.month.year, f.month.month - 1)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _ForecastChart(forecast: f),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Per restare nei limiti": una riga per categoria con limite.
class LimitsCard extends StatelessWidget {
  final MonthForecast forecast;
  final List<Category> categories;
  const LimitsCard({super.key, required this.forecast, required this.categories});

  @override
  Widget build(BuildContext context) => Card.outlined(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: _Limits(forecast: forecast, categories: categories),
    ),
  );
}

/// Curva del mese: speso fino a oggi, previsione fino a fine mese, il mese
/// prima per confronto e la fascia a fine mese. Toccandola si legge un giorno.
class _ForecastChart extends StatefulWidget {
  final MonthForecast forecast;
  const _ForecastChart({required this.forecast});

  @override
  State<_ForecastChart> createState() => _ForecastChartState();
}

class _ForecastChartState extends State<_ForecastChart> {
  int? _day;

  void _pick(double x, double width) {
    final n = widget.forecast.daysInMonth;
    final t = ((x - _ChartPainter.left) / (width - _ChartPainter.left - _ChartPainter.right)).clamp(0.0, 1.0);
    setState(() => _day = 1 + (t * (n - 1)).round());
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.forecast;
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final locale = context.localeTag;
    String tip() {
      final k = _day;
      if (k == null) return l.forecastTouchHint;
      final day = DateFormat.MMMMd(locale).format(DateTime(f.month.year, f.month.month, k));
      final amount = formatCents(context, f.path[k - 1]);
      final parts = [k <= f.today ? l.forecastTipSpent(day, amount) : l.forecastTipExpected(day, amount)];
      if (k <= f.lastMonth.length) {
        final last = DateTime(f.month.year, f.month.month - 1);
        parts.add(
          l.forecastTipLastMonth(
            capitalized(DateFormat.MMMM(locale).format(last)),
            formatCents(context, f.lastMonth[k - 1]),
          ),
        );
      }
      return parts.join(' · ');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, box) => GestureDetector(
            onTapDown: (d) => _pick(d.localPosition.dx, box.maxWidth),
            onHorizontalDragUpdate: (d) => _pick(d.localPosition.dx, box.maxWidth),
            child: Semantics(
              label:
                  '${l.forecastExpected(formatWholeEuros(context, f.expected))}. '
                  '${l.forecastRange(formatWholeEuros(context, f.low), formatWholeEuros(context, f.high))}',
              child: CustomPaint(
                size: Size(box.maxWidth, 220),
                painter: _ChartPainter(
                  forecast: f,
                  selected: _day,
                  scheme: scheme,
                  label: text.labelSmall!.copyWith(color: scheme.onSurfaceVariant),
                  strong: text.labelLarge!.copyWith(color: scheme.onSurface),
                  euros: (c) => NumberFormat.decimalPattern(locale).format((c / 100).round()),
                  endLabel: '≈ ${formatWholeEuros(context, f.expected)}',
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(tip(), style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );
  }
}

class _ChartPainter extends CustomPainter {
  static const left = 40.0, right = 64.0, top = 10.0, bottom = 22.0;

  final MonthForecast forecast;
  final int? selected;
  final ColorScheme scheme;
  final TextStyle label, strong;
  final String Function(int cents) euros;
  final String endLabel;

  _ChartPainter({
    required this.forecast,
    required this.selected,
    required this.scheme,
    required this.label,
    required this.strong,
    required this.euros,
    required this.endLabel,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final f = forecast;
    final n = f.daysInMonth;
    final w = size.width - left - right, h = size.height - top - bottom;

    // Scala in euro "tonda": tre o quattro righe.
    final top0 = [f.high, f.expected, ...f.lastMonth].reduce(math.max).toDouble() * 1.05;
    final step = _niceStep(math.max(top0, 100) / 3);
    final maxV = (top0 / step).ceil() * step;
    double x(int k) => left + (n == 1 ? 0 : (k - 1) / (n - 1)) * w;
    double y(num v) => top + (1 - v / maxV) * h;

    final grid = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = 1;
    for (var v = step; v <= maxV + 1; v += step) {
      canvas.drawLine(Offset(left, y(v)), Offset(left + w, y(v)), grid);
    }
    canvas.drawLine(Offset(left, y(0)), Offset(left + w, y(0)), grid..color = scheme.outline);
    for (var v = 0.0; v <= maxV + 1; v += step) {
      _text(canvas, euros(v.round()), Offset(left - 6, y(v)), label, alignRight: true);
    }
    for (final k in {1, 10, 20, n}) {
      _text(canvas, '$k', Offset(x(k), size.height - bottom + 12), label, center: true);
    }

    // Il mese prima.
    final last = Path();
    for (var k = 1; k <= math.min(f.lastMonth.length, n); k++) {
      final p = Offset(x(k), y(f.lastMonth[k - 1]));
      k == 1 ? last.moveTo(p.dx, p.dy) : last.lineTo(p.dx, p.dy);
    }
    _dashed(
      canvas,
      last,
      Paint()
        ..color = scheme.onSurfaceVariant.withValues(alpha: 0.6)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke,
      3,
      3,
    );

    final line = Paint()
      ..color = scheme.primary
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Fascia e previsione, se il mese non è finito.
    if (f.today < n) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(x(n) - 5, y(f.high), x(n) + 5, y(f.low)), const Radius.circular(3)),
        Paint()..color = scheme.primary.withValues(alpha: 0.18),
      );
      final proj = Path()..moveTo(x(f.today), y(f.spent));
      for (var k = f.today + 1; k <= n; k++) {
        proj.lineTo(x(k), y(f.path[k - 1]));
      }
      _dashed(canvas, proj, line, 5, 4);
    }

    final now = Path()..moveTo(x(1), y(f.path[0]));
    for (var k = 2; k <= f.today; k++) {
      now.lineTo(x(k), y(f.path[k - 1]));
    }
    canvas.drawPath(now, line);

    final ring = Paint()
      ..color = scheme.surface
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(Offset(x(f.today), y(f.spent)), 4.5, Paint()..color = scheme.primary);
    canvas.drawCircle(Offset(x(f.today), y(f.spent)), 5.5, ring);
    if (f.today < n) {
      canvas.drawCircle(Offset(x(n), y(f.expected)), 4.5, Paint()..color = scheme.surface);
      canvas.drawCircle(Offset(x(n), y(f.expected)), 4.5, line);
    }

    // Valori a fine mese: la previsione e, se c'è posto, i bordi della fascia.
    final endY = y(f.expected);
    _text(canvas, endLabel, Offset(x(n) + 10, endY), strong);
    if (f.today < n) {
      if (endY - y(f.high) > 16) _text(canvas, euros(f.high), Offset(x(n) + 10, y(f.high)), label);
      if (y(f.low) - endY > 16) _text(canvas, euros(f.low), Offset(x(n) + 10, y(f.low)), label);
    }

    if (selected != null) {
      canvas.drawLine(
        Offset(x(selected!), top),
        Offset(x(selected!), y(0)),
        Paint()
          ..color = scheme.onSurfaceVariant
          ..strokeWidth = 1,
      );
    }
  }

  static double _niceStep(double raw) {
    final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    for (final m in [1, 2, 2.5, 5, 10]) {
      if (m * mag >= raw) return m * mag;
    }
    return 10 * mag;
  }

  /// [at] è il punto di attacco: a metà altezza del testo.
  static void _text(
    Canvas canvas,
    String s,
    Offset at,
    TextStyle style, {
    bool alignRight = false,
    bool center = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = alignRight ? at.dx - tp.width : (center ? at.dx - tp.width / 2 : at.dx);
    tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
  }

  static void _dashed(Canvas canvas, Path path, Paint paint, double dash, double gap) {
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += dash + gap) {
        canvas.drawPath(m.extractPath(d, math.min(d + dash, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.forecast != forecast || old.selected != selected || old.scheme != scheme || old.label != label;
}

class _LineKey extends StatelessWidget {
  final Color color;
  final bool dashed, thin;
  final String label;
  const _LineKey({required this.color, required this.label, this.dashed = false, this.thin = false});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: const Size(16, 8),
          painter: _KeyPainter(color, dashed: dashed, thin: thin),
        ),
        const SizedBox(width: 6),
        Text(label, style: text.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ],
    );
  }
}

class _KeyPainter extends CustomPainter {
  final Color color;
  final bool dashed, thin;
  _KeyPainter(this.color, {required this.dashed, required this.thin});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = thin ? color.withValues(alpha: 0.6) : color
      ..strokeWidth = thin ? 1.5 : 2;
    final y = size.height / 2;
    if (!dashed) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
      return;
    }
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 3.5, size.width), y), p);
    }
  }

  @override
  bool shouldRepaint(_KeyPainter old) => old.color != color;
}

/// Per ogni categoria con limite: quanto ti resta (tacca) contro quanto
/// spendi di solito da qui a fine mese (barra: verde finché ci sta, poi rossa).
class _Limits extends StatelessWidget {
  final MonthForecast forecast;
  final List<Category> categories;
  const _Limits({required this.forecast, required this.categories});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final byId = {for (final c in categories) c.id: c};
    final rows = [
      for (final o in forecast.categories)
        if (byId[o.categoryId] != null) (byId[o.categoryId]!, o),
    ];
    final scale = rows.fold<int>(1, (m, r) => math.max(m, math.max(r.$2.left, r.$2.usualRest)));
    final keyStyle = text.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    Widget swatch(Color c) => Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.limitsTitle, style: text.titleMedium),
        const SizedBox(height: 2),
        Text(l.limitsHint, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                swatch(scheme.primary),
                const SizedBox(width: 4),
                Text(l.limitsFits, style: keyStyle),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                swatch(scheme.error),
                const SizedBox(width: 4),
                Text(l.limitsOver, style: keyStyle),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 2, height: 12, color: scheme.onSurface),
                const SizedBox(width: 4),
                Text(l.limitsLeft, style: keyStyle),
              ],
            ),
          ],
        ),
        for (final (c, o) in rows) ...[
          const SizedBox(height: 12),
          Builder(
            builder: (context) {
              final status = o.left <= 0
                  ? l.limitsAlreadyOver(formatCents(context, -o.left))
                  : o.gap > 0
                  ? l.limitsShort(formatCents(context, o.gap))
                  : l.limitsSpare(formatCents(context, -o.gap));
              final name = categoryLabel(c, l);
              return Semantics(
                label:
                    '${l.limitsSemantics(name, formatCents(context, math.max(0, o.left)), formatCents(context, o.usualRest))}'
                    ', $status',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(name, style: text.bodyMedium)),
                        Text(status, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 14,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _GapBarPainter(
                          left: math.max(0, o.left) / scale,
                          usual: o.usualRest / scale,
                          fits: scheme.primary,
                          over: scheme.error,
                          tick: scheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

class _GapBarPainter extends CustomPainter {
  final double left, usual;
  final Color fits, over, tick;
  _GapBarPainter({required this.left, required this.usual, required this.fits, required this.over, required this.tick});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width - 2, top = (size.height - 8) / 2;
    const r = Radius.circular(4);
    final ok = math.min(left, usual) * w;
    if (ok > 0) {
      final overshoot = usual > left;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(0, top, ok, 8),
          topLeft: r,
          bottomLeft: r,
          topRight: overshoot ? Radius.zero : r,
          bottomRight: overshoot ? Radius.zero : r,
        ),
        Paint()..color = fits,
      );
    }
    if (usual > left) {
      final from = left * w + (left > 0 ? 2 : 0), to = usual * w;
      if (to > from) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(from, top, to, top + 8),
            topRight: r,
            bottomRight: r,
            topLeft: left > 0 ? Radius.zero : r,
            bottomLeft: left > 0 ? Radius.zero : r,
          ),
          Paint()..color = over,
        );
      }
    }
    canvas.drawLine(
      Offset(left * w + 1, 0),
      Offset(left * w + 1, size.height),
      Paint()
        ..color = tick
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_GapBarPainter old) => old.left != left || old.usual != usual || old.fits != fits;
}
