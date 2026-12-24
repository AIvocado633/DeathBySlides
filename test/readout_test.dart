import 'dart:io';

import 'package:death_by_slides/game/death_by_slides_game.dart';
import 'package:death_by_slides/game/levels.dart';
import 'package:flame/components.dart';
import 'package:flame_test/flame_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'arena_harness.dart';

/// Readouts that only come up later in a fight and may be wider than the
/// first one.
const Map<int, List<String>> _later = {
  3: ['master only'],
  5: ['1.25 cm', '0.75 cm', '0.25 cm'],
  6: ['converted'],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // The game's own font: the test font is far wider.
    final loader = FontLoader('Atkinson Hyperlegible');
    for (final file in Directory('assets/fonts').listSync().whereType<File>()) {
      if (file.path.endsWith('.ttf')) {
        loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        );
      }
    }
    await loader.load();
  });

  for (final level in kLevels) {
    testWithGame<DeathBySlidesGame>(
      '${level.boss}: its health text stays beside the arena',
      () => DeathBySlidesGame(unlockAll: true),
      (game) async {
        final arena = await openArena(game, level: level.number);
        // Some features only have their parts to count a frame later.
        advance(game, 1 / 60);
        await game.ready();
        advance(game, 1 / 60);
        final text = arena.children.whereType<TextComponent>().singleWhere(
          (component) => component.text == arena.boss.readout,
        );
        final edge = arena.floor.toRect().right;
        for (final readout in [text.text, ...?_later[level.number]]) {
          text.text = readout;
          expect(text.toRect().left, greaterThan(edge + 8), reason: readout);
        }
      },
    );
  }
}
