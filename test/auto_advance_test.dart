import 'package:death_by_slides/game/combat/auto_advance_boss.dart';
import 'package:death_by_slides/game/combat/projectiles.dart';
import 'package:death_by_slides/game/components/arena_floor.dart';
import 'package:death_by_slides/game/components/player.dart';
import 'package:death_by_slides/game/components/result_panel.dart';
import 'package:death_by_slides/game/death_by_slides_game.dart';
import 'package:death_by_slides/game/levels.dart';
import 'package:death_by_slides/game/pages/arena_page.dart';
import 'package:death_by_slides/game/save/save_data.dart';
import 'package:death_by_slides/game/save/save_store.dart';
import 'package:flame/components.dart';
import 'package:flame_test/flame_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'arena_harness.dart';

const int _level = 8;

DeathBySlidesGame _game() => DeathBySlidesGame(unlockAll: true);

Future<(ArenaPage, AutoAdvanceBoss)> _open(DeathBySlidesGame game) async {
  final arena = await openArena(game, level: _level);
  advance(game, 1 / 60);
  await game.ready();
  return (arena, arena.boss as AutoAdvanceBoss);
}

/// The keys that walk against each transition.
const _against = {
  SlideTransition.pushLeft: LogicalKeyboardKey.keyD,
  SlideTransition.pushRight: LogicalKeyboardKey.keyA,
  SlideTransition.pushUp: LogicalKeyboardKey.keyS,
  SlideTransition.pushDown: LogicalKeyboardKey.keyW,
  SlideTransition.collapse: LogicalKeyboardKey.keyD,
};

/// Where the player is worst off when each transition starts.
Vector2 _worstStart(SlideTransition transition, Vector2 arena) =>
    switch (transition) {
      SlideTransition.pushLeft => Vector2(0, arena.y / 2),
      SlideTransition.pushRight => Vector2(arena.x, arena.y / 2),
      SlideTransition.pushUp => Vector2(arena.x / 2, 0),
      SlideTransition.pushDown => Vector2(arena.x / 2, arena.y),
      SlideTransition.collapse => arena / 2,
    };

void main() {
  test('it is the last slide of the deck', () {
    expect(kLevels.last.number, _level);
  });

  test('throws slower than the grace window', () {
    expect(AutoAdvanceBoss.fireInterval, greaterThan(Player.invulnerableFor));
  });

  group('Auto-Advance boss', () {
    testWithGame<DeathBySlidesGame>(
      'its health is the slides left, and the fewer, the less time each gets',
      _game,
      (game) async {
        final (_, boss) = await _open(game);
        expect(boss.readout, '8 slides left');
        expect(boss.holdTime, AutoAdvanceBoss.longestHold);

        boss.takeHit(AutoAdvanceBoss.hitsPerSlide);
        expect(boss.readout, '7 slides left');
        expect(boss.holdTime, lessThan(AutoAdvanceBoss.longestHold));

        boss.takeHit(boss.remainingHits - 1);
        expect(boss.readout, '1 slide left');
        expect(boss.holdTime, AutoAdvanceBoss.shortestHold);
      },
    );

    testWithGame<DeathBySlidesGame>(
      'a hit holds the slide a moment longer, never past its full time',
      _game,
      (game) async {
        final (_, boss) = await _open(game);
        advance(game, 1);
        final before = boss.untilNext;
        boss.takeHit();
        expect(
          boss.untilNext,
          closeTo(before + AutoAdvanceBoss.holdPerHit, 1e-6),
        );
        boss.takeHit(12);
        expect(boss.untilNext, lessThanOrEqualTo(boss.holdTime));
      },
    );

    testWithGame<DeathBySlidesGame>(
      'it advances by itself, and gives every slide a look of its own',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        expect(boss.phase, AdvancePhase.holding);
        advance(game, AutoAdvanceBoss.longestHold);
        expect(boss.phase, AdvancePhase.warning);
        expect(boss.transition, isNotNull);
        advance(
          game,
          AutoAdvanceBoss.warning + AutoAdvanceBoss.moveTime + 0.1,
        );
        expect(boss.phase, AdvancePhase.holding);
        expect(boss.transition, isNull);
        expect(arena.floor.look, isNot(FloorLook.standard));
        await game.ready();
        expect(arena.floor.children.whereType<TransitionOverlay>(), isEmpty);
      },
    );

    for (final transition in SlideTransition.values) {
      testWithGame<DeathBySlidesGame>(
        '${transition.label} catches a player who only stands there',
        _game,
        (game) async {
          final (arena, boss) = await _open(game);
          arena.player.position.setFrom(
            arena.floor.clampInside(
              _worstStart(transition, arena.floor.size),
              arena.player.scaledSize,
            ),
          );
          final full = arena.player.health.current;
          boss.announce(transition);
          advance(
            game,
            AutoAdvanceBoss.warning + AutoAdvanceBoss.moveTime - 0.1,
          );
          expect(arena.player.health.current, full, reason: 'not landed yet');
          advance(game, 0.15);
          expect(arena.player.health.current, full - 1);
        },
      );

      testWithGame<DeathBySlidesGame>(
        '${transition.label} can be escaped from its worst spot, even by '
        'someone who only starts walking once it moves',
        _game,
        (game) async {
          final (arena, boss) = await _open(game);
          boss.announce(transition);
          advance(game, AutoAdvanceBoss.warning);
          arena.player.position.setFrom(
            arena.floor.clampInside(
              _worstStart(transition, arena.floor.size),
              arena.player.scaledSize,
            ),
          );
          final full = arena.player.health.current;
          hold(arena.player, {_against[transition]!});
          advance(game, AutoAdvanceBoss.moveTime + 0.05);
          expect(boss.phase, AdvancePhase.holding);
          expect(arena.player.health.current, full);
        },
      );
    }

    testWithGame<DeathBySlidesGame>(
      'a transition carries shots along with the player, on both sides',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        boss.announce(SlideTransition.pushRight);
        advance(game, AutoAdvanceBoss.warning + 0.02);
        final shots = [
          BulletPoint(position: Vector2(300, 300), velocity: Vector2.zero()),
          ThrownSlide(position: Vector2(200, 350), velocity: Vector2.zero()),
        ];
        arena.floor.addAll(shots);
        await game.ready();
        final before = [
          for (final body in [arena.player, ...shots]) body.position.x,
        ];
        advance(game, 0.5);
        for (final (i, body) in [arena.player, ...shots].indexed) {
          expect(
            body.position.x - before[i],
            closeTo(AutoAdvanceBoss.carrySpeed * 0.5, 0.5),
          );
        }
      },
    );

    testWithGame<DeathBySlidesGame>(
      'never carries the player out of the arena',
      _game,
      (game) async {
        final (arena, _) = await _open(game);
        arena.player.carry(Vector2(5000, -5000));
        final half = arena.player.scaledSize.x / 2;
        expect(arena.player.position.x, arena.floor.size.x - half);
        expect(arena.player.position.y, half);
      },
    );

    testWithGame<DeathBySlidesGame>(
      'stopped: a plain slide, nothing in the air, and the show ends',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        boss.announce(SlideTransition.collapse);
        await game.ready();
        boss.takeHit(boss.remainingHits);
        expect(boss.readout, 'stopped');
        expect(arena.floor.look, FloorLook.standard);
        await game.ready();
        expect(arena.floor.children.whereType<TransitionOverlay>(), isEmpty);
        expect(arena.floor.children.whereType<EnemyShot>(), isEmpty);
        advance(game, 0.6);
        await game.ready();
        expect(arena.isResolved, isTrue);
        expect(arena.children.whereType<ResultPanel>(), isEmpty);
      },
    );

    testWithGame<DeathBySlidesGame>(
      "Pep Talk's slower shots slow the transitions, and announce them longer",
      () => DeathBySlidesGame(
        unlockAll: true,
        saveStore: InMemorySaveStore(
          SaveData(
            settings: const Settings(pepTalk: PepTalk(slowerShots: true)),
          ).encode(),
        ),
      ),
      (game) async {
        await _open(game);
        expect(
          AutoAdvanceBoss.warning,
          closeTo(AutoAdvanceBoss.warningTime / 0.7, 1e-9),
        );
        expect(
          AutoAdvanceBoss.carrySpeed,
          closeTo(AutoAdvanceBoss.baseCarrySpeed * 0.7, 1e-9),
        );
      },
    );
  });
}
