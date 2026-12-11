import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_theme.dart';

/// I fogli dal basso dell'app: staccati dai bordi dello schermo e tondi su
/// tutti gli angoli, con lo stesso fondo delle card. Si chiudono come gli
/// altri: trascinando giù, toccando fuori o con indietro.
Future<T?> showFloatingSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    // Senza, il foglio aperto a tutta altezza finisce sotto la barra di stato.
    useSafeArea: true,
    // Il foglio vero è trasparente: si vede la card di [FloatingSheet].
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (context) => FloatingSheet(child: builder(context)),
  );
}

/// La card sospesa di [showFloatingSheet]: il trattino per trascinarla in cima
/// e sotto [child]. Sta sopra la tastiera quando c'è, se no sopra la barra dei
/// gesti; dentro, [child] non deve più tenerne conto.
class FloatingSheet extends StatelessWidget {
  final Widget child;
  const FloatingSheet({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final media = MediaQuery.of(context);
    final bottom = math.max(media.viewInsets.bottom, media.padding.bottom) + 12;
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, bottom),
      child: Material(
        color: raisedSurface(scheme),
        elevation: 3,
        shadowColor: scheme.shadow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(sheetRadius)),
        clipBehavior: Clip.antiAlias,
        child: MediaQuery(
          data: media.removePadding(removeBottom: true).removeViewInsets(removeBottom: true),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [const _DragHandle(), Flexible(child: child)],
          ),
        ),
      ),
    );
  }
}

/// Il trattino in cima: si trascina tutto il foglio, ma per TalkBack è il
/// pulsante che lo chiude, come quello di Material.
class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      onTap: () => Navigator.maybePop(context),
      child: SizedBox(
        height: 40,
        child: Center(
          child: Container(
            width: 32,
            height: 4,
            decoration: BoxDecoration(
              color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }
}
