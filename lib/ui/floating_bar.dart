import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'add_menu.dart';
import 'glass.dart';

/// Una scheda della barra in basso.
class FloatingNavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  const FloatingNavItem({required this.icon, required this.selectedIcon, required this.label});
}

/// La barra in basso sospesa: una capsula con le schede, staccata dai bordi,
/// e accanto un cerchio che apre il menu per aggiungere una spesa
/// ([showAddMenu]). Va in
/// [Scaffold.bottomNavigationBar] con [Scaffold.extendBody], così le
/// schermate scorrono sotto e il quadro del giorno si vede tutto intorno; le
/// liste lasciano in fondo [bottomClearance].
///
/// Capsula e cerchio sono di vetro ([GlassSurface]): quello che scorre sotto
/// si intravede sfocato, ma non si legge.
class FloatingNavBar extends StatelessWidget {
  /// Altezza della capsula e diametro del cerchio.
  static const height = 64.0;

  final List<FloatingNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// Il nome del cerchio, per TalkBack e la pressione lunga.
  final String addLabel;

  /// Le scelte del menu del +, dalla più vicina al cerchio.
  final List<AddMenuItem> addItems;

  const FloatingNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    required this.addLabel,
    required this.addItems,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      // Con il testo molto grande le etichette non stanno nella capsula.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Row(
          children: [
            Expanded(
              child: GlassSurface(
                shape: const StadiumBorder(),
                tint: scheme.surfaceContainer,
                child: SizedBox(
                  height: height,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: _Tabs(items: items, selected: selectedIndex, onSelected: onSelected),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            // Il menu parte dal punto esatto del cerchio: lì disegna la sua
            // copia che ruota in una ×.
            Builder(
              builder: (context) => AddCircleButton(
                tooltip: addLabel,
                onPressed: () {
                  final box = context.findRenderObject()! as RenderBox;
                  showAddMenu(context, anchor: box.localToGlobal(Offset.zero) & box.size, items: addItems);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Il cerchio del +, tondo in ogni stato. [turns] lo ruota: a 1/8 di giro il
/// + diventa una ×, ed è così che lo disegna il menu aperto.
class AddCircleButton extends StatelessWidget {
  final String tooltip;
  final VoidCallback onPressed;
  final double turns;
  const AddCircleButton({super.key, required this.tooltip, required this.onPressed, this.turns = 0});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Il + è l'accento pieno della schermata.
    return GlassSurface(
      shape: const CircleBorder(),
      tint: scheme.primary,
      accent: true,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Transform.rotate(angle: turns * 2 * math.pi, child: const Icon(Icons.add)),
        style: IconButton.styleFrom(
          fixedSize: const Size.square(FloatingNavBar.height),
          shape: const CircleBorder(),
          iconSize: 28,
          foregroundColor: scheme.onPrimary,
        ),
      ),
    );
  }
}

/// Le schede, con dietro la pillola di quella scelta. Cambiando scheda la
/// pillola scivola come una goccia: il bordo davanti parte subito, quello
/// dietro lo segue in ritardo e arriva con un piccolo rimbalzo, così prima si
/// allunga verso la nuova scheda e poi ci si ritira sopra.
class _Tabs extends StatefulWidget {
  final List<FloatingNavItem> items;
  final int selected;
  final ValueChanged<int> onSelected;
  const _Tabs({required this.items, required this.selected, required this.onSelected});

  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> with SingleTickerProviderStateMixin {
  late final _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 450), value: 1);

  // Da dove parte la pillola, in schede: il bordo sinistro e quello destro.
  late double _fromLeft = widget.selected.toDouble();
  late double _fromRight = _fromLeft + 1;

  // Il bordo davanti arriva in metà del tempo; quello dietro parte piano e
  // supera appena la scheda (3%) prima di fermarsi.
  static const _lead = Interval(0, 0.5, curve: Curves.easeOutCubic);
  static const _trail = Interval(0.2, 1, curve: Cubic(0.55, 0, 0.35, 1.25));

  /// I bordi della pillola adesso, mentre va verso la scheda [target].
  (double, double) _edges(int target) {
    final left = target.toDouble(), right = left + 1;
    final toTheRight = left > _fromLeft;
    final t = _move.value;
    return (
      lerpDouble(_fromLeft, left, (toTheRight ? _trail : _lead).transform(t))!,
      lerpDouble(_fromRight, right, (toTheRight ? _lead : _trail).transform(t))!,
    );
  }

  @override
  void didUpdateWidget(_Tabs old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected) return;
    // Riparte da dove si trova, anche a metà corsa.
    final (left, right) = _edges(old.selected);
    _fromLeft = left;
    _fromRight = right;
    if (MediaQuery.disableAnimationsOf(context)) {
      _move.value = 1;
    } else {
      _move.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Sul vetro una pillola velata, non un grigio pieno.
    final pill = glassAvailable(context) ? scheme.onSurface.withValues(alpha: 0.1) : scheme.surfaceContainerHighest;
    final n = widget.items.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final tab = constraints.maxWidth / n;
        return Stack(
          fit: StackFit.expand,
          children: [
            AnimatedBuilder(
              animation: _move,
              builder: (context, _) {
                final (left, right) = _edges(widget.selected);
                return Positioned(
                  left: left * tab,
                  width: (right - left) * tab,
                  top: 0,
                  bottom: 0,
                  child: DecoratedBox(decoration: ShapeDecoration(shape: const StadiumBorder(), color: pill)),
                );
              },
            ),
            Row(
              children: [
                for (var i = 0; i < n; i++)
                  Expanded(
                    child: _Tab(
                      item: widget.items[i],
                      selected: i == widget.selected,
                      onTap: () => widget.onSelected(i),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Tab extends StatelessWidget {
  final FloatingNavItem item;
  final bool selected;
  final VoidCallback onTap;
  const _Tab({required this.item, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // La scheda scelta: icona e scritta nel colore di accento, sopra la
    // pillola di [_Tabs].
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      child: Material(
        type: MaterialType.transparency,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(selected ? item.selectedIcon : item.icon, size: 22, color: color),
              const SizedBox(height: 2),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lo spazio da lasciare in fondo a una lista che scorre sotto la barra: lo
/// Scaffold con extendBody mette l'altezza della barra nel padding in basso,
/// più un po' d'aria perché l'ultima card non tocchi la capsula.
double bottomClearance(BuildContext context) => MediaQuery.paddingOf(context).bottom + 16;
