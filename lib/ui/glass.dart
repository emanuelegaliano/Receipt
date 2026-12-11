import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Il vetro delle superfici sospese: lo sfondo sotto è appena sfocato e, ai
/// bordi, piegato come da una lente spessa; sopra c'è un velo del colore della
/// superficie. Si vede che sotto c'è qualcosa, ma non si legge.
///
/// La lente è uno shader e c'è solo con Impeller: senza, resta la sfocatura,
/// un po' più forte.
ui.FragmentProgram? _lens;

/// Carica lo shader della lente. Da chiamare una volta, prima di runApp.
Future<void> loadGlass() async {
  if (!ui.ImageFilter.isShaderFilterSupported) return;
  _lens = await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
}

/// Il vetro si può usare: con il contrasto elevato del telefono le superfici
/// tornano piene.
bool glassAvailable(BuildContext context) => !MediaQuery.highContrastOf(context);

/// Dice alle superfici qui sotto se dietro c'è il quadro del giorno. Lo mette
/// [ArtBackground]: dove il quadro non c'è, le superfici in alto sarebbero un
/// vetro su un fondo tutto uguale, cioè un disco grigio.
class GlassScope extends InheritedWidget {
  final bool art;
  const GlassScope({super.key, required this.art, required super.child});

  static bool artBehind(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassScope>()?.art ?? false;

  @override
  bool updateShouldNotify(GlassScope old) => old.art != art;
}

/// Una superficie sospesa: capsula, cerchio o foglio ([shape]). [tint] è il
/// suo colore, pieno o come velo sul vetro.
///
/// È di vetro se sotto c'è qualcosa da vedere: sempre, se il contenuto ci
/// passa sotto (la barra in basso, il menu del +, i fogli); con
/// [onlyOverArt], solo se dietro c'è il quadro (le capsule in alto, dove il
/// contenuto sfuma prima di arrivare). Se no è piena, con un bordino.
class GlassSurface extends StatelessWidget {
  final OutlinedBorder shape;
  final Color tint;

  /// Il +: il velo è quasi pieno, il colore deve restare quello d'accento.
  final bool accent;

  /// Per le superfici grandi con dentro dei testi (i fogli): velo più fitto e
  /// più sfocatura, se no sotto i testi del foglio si vedrebbero quelli della
  /// pagina.
  final bool dense;

  final bool onlyOverArt;
  final Widget child;

  const GlassSurface({
    super.key,
    required this.shape,
    required this.tint,
    this.accent = false,
    this.dense = false,
    this.onlyOverArt = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final glass = glassAvailable(context) && (!onlyOverArt || GlassScope.artBehind(context));
    if (!glass) {
      return Material(
        color: tint,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shadowColor: scheme.shadow,
        shape: shape.copyWith(side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6))),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
    }
    final lens = _lens;
    final veil = tint.withValues(
      alpha: accent
          ? 0.8
          : dense
              ? (dark ? 0.7 : 0.62)
              : (dark ? 0.32 : 0.26),
    );
    // Senza lente la sfocatura fa tutto da sola: un po' di più.
    final blur = dense ? 12.0 : (lens != null ? 4.0 : 8.0);
    final radius = switch (shape) {
      RoundedRectangleBorder(:final borderRadius) =>
        borderRadius.resolve(Directionality.maybeOf(context)).topLeft.x,
      _ => null,
    };
    return CustomPaint(
      // L'ombra solo fuori dalla forma: sotto il vetro scurirebbe lo sfondo.
      painter: _OuterShadow(shape: shape, color: scheme.shadow.withValues(alpha: dark ? 0.5 : 0.18)),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: _Backdrop(
          blur: blur,
          lens: lens?.fragmentShader(),
          radius: radius,
          dpr: MediaQuery.devicePixelRatioOf(context),
          // Il velo è il Material stesso: le increspature del tocco (righe dei
          // fogli, scelte del menu) si disegnano sopra, non sotto il velo.
          child: Material(color: veil, surfaceTintColor: Colors.transparent, child: child),
        ),
      ),
    );
  }
}

/// Lo sfondo sfocato e piegato dalla lente. La lente ha bisogno di sapere dov'è
/// la forma sullo schermo: la legge mentre disegna.
class _Backdrop extends SingleChildRenderObjectWidget {
  final double blur;
  final ui.FragmentShader? lens;

  /// Il raggio degli angoli; null per capsule e cerchi (metà del lato corto).
  final double? radius;
  final double dpr;
  const _Backdrop({required this.blur, required this.lens, required this.radius, required this.dpr, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBackdrop(blur: blur, lens: lens, radius: radius, dpr: dpr);

  @override
  void updateRenderObject(BuildContext context, _RenderBackdrop renderObject) {
    renderObject
      ..blur = blur
      ..lens = lens
      ..radius = radius
      ..dpr = dpr
      ..markNeedsPaint();
  }
}

/// Satura i colori di quello che sta sotto il vetro (1 = com'è, qui 1,8).
final _vivid = _saturation(1.8);

ui.ColorFilter _saturation(double s) {
  // I pesi della luminosità: la saturazione cambia senza schiarire o scurire.
  const r = 0.2126, g = 0.7152, b = 0.0722;
  final k = 1 - s;
  return ui.ColorFilter.matrix(<double>[
    r * k + s, g * k, b * k, 0, 0, //
    r * k, g * k + s, b * k, 0, 0, //
    r * k, g * k, b * k + s, 0, 0, //
    0, 0, 0, 1, 0,
  ]);
}

class _RenderBackdrop extends RenderProxyBox {
  double blur;
  ui.FragmentShader? lens;
  double? radius;
  double dpr;
  _RenderBackdrop({required this.blur, required this.lens, required this.radius, required this.dpr});

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  BackdropFilterLayer? get layer => super.layer as BackdropFilterLayer?;

  @override
  void paint(PaintingContext context, Offset offset) {
    final soft = ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur, tileMode: TileMode.mirror);
    var filter = soft;
    final lens = this.lens;
    if (lens != null && !size.isEmpty) {
      // Dove sta la forma sullo schermo, in pixel veri, anche se un genitore
      // la sta ingrandendo (i cerchi del menu del + che crescono).
      final box = MatrixUtils.transformRect(getTransformTo(null), Offset.zero & size);
      final scale = box.width / size.width;
      final rect = Rect.fromLTRB(box.left * dpr, box.top * dpr, box.right * dpr, box.bottom * dpr);
      final r = math.min(rect.shortestSide / 2, radius == null ? double.infinity : radius! * scale * dpr);
      // 0 e 1 sono la dimensione della texture, la mette il motore.
      lens
        ..setFloat(2, rect.left)
        ..setFloat(3, rect.top)
        ..setFloat(4, rect.width)
        ..setFloat(5, rect.height)
        ..setFloat(6, r)
        // La fascia vicino al bordo che piega lo sfondo e quanto lo sposta.
        ..setFloat(7, 12 * scale * dpr)
        ..setFloat(8, 20 * scale * dpr);
      // Prima la sfocatura, poi la lente: così la piega sul bordo resta netta.
      filter = ui.ImageFilter.compose(outer: ui.ImageFilter.shader(lens), inner: soft);
    }
    // Alla fine i colori più vivi: il velo sopra li spegnerebbe.
    filter = ui.ImageFilter.compose(outer: _vivid, inner: filter);
    layer ??= BackdropFilterLayer();
    layer!.filter = filter;
    context.pushLayer(layer!, super.paint, offset);
  }
}

class _OuterShadow extends CustomPainter {
  final OutlinedBorder shape;
  final Color color;
  const _OuterShadow({required this.shape, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final path = shape.getOuterPath(Offset.zero & size);
    canvas.save();
    canvas.clipPath(Path.combine(PathOperation.difference, Path()..addRect((Offset.zero & size).inflate(40)), path));
    canvas.drawShadow(path, color, 6, false);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadow old) => old.shape != shape || old.color != color;
}
