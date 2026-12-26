import 'dart:math' as math;
import 'dart:ui';

import 'package:death_by_slides/game/combat/master_template_boss.dart';
import 'package:death_by_slides/game/theme/palette.dart';
import 'package:flutter_test/flutter_test.dart';

/// The contrast ratio of two colours, as WCAG has it: 1 to 21.
double _contrast(Color a, Color b) {
  final light = [a.computeLuminance(), b.computeLuminance()];
  return (light.reduce(math.max) + 0.05) / (light.reduce(math.min) + 0.05);
}

void main() {
  test('the player’s shots stand out on every board', () {
    final boards = {
      for (final theme in SlideTheme.values) theme.name: theme.floor.floor,
      'legacy': Palette.legacyFloor,
      // Presenter View's audience screen is a wash over the standard board.
      'audience': Color.alphaBlend(
        const Color(0x33B4D44A),
        SlideTheme.values.first.floor.floor,
      ),
    };
    for (final MapEntry(key: name, value: board) in boards.entries) {
      expect(
        math.max(
          _contrast(Palette.playerShot, board),
          _contrast(Palette.playerShotEdge, board),
        ),
        greaterThan(4.5),
        reason: name,
      );
    }
  });
}
