// Synthetic-cover sanity checks for NEONBELL cover colour
// extraction (paletteFromRgbaPixels). Each case builds a raw
// RGBA buffer with known colour proportions, mirroring the 64x64
// downscale the extractor samples in the app.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';

typedef _Swatch = ({int r, int g, int b, int a, double fraction});

Uint8List _cover(List<_Swatch> swatches, {int pixels = 4096}) {
  final rgba = Uint8List(pixels * 4);
  var index = 0;
  for (final s in swatches) {
    final count = (pixels * s.fraction).round();
    for (var i = 0; i < count && index < pixels; i++, index++) {
      rgba[index * 4] = s.r;
      rgba[index * 4 + 1] = s.g;
      rgba[index * 4 + 2] = s.b;
      rgba[index * 4 + 3] = s.a;
    }
  }
  // Fill any rounding remainder with the last swatch.
  final last = swatches.last;
  while (index < pixels) {
    rgba[index * 4] = last.r;
    rgba[index * 4 + 1] = last.g;
    rgba[index * 4 + 2] = last.b;
    rgba[index * 4 + 3] = last.a;
    index++;
  }
  return rgba;
}

double _hueOf(Color color) => HSLColor.fromColor(color).hue;

bool _hueNear(double hue, double target, double tolerance) {
  final diff = (hue - target).abs() % 360;
  return (diff > 180 ? 360 - diff : diff) <= tolerance;
}

void main() {
  group('paletteFromRgbaPixels', () {
    test('dominant red cover wins over grey background', () {
      final palette = paletteFromRgbaPixels(
        _cover([
          (r: 200, g: 20, b: 30, a: 255, fraction: 0.6),
          (r: 90, g: 90, b: 90, a: 255, fraction: 0.4),
        ]),
      );
      expect(palette.isIdle, isFalse);
      expect(_hueNear(_hueOf(palette.accent), 356, 20), isTrue);
      expect(palette.gradientColors, hasLength(3));
      expect(palette.gradientColors.first, palette.accent);
    });

    test('dominant blue cover yields blue accent', () {
      final palette = paletteFromRgbaPixels(
        _cover([
          (r: 20, g: 60, b: 220, a: 255, fraction: 0.7),
          (r: 10, g: 10, b: 14, a: 255, fraction: 0.3),
        ]),
      );
      expect(palette.isIdle, isFalse);
      expect(_hueNear(_hueOf(palette.accent), 225, 25), isTrue);
    });

    test('grey/monochrome cover yields idle blue', () {
      final palette = paletteFromRgbaPixels(
        _cover([
          (r: 40, g: 40, b: 40, a: 255, fraction: 0.5),
          (r: 150, g: 150, b: 150, a: 255, fraction: 0.3),
          (r: 230, g: 230, b: 230, a: 255, fraction: 0.2),
        ]),
      );
      expect(palette.isIdle, isTrue);
      expect(palette.accent, DynamicAccent.defaultAccent);
    });

    test('tiny vivid sticker on grey cover stays idle', () {
      final palette = paletteFromRgbaPixels(
        _cover([
          (r: 120, g: 120, b: 120, a: 255, fraction: 0.99),
          (r: 255, g: 0, b: 0, a: 255, fraction: 0.01),
        ]),
      );
      expect(palette.isIdle, isTrue);
    });

    test('vivid minority beats vast pale background', () {
      final palette = paletteFromRgbaPixels(
        _cover([
          (r: 230, g: 200, b: 200, a: 255, fraction: 0.75),
          (r: 0, g: 180, b: 180, a: 255, fraction: 0.25),
        ]),
      );
      expect(palette.isIdle, isFalse);
      expect(_hueNear(_hueOf(palette.accent), 180, 25), isTrue);
    });

    test('transparent pixels are ignored', () {
      final palette = paletteFromRgbaPixels(
        _cover([
          (r: 255, g: 0, b: 0, a: 0, fraction: 0.8),
          (r: 100, g: 100, b: 100, a: 255, fraction: 0.2),
        ]),
      );
      expect(palette.isIdle, isTrue);
    });

    test('empty input yields idle', () {
      expect(paletteFromRgbaPixels(Uint8List(0)).isIdle, isTrue);
    });
  });
}
