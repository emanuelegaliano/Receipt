import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_app/app_services.dart';
import 'package:receipt_app/ui/app_theme.dart';

/// L'accento serve come accento: sfondi, card e bordi sono grigi veri con
/// qualunque colore scelto, in chiaro e in scuro.
void main() {
  bool gray(Color c) {
    final r = (c.r * 255).round(), g = (c.g * 255).round(), b = (c.b * 255).round();
    return (r - g).abs() <= 1 && (g - b).abs() <= 1 && (r - b).abs() <= 1;
  }

  // Tutti i colori proposti nelle impostazioni, più uno scelto con la ruota.
  for (final seed in [...accentColors, const Color(0xFFE0B000)]) {
    for (final brightness in Brightness.values) {
      test('sfondi grigi con ${seed.toARGB32().toRadixString(16)} in ${brightness.name}', () {
        final s = appColorScheme(seed, brightness);
        final neutral = {
          'surface': s.surface,
          'onSurface': s.onSurface,
          'onSurfaceVariant': s.onSurfaceVariant,
          'surfaceContainerLowest': s.surfaceContainerLowest,
          'surfaceContainerLow': s.surfaceContainerLow,
          'surfaceContainer': s.surfaceContainer,
          'surfaceContainerHigh': s.surfaceContainerHigh,
          'surfaceContainerHighest': s.surfaceContainerHighest,
          'outline': s.outline,
          'outlineVariant': s.outlineVariant,
          'inverseSurface': s.inverseSurface,
        };
        for (final MapEntry(:key, :value) in neutral.entries) {
          expect(gray(value), isTrue, reason: '$key = $value');
        }
        // Chiaro quasi bianco, scuro quasi nero.
        final lum = s.surface.computeLuminance();
        expect(brightness == Brightness.light ? lum > 0.85 : lum < 0.02, isTrue, reason: 'surface $lum');
        // L'accento resta quello scelto: uguale al tema normale.
        expect(s.primary, ColorScheme.fromSeed(seedColor: seed, brightness: brightness).primary);
      });
    }
  }

  test('icone della barra di stato scure in chiaro e chiare in scuro, anche con la barra in alto trasparente', () {
    expect(appTheme(accentColors.first, Brightness.light).appBarTheme.systemOverlayStyle!.statusBarIconBrightness, Brightness.dark);
    expect(appTheme(accentColors.first, Brightness.dark).appBarTheme.systemOverlayStyle!.statusBarIconBrightness, Brightness.light);
  });

  test('il verde di partenza dà ancora un accento colorato', () {
    expect(gray(appColorScheme(accentColors.first, Brightness.light).primary), isFalse);
  });
}
