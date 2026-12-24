import 'dart:math' as math;

import 'package:death_by_slides/game/combat/laser_pointer_boss.dart';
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

const int _level = 11;

/// A player at full size, which is also its slowest.
const double _radius = 60;
const double _pace = 320;

DeathBySlidesGame _game() => DeathBySlidesGame(unlockAll: true);

Future<(ArenaPage, LaserPointerBoss)> _open(DeathBySlidesGame game) async {
  final arena = await openArena(game, level: _level);
  advance(game, 1 / 60);
  await game.ready();
  return (arena, arena.boss as LaserPointerBoss);
}

/// Whether somebody at [from] can walk straight to somewhere [isHit] does not
/// reach, within [distance].
bool _canLeave(
  Vector2 from,
  double distance,
  Vector2 arena,
  bool Function(Vector2 body) isHit,
) {
  for (var direction = 0; direction < 16; direction++) {
    final angle = direction * math.pi / 8;
    final to = from + Vector2(math.cos(angle), math.sin(angle)) * distance;
    to
      ..x = to.x.clamp(_radius, arena.x - _radius)
      ..y = to.y.clamp(_radius, arena.y - _radius);
    if (!isHit(to)) {
      return true;
    }
  }
  return false;
}

/// Full-size bodies all over [arena].
Iterable<Vector2> _spots(Vector2 arena, double step) sync* {
  for (var x = _radius; x <= arena.x - _radius; x += step) {
    for (var y = _radius; y <= arena.y - _radius; y += step) {
      yield Vector2(x, y);
    }
  }
}

void main() {
  test('it is the last slide of the deck', () {
    expect(kLevels.last.number, _level);
  });

  test('one stroke burns for less than the grace window', () {
    expect(LaserStroke.burnTime, lessThan(Player.invulnerableFor));
  });

  group('getting out of the way, a full-size player that needs 0.2 s to react', () {
    final arena = Vector2(900, 420);

    for (final bounces in [false, true]) {
      test('of any beam${bounces ? ', bouncing' : ''}', () {
        const distance = _pace * (BeamStroke.warningTime - 0.2);
        for (var lens = 150.0; lens <= 750; lens += 100) {
          for (final dot in _spots(arena, 30)) {
            final path = BeamStroke.pathOf(
              Vector2(lens, 132),
              dot,
              arena,
              bounces: bounces,
            );
            bool isHit(Vector2 body) =>
                BeamStroke.pathTouches(path, body, _radius);
            // The dot stops on the player, or just behind it.
            for (final behind in [Vector2.zero(), Vector2(40, 0), Vector2(0, 40)]) {
              for (final player in [dot + behind, dot - behind]) {
                player
                  ..x = player.x.clamp(_radius, arena.x - _radius)
                  ..y = player.y.clamp(_radius, arena.y - _radius);
                expect(
                  _canLeave(player, distance, arena, isHit),
                  isTrue,
                  reason: 'lens $lens, dot $dot, player $player',
                );
              }
            }
          }
        }
      });
    }

    testWithGame<DeathBySlidesGame>('of any circle or line', _game, (
      game,
    ) async {
      final (_, boss) = await _open(game);
      for (final at in _spots(arena, 20)) {
        boss.dot.setFrom(at);
        for (final kind in [StrokeKind.circle, StrokeKind.underline]) {
          boss.draw(kind);
          final stroke = boss.stroke!;
          expect(
            _canLeave(
              at,
              _pace * (stroke.warning - 0.2),
              arena,
              (body) => stroke.touches(body, _radius),
            ),
            isTrue,
            reason: '$kind at $at',
          );
        }
      }
    });
  });

  group('the beam', () {
    final arena = Vector2(900, 420);

    test('goes through the dot to the wall, and off it when bouncing', () {
      final straight = BeamStroke.pathOf(
        Vector2(450, 120),
        Vector2(550, 220),
        arena,
        bounces: false,
      );
      expect(straight, hasLength(2));
      expect(straight.last.distanceTo(Vector2(750, 420)), lessThan(1e-3));

      final bounced = BeamStroke.pathOf(
        Vector2(450, 120),
        Vector2(550, 220),
        arena,
        bounces: true,
      );
      expect(bounced, hasLength(3));
      expect(bounced.last.distanceTo(Vector2(900, 270)), lessThan(1e-3));
    });

    test('points down when the dot is on the lens', () {
      final path = BeamStroke.pathOf(
        Vector2(450, 120),
        Vector2(450, 120),
        arena,
        bounces: false,
      );
      expect(path.last, Vector2(450, 420));
    });
  });

  group('Laser Pointer boss', () {
    testWithGame<DeathBySlidesGame>(
      'the dot finds a player that stands still, and throws nothing',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        final full = arena.player.health.current;
        advance(game, 6);
        await game.ready();
        expect(arena.player.health.current, lessThan(full));
        expect(arena.floor.children.whereType<EnemyShot>(), isEmpty);
        expect(boss.isDefeated, isFalse);
      },
    );

    for (final kind in StrokeKind.values) {
      testWithGame<DeathBySlidesGame>(
        '${kind.name}: harmless while drawn, burns once, then is gone',
        _game,
        (game) async {
          final (arena, boss) = await _open(game);
          final player = arena.player;
          final full = player.health.current;
          boss.dot.setFrom(player.position);
          boss.draw(kind);
          final stroke = boss.stroke!;
          advance(game, stroke.warning - 0.05);
          expect(player.health.current, full);
          expect(stroke.isBurning, isFalse);
          advance(game, 0.1);
          expect(stroke.isBurning, isTrue);
          expect(player.health.current, full - 1);
          advance(game, LaserStroke.burnTime);
          await game.ready();
          expect(player.health.current, full - 1);
          expect(boss.stroke, isNull);
          expect(arena.floor.children.whereType<LaserStroke>(), isEmpty);
        },
      );
    }

    testWithGame<DeathBySlidesGame>(
      'walking out of a circle in time costs nothing',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        final player = arena.player;
        final full = player.health.current;
        boss.dot.setFrom(player.position);
        boss.draw(StrokeKind.circle);
        hold(player, {LogicalKeyboardKey.keyA});
        advance(game, CircleStroke.warningTime + LaserStroke.burnTime);
        expect(player.health.current, full);
      },
    );

    testWithGame<DeathBySlidesGame>(
      'goes through all it can draw, one stroke at a time',
      _game,
      (game) async {
        final (arena, _) = await _open(game);
        final seen = <Type>{};
        for (var t = 0.0; t < 14; t += 0.1) {
          advance(game, 0.1);
          await game.ready();
          final strokes = arena.floor.children.whereType<LaserStroke>();
          expect(strokes.length, lessThanOrEqualTo(1));
          seen.addAll(strokes.map((stroke) => stroke.runtimeType));
        }
        expect(seen, {BeamStroke, CircleStroke, UnderlineStroke});
      },
    );

    testWithGame<DeathBySlidesGame>(
      'its health is its battery, and the beam bounces from half on',
      _game,
      (game) async {
        final (_, boss) = await _open(game);
        expect(boss.readout, '100% power');
        boss.takeHit(LaserPointerBoss.hitsPerTenth);
        expect(boss.readout, '90% power');
        expect(boss.bounces, isFalse);
        boss.takeHit(boss.remainingHits - boss.totalHits ~/ 2);
        expect(boss.readout, '50% power');
        expect(boss.bounces, isTrue);
        boss.draw(StrokeKind.point);
        expect((boss.stroke! as BeamStroke).path, hasLength(3));
      },
    );

    testWithGame<DeathBySlidesGame>(
      'flat: the light goes out at once, and the show ends',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        final full = arena.player.health.current;
        boss.dot.setFrom(arena.player.position);
        boss.draw(StrokeKind.circle);
        await game.ready();
        boss.takeHit(boss.remainingHits);
        expect(boss.readout, 'flat');
        await game.ready();
        expect(arena.floor.children.whereType<LaserStroke>(), isEmpty);
        advance(game, 0.6);
        await game.ready();
        expect(arena.isResolved, isTrue);
        expect(arena.player.health.current, full);
        expect(arena.children.whereType<ResultPanel>(), isEmpty);
      },
    );
  });
}
