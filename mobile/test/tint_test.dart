import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/theme.dart';
import 'package:musify/tint.dart';

Uint8List picture(Map<int, int> colors) => Uint8List.fromList([
  for (final MapEntry(key: color, value: pixels) in colors.entries)
    for (var i = 0; i < pixels; i++) ...[color >> 16 & 255, color >> 8 & 255, color & 255, 255],
]);

void main() {
  test('the colour that catches the eye, not the one there is most of', () {
    final color = mainColor(picture({0x101010: 700, 0x6b5f58: 200, 0x1050d0: 124}))!;
    expect(HSVColor.fromColor(color).hue, closeTo(220, 10));
    // Reds lie on both ends of the scale and still count as one colour.
    expect(
      HSVColor.fromColor(mainColor(picture({0xd01020: 60, 0xd02010: 60, 0x20a040: 80}))!).saturation,
      greaterThan(.8),
    );
    expect(mainColor(picture({0x000000: 500, 0x888888: 300, 0xffffff: 224})), null);
  });

  test('words can be read on every tint', () {
    double contrast(Color a, Color b) {
      final light = [a.computeLuminance(), b.computeLuminance()];
      return (light.reduce(max) + .05) / (light.reduce(min) + .05);
    }

    for (final tint in [
      Tint.plain,
      for (var hue = 0; hue < 360; hue += 10)
        for (final strength in [.05, .5, 1.0]) Tint.of(HSLColor.fromAHSL(1, hue.toDouble(), strength, .5).toColor()),
    ]) {
      expect(contrast(neutral400, tint.back), greaterThan(4.5)); // The artists in the small player.
      expect(contrast(Color.alphaBlend(const Color(0xc7ffffff), tint.back), tint.back), greaterThan(4.5));
      expect(contrast(tint.accent, tint.back), greaterThan(4.5));
      expect(contrast(Colors.black, tint.accent), greaterThan(4.5));
    }
  });
}
