import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'add_menu.dart';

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
/// Fondo pieno, non trasparente: senza sfocatura i testi che passano sotto
/// si leggerebbero attraverso la barra.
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
    // Il bordino sottile stacca la barra dal fondo anche dove l'ombra non si
    // vede, come nel tema scuro.
    final edge = BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6));
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      // Con il testo molto grande le etichette non stanno nella capsula.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Row(
          children: [
            Expanded(
              child: Material(
                color: scheme.surfaceContainer,
                surfaceTintColor: Colors.transparent,
                elevation: 3,
                shape: StadiumBorder(side: edge),
                clipBehavior: Clip.antiAlias,
                child: SizedBox(
                  height: height,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Row(
                      children: [
                        for (var i = 0; i < items.length; i++)
                          Expanded(
                            child: _Tab(item: items[i], selected: i == selectedIndex, onTap: () => onSelected(i)),
                          ),
                      ],
                    ),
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
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Transform.rotate(angle: turns * 2 * math.pi, child: const Icon(Icons.add)),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(FloatingNavBar.height),
        shape: const CircleBorder(),
        iconSize: 28,
        // Il + è l'accento pieno della schermata.
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 3,
        shadowColor: scheme.shadow,
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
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
    // La scheda scelta: icona e scritta nel colore di accento, su una pillola grigia.
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // La pillola della scheda scelta, sotto l'increspatura del tocco.
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: selected ? scheme.surfaceContainerHighest : scheme.surfaceContainerHighest.withValues(alpha: 0),
            ),
          ),
          Material(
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
        ],
      ),
    );
  }
}

/// Lo spazio da lasciare in fondo a una lista che scorre sotto la barra: lo
/// Scaffold con extendBody mette l'altezza della barra nel padding in basso,
/// più un po' d'aria perché l'ultima card non tocchi la capsula.
double bottomClearance(BuildContext context) => MediaQuery.paddingOf(context).bottom + 16;
