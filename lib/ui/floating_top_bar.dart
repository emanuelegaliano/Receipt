import 'package:flutter/material.dart';

import '../app_services.dart';
import '../art/art_ui.dart';
import 'glass.dart';

/// La barra in alto: un titolo grande e le icone raccolte in una capsula
/// sospesa, come la barra in basso; nelle pagine che si aprono sopra, a
/// sinistra, il pulsante per tornare indietro in un cerchio sospeso. Non ha
/// fondo: va in uno Scaffold con extendBodyBehindAppBar, che fa scorrere il
/// contenuto fin sotto il titolo, e il corpo va dentro [EdgeFade], che lo
/// sfuma prima che ci arrivi. Le liste lasciano in cima [topClearance].
class FloatingAppBar extends StatelessWidget implements PreferredSizeWidget {
  static const height = 64.0;

  final String title;

  /// Pulsanti a icona (IconButton). La "i" del quadro ([PaintingInfoButton])
  /// sparisce con lo sfondo spento: se resta sola non lascia una capsula vuota.
  final List<Widget> actions;

  const FloatingAppBar({super.key, required this.title, this.actions = const []});

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    if (!actions.any((a) => a is PaintingInfoButton)) return _bar(context, actions);
    final art = AppServices.of(context).art;
    return ListenableBuilder(
      listenable: art,
      builder: (context, _) => _bar(context, [
        for (final a in actions)
          if (a is! PaintingInfoButton || PaintingInfoButton.shownFor(art)) a,
      ]),
    );
  }

  Widget _bar(BuildContext context, List<Widget> shown) {
    final theme = Theme.of(context);
    final route = ModalRoute.of(context);
    final back = route?.impliesAppBarDismissal ?? false;
    final close = route is PageRoute && route.fullscreenDialog;
    return AppBar(
      toolbarHeight: height,
      // Il fondo resta trasparente anche quando il contenuto ci scorre sotto,
      // e i tocchi fuori da titolo e icone arrivano al contenuto.
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      leading: back
          ? Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Center(child: FloatingActions(children: [close ? const CloseButton() : const BackButton()])),
            )
          : null,
      leadingWidth: back ? 12 + 48 : null,
      centerTitle: false,
      titleSpacing: back ? 12 : 20,
      title: Text(title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
      actions: [if (shown.isNotEmpty) FloatingActions(children: shown), const SizedBox(width: 12)],
    );
  }
}

/// Icone raccolte in una capsula sospesa, con lo stesso fondo e lo stesso
/// bordino della barra in basso. Con un'icona sola è un cerchio.
class FloatingActions extends StatelessWidget {
  final List<Widget> children;
  const FloatingActions({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Sotto le capsule in alto il contenuto sfuma: il vetro ha senso solo se
    // dietro c'è il quadro.
    return GlassSurface(
      shape: const StadiumBorder(),
      tint: scheme.surfaceContainer,
      onlyOverArt: true,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: children.length > 1 ? 2 : 0),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

/// Sfuma [child] verso il trasparente sotto la barra in alto e sotto quella in
/// basso: quello che scorre via sparisce piano invece di tagliarsi di netto o
/// di spuntare tra la capsula e il fondo dello schermo. Si vede quello che
/// c'è dietro, il quadro o il fondo pieno. Le due barre sono il padding del
/// MediaQuery (extendBodyBehindAppBar in alto, extendBody in basso).
class EdgeFade extends StatelessWidget {
  final Widget child;
  const EdgeFade({super.key, required this.child});

  static const _clear = Color(0x00000000);
  static const _solid = Color(0xFF000000);

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) {
        final h = rect.height;
        double at(double y) => h <= 0 ? 0 : (y / h).clamp(0.0, 1.0);
        final top = pad.top;
        final bottom = h - pad.bottom;
        return LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [_clear, _clear, _solid, _solid, _clear, _clear],
          // In cima: sparito poco sotto il titolo, pieno dove inizia la lista
          // (8 punti sotto la barra), così a riposo non sfuma niente. In
          // fondo: pieno fino a 24 punti sopra la capsula, sparito poco dopo
          // il suo bordo.
          // Col vetro in basso il contenuto passa sotto la capsula, perché è
          // lì che il vetro si vede: pieno fino a 16 punti dentro la capsula,
          // sparito 8 punti prima del suo bordo basso, così tra la capsula e
          // il fondo dello schermo non spunta niente.
          stops: glassAvailable(context)
              ? [0, at(top - 16), at(top + 8), at(bottom + 16), at(bottom + 56), 1]
              : [0, at(top - 16), at(top + 8), at(bottom - 24), at(bottom + 8), 1],
        ).createShader(rect);
      },
      child: child,
    );
  }
}

/// Lo spazio da lasciare in cima a una lista che scorre sotto la barra in
/// alto: la barra stessa e la barra di stato (lo Scaffold con
/// extendBodyBehindAppBar le mette nel padding in alto), più un po' d'aria.
/// [context] deve stare dentro il corpo dello Scaffold, non sopra: lì il
/// padding è ancora solo la barra di stato.
double topClearance(BuildContext context) => MediaQuery.paddingOf(context).top + 8;
