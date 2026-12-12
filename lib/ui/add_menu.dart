import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'floating_bar.dart';
import 'glass.dart';

/// Una scelta del menu del +.
class AddMenuItem {
  final IconData icon;
  final String label;

  /// Detto da TalkBack dopo [label]: quello che sullo schermo non c'è più
  /// (il vecchio foglio aveva un sottotitolo).
  final String hint;
  final VoidCallback onSelected;
  const AddMenuItem({required this.icon, required this.label, required this.hint, required this.onSelected});
}

/// Apre il menu del + sopra [anchor], il cerchio nella barra (in coordinate
/// dello schermo): il fondo si scurisce, il + ruota in una ×, poi dal basso
/// spuntano i cerchi con le icone e subito dopo le scritte, che scorrono da
/// destra verso sinistra. Tocca la scelta, la × o il fondo, o indietro, per
/// chiuderlo; la scelta parte appena il menu si chiude.
///
/// Gli stessi tempi del foglio dal basso che c'era prima: 250 ms per aprire,
/// 200 per chiudere, all'inverso (prima rientrano le scritte, poi i cerchi).
///
/// Dietro c'è un solo vetro: la pagina fotografata e sfocata una volta sola
/// ([frostedSnapshot]), e sopra cerchi, scritte e × sono solo veli.
Future<void> showAddMenu(BuildContext context, {required Rect anchor, required List<AddMenuItem> items}) async {
  final still = MediaQuery.disableAnimationsOf(context);
  final frost = glassAvailable(context) ? await frostedSnapshot() : null;
  if (!context.mounted) {
    frost?.dispose();
    return;
  }
  final chosen = await Navigator.of(context).push(
    _AddMenuRoute(
      anchor: anchor,
      items: items,
      frost: frost,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      still: still,
    ),
  );
  chosen?.onSelected();
}

class _AddMenuRoute extends PopupRoute<AddMenuItem> {
  final Rect anchor;
  final List<AddMenuItem> items;
  final ui.Image? frost;
  final bool still;
  _AddMenuRoute({
    required this.anchor,
    required this.items,
    required this.frost,
    required this.barrierLabel,
    required this.still,
  });

  @override
  final String barrierLabel;

  @override
  bool get barrierDismissible => true;

  // Il fondo scuro lo disegna il menu, sopra la foto sfocata
  // ([FrostedBackdrop]): quello della barriera starebbe sotto la foto.
  @override
  Color? get barrierColor => null;

  @override
  void dispose() {
    frost?.dispose();
    super.dispose();
  }

  // Con le animazioni spente nel telefono il menu compare e sparisce subito.
  @override
  Duration get transitionDuration => still ? Duration.zero : const Duration(milliseconds: 250);

  @override
  Duration get reverseTransitionDuration => still ? Duration.zero : const Duration(milliseconds: 200);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    return _AddMenu(anchor: anchor, items: items, frost: frost, animation: animation);
  }
}

class _AddMenu extends StatelessWidget {
  final Rect anchor;
  final List<AddMenuItem> items;
  final ui.Image? frost;
  final Animation<double> animation;
  const _AddMenu({required this.anchor, required this.items, required this.frost, required this.animation});

  // I tempi dentro i 250 ms dell'apertura, in millisecondi: ogni cerchio parte
  // 30 ms dopo quello sotto e cresce in 120; le scritte partono a 90 e
  // scorrono in 100. Chiudendo, lo stesso film all'indietro in 200 ms.
  static const _total = 250.0;
  static const _step = 30.0;
  Animation<double> _at(double start, double length, Curve curve) => animation.drive(
    CurveTween(curve: Interval(start / _total, math.min(1, (start + length) / _total), curve: curve)),
  );

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final l = MaterialLocalizations.of(context);
    const circle = 48.0;
    // Un solo vetro per tutto il menu: la pagina sfocata compare mentre si
    // scurisce, e cerchi, scritte e × sono solo veli sopra.
    return FrostedBehind(
      child: Stack(
        children: [
          Positioned.fill(
            child: FrostedBackdrop(
              image: frost,
              amount: _at(0, _total, Curves.easeOut),
              dim: Colors.black.withValues(alpha: 0.4),
            ),
          ),
          Positioned(
            // I cerchi in colonna sopra il +, centrati su di lui.
            right: size.width - anchor.right + (anchor.width - circle) / 2,
            bottom: size.height - anchor.top + 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Dall'alto: l'ultima scelta in cima, la prima vicino al +.
                for (var i = items.length - 1; i >= 0; i--) ...[
                  _Option(
                    item: items[i],
                    circle: circle,
                    icon: _at(i * _step, 120, Curves.easeOutBack),
                    iconFade: _at(i * _step, 80, Curves.easeOut),
                    label: _at(90 + i * _step, 100, Curves.easeOutCubic),
                  ),
                  if (i > 0) const SizedBox(height: 10),
                ],
              ],
            ),
          ),
          // La × sta dove stava il +, sopra il fondo scuro.
          Positioned.fromRect(
            rect: anchor,
            child: AnimatedBuilder(
              animation: animation,
              builder: (context, _) => AddCircleButton(
                tooltip: l.closeButtonTooltip,
                turns: Curves.easeOut.transform(animation.value) / 8,
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Option extends StatelessWidget {
  final AddMenuItem item;
  final double circle;
  final Animation<double> icon;
  final Animation<double> iconFade;
  final Animation<double> label;
  const _Option({
    required this.item,
    required this.circle,
    required this.icon,
    required this.iconFade,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    void choose() => Navigator.pop(context, item);
    return Semantics(
      container: true,
      button: true,
      label: item.label,
      hint: item.hint,
      onTap: choose,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // La scritta esce da dietro il cerchio, verso sinistra.
            FadeTransition(
              opacity: label,
              child: SlideTransition(
                position: Tween(begin: const Offset(0.25, 0), end: Offset.zero).animate(label),
                child: GlassSurface(
                  shape: const StadiumBorder(),
                  tint: scheme.surfaceContainerHigh,
                  child: InkWell(
                    onTap: choose,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Text(item.label, style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurface)),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            // Il cerchio sale dal + crescendo, con un piccolo rimbalzo.
            FadeTransition(
              opacity: iconFade,
              child: AnimatedBuilder(
                animation: icon,
                builder: (context, child) => Transform.translate(
                  offset: Offset(0, 24 * (1 - icon.value)),
                  child: Transform.scale(scale: 0.4 + 0.6 * icon.value, child: child),
                ),
                child: GlassSurface(
                  shape: const CircleBorder(),
                  tint: scheme.surfaceContainerHigh,
                  child: InkWell(
                    onTap: choose,
                    child: SizedBox.square(
                      dimension: circle,
                      child: Icon(item.icon, color: scheme.primary),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
