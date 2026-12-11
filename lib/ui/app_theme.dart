import 'package:flutter/material.dart';

/// I colori dell'app: l'accento viene da [seed], il colore scelto nelle
/// impostazioni; sfondi, card, barre e bordi sono grigi veri, chiari o scuri,
/// presi dalla variante monocroma dello stesso tema. Così l'accento resta per
/// ciò che deve spiccare (il +, la scheda scelta, i pulsanti, il mese nei
/// grafici) e non tinge tutto il resto.
ColorScheme appColorScheme(Color seed, Brightness brightness) {
  final accent = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  final gray = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
  );
  return accent.copyWith(
    surface: gray.surface,
    onSurface: gray.onSurface,
    onSurfaceVariant: gray.onSurfaceVariant,
    surfaceDim: gray.surfaceDim,
    surfaceBright: gray.surfaceBright,
    surfaceContainerLowest: gray.surfaceContainerLowest,
    surfaceContainerLow: gray.surfaceContainerLow,
    surfaceContainer: gray.surfaceContainer,
    surfaceContainerHigh: gray.surfaceContainerHigh,
    surfaceContainerHighest: gray.surfaceContainerHighest,
    outline: gray.outline,
    outlineVariant: gray.outlineVariant,
    inverseSurface: gray.inverseSurface,
    onInverseSurface: gray.onInverseSurface,
    // Niente velo dell'accento sulle superfici in rilievo.
    surfaceTint: Colors.transparent,
  );
}

ThemeData appTheme(Color seed, Brightness brightness) {
  final base = ThemeData(colorScheme: appColorScheme(seed, brightness), useMaterial3: true);
  return base.copyWith(
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    cardTheme: base.cardTheme.copyWith(margin: EdgeInsets.zero),
    // Gli avvisi galleggiano sopra la barra sospesa, non da bordo a bordo.
    snackBarTheme: base.snackBarTheme.copyWith(behavior: SnackBarBehavior.floating),
  );
}
