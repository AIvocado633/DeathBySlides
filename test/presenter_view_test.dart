import 'package:death_by_slides/game/combat/presenter_view_boss.dart';
import 'package:death_by_slides/game/combat/projectiles.dart';
import 'package:death_by_slides/game/components/player.dart';
import 'package:death_by_slides/game/components/result_panel.dart';
import 'package:death_by_slides/game/death_by_slides_game.dart';
import 'package:death_by_slides/game/levels.dart';
import 'package:death_by_slides/game/pages/arena_page.dart';
import 'package:flame/components.dart';
import 'package:flame_test/flame_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'arena_harness.dart';

const int _level = 10;
const double _middle = 450;

DeathBySlidesGame _game() => DeathBySlidesGame(unlockAll: true);

Future<(ArenaPage, PresenterViewBoss)> _open(DeathBySlidesGame game) async {
  final arena = await openArena(game, level: _level);
  advance(game, 1 / 60);
  await game.ready();
  return (arena, arena.boss as PresenterViewBoss);
}

List<T> _shots<T extends Projectile>(ArenaPage arena) =>
    arena.floor.children.whereType<T>().toList();

/// Swaps the displays now, and waits for it to be done.
Future<void> _swap(DeathBySlidesGame game, PresenterViewBoss boss) async {
  boss.announceSwap();
  advance(
    game,
    PresenterViewBoss.swapWarning + PresenterViewBoss.swapTime + 0.05,
  );
  await game.ready();
}

void main() {
  test('it is the last slide of the deck', () {
    expect(kLevels.last.number, _level);
  });

  test('throws slower than the grace window', () {
    expect(
      PresenterViewBoss.fireInterval,
      greaterThan(Player.invulnerableFor),
    );
  });

  group('Presenter View boss', () {
    testWithGame<DeathBySlidesGame>(
      'the player is on the left screen, its image and the boss on the right',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        final player = arena.player;
        expect(player.position.x, closeTo(_middle / 2, 1));
        expect(boss.image.position.x, closeTo(_middle * 1.5, 1));
        expect(boss.position.x, greaterThan(_middle));
        expect(boss.audience, Display.right);

        // Which moves the other way round, and is as small as the player.
        hold(player, {LogicalKeyboardKey.keyA, LogicalKeyboardKey.keyW});
        player.takeHit();
        advance(game, 0.3);
        expect(
          boss.image.position.x,
          closeTo(2 * _middle - player.position.x, 1e-6),
        );
        expect(boss.image.position.y, closeTo(player.position.y, 1e-6));
        expect(
          boss.image.scaledSize.x,
          closeTo(player.scaledSize.x, 1e-6),
        );
      },
    );

    testWithGame<DeathBySlidesGame>(
      'the player cannot leave its screen',
      _game,
      (game) async {
        final (arena, _) = await _open(game);
        hold(arena.player, {LogicalKeyboardKey.keyD});
        advance(game, 1.2);
        final edge = arena.player.position.x + arena.player.scaledSize.x / 2;
        expect(edge, closeTo(_middle, 1e-6));
      },
    );

    testWithGame<DeathBySlidesGame>(
      'shots leave whoever is on the audience’s screen, the way they face',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        final player = arena.player;
        // Walking right is what turns the aim right.
        hold(player, {LogicalKeyboardKey.keyD});
        advance(game, 1 / 60);
        hold(player, {});
        player.fire();
        await game.ready();
        final mirrored = _shots<BulletPoint>(arena).single;
        expect(mirrored.position.x, greaterThan(_middle));
        expect(mirrored.velocity.x, lessThan(0));

        await _swap(game, boss);
        expect(boss.audience, Display.left);
        expect(boss.position.x, lessThan(_middle));
        player.fire();
        await game.ready();
        final direct = _shots<BulletPoint>(arena).single;
        expect(direct.position, player.position);
        expect(direct.velocity.x, greaterThan(0));
      },
    );

    testWithGame<DeathBySlidesGame>(
      'what hits the image hits the player, once per grace window',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        final full = arena.player.health.current;
        for (final dx in [40.0, -40.0]) {
          arena.floor.add(
            NotePage(
              position: boss.image.position + Vector2(dx, 40),
              velocity: Vector2.zero(),
            ),
          );
        }
        await game.ready();
        advance(game, 0.05);
        await game.ready();
        expect(arena.player.health.current, full - 1);
        expect(_shots<NotePage>(arena), isEmpty);
      },
    );

    testWithGame<DeathBySlidesGame>(
      'no shot crosses from one screen to the other',
      _game,
      (game) async {
        final (arena, _) = await _open(game);
        arena.floor.addAll([
          NotePage(position: Vector2(480, 200), velocity: Vector2(-300, 0)),
          BulletPoint(position: Vector2(420, 200), velocity: Vector2(300, 0)),
        ]);
        await game.ready();
        advance(game, 0.3);
        await game.ready();
        expect(_shots<Projectile>(arena), isEmpty);
      },
    );

    for (final display in Display.values) {
      testWithGame<DeathBySlidesGame>(
        'with the audience on the ${display.name}, notes fall on the other '
        'screen only, and miss whoever stands in the marked gap',
        _game,
        (game) async {
          final (arena, boss) = await _open(game);
          if (display != boss.audience) {
            await _swap(game, boss);
          }
          final presenterIsLeft = display == Display.right;
          // Every gap, wherever it comes up, leaves room at full size.
          for (var round = 0; round < 8; round++) {
            boss.readNotes();
            final gap = boss.gap!;
            expect(gap < _middle, presenterIsLeft);
            arena.player.position.setValues(
              presenterIsLeft ? gap : 2 * _middle - gap,
              330,
            );
            final full = arena.player.health.current;
            advance(game, PresenterViewBoss.notesWarning + 0.1);
            await game.ready();
            final notes = _shots<NotePage>(arena);
            expect(notes, isNotEmpty);
            expect(
              notes.every((n) => (n.position.x < _middle) == presenterIsLeft),
              isTrue,
            );
            advance(game, 1.8);
            await game.ready();
            expect(arena.player.health.current, full, reason: 'gap at $gap');
            for (final note in _shots<NotePage>(arena)) {
              note.removeFromParent();
            }
          }
        },
      );
    }

    testWithGame<DeathBySlidesGame>(
      'swaps by itself, and clears both screens as it lands',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        final seen = <PresenterPhase>{};
        for (var t = 0.0; t < 20 && boss.audience == Display.right; t += 0.1) {
          advance(game, 0.1);
          await game.ready();
          seen.add(boss.phase);
        }
        expect(seen, PresenterPhase.values.toSet());
        expect(boss.audience, Display.left);
        expect(_shots<Projectile>(arena), isEmpty);
      },
    );

    testWithGame<DeathBySlidesGame>(
      'its health text is the notes alone, without its name',
      _game,
      (game) async {
        final (arena, _) = await _open(game);
        final texts = arena.children.whereType<TextComponent>().map(
          (t) => t.text,
        );
        expect(texts, contains('12 notes left'));
      },
    );

    testWithGame<DeathBySlidesGame>(
      'its health is its notes, and it swaps sooner from halfway on',
      _game,
      (game) async {
        final (_, boss) = await _open(game);
        expect(boss.readout, '12 notes left');
        expect(boss.roundsPerSwap, 2);
        boss.takeHit(boss.totalHits ~/ 2);
        expect(boss.readout, '6 notes left');
        expect(boss.roundsPerSwap, 1);
        boss.takeHit(boss.remainingHits - 1);
        expect(boss.readout, '1 note left');
      },
    );

    testWithGame<DeathBySlidesGame>(
      'closed: the image goes, shots are the player’s own, the show ends',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        boss.takeHit(boss.remainingHits);
        expect(boss.readout, 'closed');
        expect(arena.player.shotSource, isNull);
        await game.ready();
        expect(arena.floor.children.whereType<MirrorImage>(), isEmpty);
        advance(game, 0.6);
        await game.ready();
        expect(arena.isResolved, isTrue);
        expect(arena.children.whereType<ResultPanel>(), isEmpty);
      },
    );
  });
}
