import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

/// Gli angoli dell'app: le card, i fogli dal basso e le finestre, i campi.
const cardRadius = 24.0;
const sheetRadius = 28.0;
const fieldRadius = 16.0;

/// Il fondo di card e fogli dal basso: bianco sul grigio chiarissimo dello
/// sfondo in chiaro, un grigio poco più chiaro del quasi nero in scuro.
Color raisedSurface(ColorScheme scheme) =>
    scheme.brightness == Brightness.light ? scheme.surfaceContainerLowest : scheme.surfaceContainer;

ThemeData appTheme(Color seed, Brightness brightness) {
  final base = ThemeData(colorScheme: appColorScheme(seed, brightness), useMaterial3: true);
  final scheme = base.colorScheme;
  final light = brightness == Brightness.light;
  // Campi pieni e tondi, senza bordo: l'etichetta sta dentro il campo e,
  // quando ci si scrive, sotto compare una riga dell'accento.
  UnderlineInputBorder field([BorderSide side = BorderSide.none]) =>
      UnderlineInputBorder(borderRadius: BorderRadius.circular(fieldRadius), borderSide: side);
  return base.copyWith(
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: light ? scheme.surfaceContainerHigh : scheme.surfaceContainerHighest,
      border: field(),
      enabledBorder: field(),
      disabledBorder: field(),
      focusedBorder: field(BorderSide(color: scheme.primary, width: 2)),
      errorBorder: field(BorderSide(color: scheme.error)),
      focusedErrorBorder: field(BorderSide(color: scheme.error, width: 2)),
    ),
    // Card morbide: angoli larghi e niente bordo. In chiaro un'ombra appena,
    // perché il bianco si stacchi anche dal fondo pieno quasi bianco.
    cardTheme: base.cardTheme.copyWith(
      margin: EdgeInsets.zero,
      color: raisedSurface(scheme),
      elevation: light ? 1 : 0,
      shadowColor: scheme.shadow.withValues(alpha: 0.4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(cardRadius)),
      clipBehavior: Clip.antiAlias,
    ),
    chipTheme: base.chipTheme.copyWith(shape: const StadiumBorder()),
    dialogTheme: base.dialogTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(sheetRadius)),
    ),
    // Le icone della barra di stato seguono il tema, non il fondo della barra
    // in alto: con il fondo trasparente (il quadro, la barra sospesa) Flutter
    // le farebbe bianche anche sul tema chiaro.
    appBarTheme: base.appBarTheme.copyWith(
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: brightness == Brightness.dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: brightness,
      ),
    ),
    // Gli avvisi galleggiano sopra la barra sospesa, non da bordo a bordo.
    snackBarTheme: base.snackBarTheme.copyWith(behavior: SnackBarBehavior.floating),
  );
}
