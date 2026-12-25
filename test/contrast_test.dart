import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rada/theme/themes.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return max(x, y) / min(x, y);
}

/// WCAG AA asks for 4.5 : 1 in small text.
void main() {
  for (final t in allThemes) {
    test('${t.name}: every text colour can be read on the page and on cards',
        () {
      for (final (name, color) in [
        ('primary', t.textPrimary),
        ('secondary', t.textSecondary),
        ('accent', t.accent),
        ('success', t.success),
        ('warning', t.warning),
        ('error', t.error),
      ]) {
        for (final under in [t.surface, t.surfaceAlt]) {
          expect(_contrast(color, under), greaterThanOrEqualTo(4.5),
              reason: name);
        }
      }
    });
  }
}
