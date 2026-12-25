import 'dart:math' as math;
import 'dart:ui';

import 'package:death_by_slides/game/combat/missing_font_boss.dart';
import 'package:death_by_slides/game/combat/projectiles.dart';
import 'package:death_by_slides/game/components/player.dart';
import 'package:death_by_slides/game/components/result_panel.dart';
import 'package:death_by_slides/game/death_by_slides_game.dart';
import 'package:death_by_slides/game/levels.dart';
import 'package:death_by_slides/game/pages/arena_page.dart';
import 'package:flame/components.dart';
import 'package:flame_test/flame_test.dart';
import 'package:flutter_test/flutter_test.dart';

import 'arena_harness.dart';

const int _level = 12;
const double _width = 900;
const double _height = 420;

/// A player at full size, which is also its slowest, and how long it takes to
/// see what is coming.
const double _radius = 60;
const double _pace = 320;
const double _reaction = 0.25;

DeathBySlidesGame _game() => DeathBySlidesGame(unlockAll: true);

Future<(ArenaPage, MissingFontBoss)> _open(DeathBySlidesGame game) async {
  final arena = await openArena(game, level: _level);
  advance(game, 1 / 60);
  await game.ready();
  return (arena, arena.boss as MissingFontBoss);
}

/// Types a line and waits until it is on the board.
Future<TextLine> _type(DeathBySlidesGame game, MissingFontBoss boss) async {
  boss.typeLine();
  await game.ready();
  return boss.line!;
}

/// Runs until [line] is in [phase], and its letters are where that puts them.
Future<void> _until(
  DeathBySlidesGame game,
  TextLine line,
  LinePhase phase,
) async {
  for (var frame = 0; frame < 600 && line.phase != phase; frame++) {
    game.update(1 / 60);
  }
  await game.ready();
  expect(line.phase, phase);
}

bool _isHit(List<Rect> letters, double top, Vector2 body) => letters.any(
  (letter) => TextLine.rectTouches(letter.translate(0, top), body, _radius),
);

/// Whether a player at [from] gets past a line that was just found to be
/// missing its font by walking to each of [stops] in turn.
bool _survives(
  Vector2 from,
  List<Vector2> stops,
  List<Rect> before,
  List<Rect> after,
) {
  const dt = 1 / 60;
  final body = from.clone();
  final way = [...stops];
  var top = TextLine.substituteY;
  for (var t = 0.0; top < _height; t += dt) {
    if (t >= _reaction && way.isNotEmpty) {
      body.moveToTarget(way.first, _pace * dt);
      if (body.distanceTo(way.first) < 1e-6) {
        way.removeAt(0);
      }
    }
    final isReflowed = t >= TextLine.substituteTime;
    if (isReflowed) {
      top += TextLine.fallSpeed * dt;
    }
    if (_isHit(isReflowed ? after : before, top, body)) {
      return false;
    }
  }
  return true;
}

void main() {
  test('it is the last slide of the deck', () {
    expect(kLevels.last.number, _level);
  });

  test('throws slower than the grace window', () {
    expect(MissingFontBoss.fireInterval, greaterThan(Player.invulnerableFor));
  });

  group('a line', () {
    test('leaves two spaces for a full-size player, and nothing else', () {
      final random = math.Random(1);
      for (var round = 0; round < 60; round++) {
        final layout = LineLayout.random(random);
        for (final words in MissingFontBoss.phrases) {
          final letters = layout.letters(words, _width);
          expect(letters, hasLength(words.join().length));
          for (var x = _radius; x <= _width - _radius; x += 2) {
            final isInSpace = layout.spaces.any(
              (middle) => (x - middle).abs() <= LineLayout.space / 2 - _radius,
            );
            expect(_isHit(letters, 180, Vector2(x, 200)), !isInSpace);
          }
        }
      }
    });

    test('always has its spaces elsewhere in another font', () {
      final random = math.Random(2);
      for (var round = 0; round < 300; round++) {
        final before = LineLayout.random(random);
        final after = LineLayout.random(random, instead: before);
        expect(
          math.max(
            (before.first - after.first).abs(),
            (before.second - after.second).abs(),
          ),
          greaterThan(100),
        );
      }
    });

    test('stops where a full-size player can still get under it', () {
      // From the top of the board to under where it stops, while it is typed.
      const under = TextLine.substituteY + TextLine.lineHeight + _radius;
      expect(
        (under - _radius) / _pace + _reaction,
        lessThan(TextLine.typingTime),
      );
    });

    test('can be got past from anywhere once its font is missing', () {
      final random = math.Random(3);
      for (var round = 0; round < 40; round++) {
        final before = LineLayout.random(random);
        final after = LineLayout.random(random, instead: before);
        final words =
            MissingFontBoss.phrases[round % MissingFontBoss.phrases.length];
        final old = before.letters(words, _width);
        final fresh = after.letters(words, _width);
        for (var x = _radius; x <= _width - _radius; x += 30) {
          for (var y = _radius; y <= _height - _radius; y += 20) {
            final from = Vector2(x, y);
            if (_isHit(old, TextLine.substituteY, from)) {
              continue;
            }
            // Straight there, down first, or down through the nearest space
            // of the old font for somebody above the line.
            final through = before.spaces.reduce(
              (a, b) => (a - x).abs() < (b - x).abs() ? a : b,
            );
            final under = math.max(y, 225.0);
            expect(
              after.spaces.any(
                (space) => [
                  <Vector2>[],
                  [Vector2(x, under)],
                  [Vector2(through, y), Vector2(through, under)],
                ].any(
                  (first) => _survives(
                    from,
                    [...first, Vector2(space, 360)],
                    old,
                    fresh,
                  ),
                ),
              ),
              isTrue,
              reason: 'from $from, ${before.spaces} to ${after.spaces}',
            );
          }
        }
      }
    });
  });

  group('Missing Font boss', () {
    testWithGame<DeathBySlidesGame>(
      'throws characters, then writes a line, one thing at a time',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        final seen = <LinePhase>{};
        var threw = false;
        for (var t = 0.0; t < 14; t += 0.1) {
          advance(game, 0.1);
          await game.ready();
          final line = boss.line;
          threw |= arena.floor.children.whereType<GlyphShot>().isNotEmpty;
          expect(
            arena.floor.children.whereType<TextLine>().length,
            line == null ? 0 : 1,
          );
          if (line != null) {
            seen.add(line.phase);
          }
        }
        expect(threw, isTrue);
        expect(seen, LinePhase.values.toSet());
        expect(boss.line, isNull, reason: 'it has left the board');
      },
    );

    testWithGame<DeathBySlidesGame>(
      'a line costs one hit, however long it takes to pass',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        final player = arena.player;
        final full = player.health.current;
        final line = await _type(game, boss);
        // Between the spaces of every layout there is.
        player.position.setValues(450, 340);
        await _until(game, line, LinePhase.reflowed);
        expect(player.health.current, full);
        advance(game, 2.5);
        expect(player.health.current, full - 1);
      },
    );

    testWithGame<DeathBySlidesGame>(
      'standing in a space costs nothing',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        final player = arena.player;
        final full = player.health.current;
        for (var round = 0; round < 4; round++) {
          final line = await _type(game, boss);
          player.position.setValues(line.after.spaces[round % 2], 340);
          while (!line.isOver) {
            game.update(1 / 60);
          }
          await game.ready();
          expect(player.health.current, full);
        }
      },
    );

    testWithGame<DeathBySlidesGame>(
      'a letter can be shot out of a line, an empty box cannot',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        final line = await _type(game, boss);
        await _until(game, line, LinePhase.reflowed);
        final box = line.letters.firstWhere((letter) => letter.isBox);
        final letter = line.letters.firstWhere((letter) => !letter.isBox);
        final count = line.letters.length;

        Future<void> shootAt(LineLetter target) async {
          arena.floor.add(
            BulletPoint(
              position: Vector2(target.place.center.dx, line.y + 60),
              velocity: Vector2(0, -BulletPoint.speed),
            ),
          );
          await game.ready();
          advance(game, 0.15);
          await game.ready();
        }

        await shootAt(box);
        expect(line.letters, hasLength(count));
        expect(arena.floor.children.whereType<BulletPoint>(), isEmpty);
        await shootAt(letter);
        expect(line.letters, hasLength(count - 1));
        expect(line.letters, isNot(contains(letter)));
        expect(arena.floor.children.whereType<BulletPoint>(), isEmpty);
        // And what is gone hits nobody.
        expect(
          line.touches(
            Vector2(letter.place.center.dx, line.y + 20),
            letter.place.width / 2 - 1,
          ),
          isFalse,
        );
      },
    );

    testWithGame<DeathBySlidesGame>(
      'its health is its glyphs, and fonts lack more letters from half on',
      _game,
      (game) async {
        final (_, boss) = await _open(game);
        int boxes(TextLine line) =>
            line.letters.where((letter) => letter.isMissing).length;
        expect(boss.readout, '12 glyphs');
        var line = await _type(game, boss);
        expect(
          boxes(line),
          (line.letters.length * MissingFontBoss.boxShare).round(),
        );
        boss.takeHit(boss.totalHits ~/ 2);
        expect(boss.readout, '6 glyphs');
        line = await _type(game, boss);
        expect(
          boxes(line),
          (line.letters.length * MissingFontBoss.lateBoxShare).round(),
        );
        boss.takeHit(boss.remainingHits - 1);
        expect(boss.readout, '1 glyph');
      },
    );

    testWithGame<DeathBySlidesGame>(
      'embedded: the board is cleared at once, and the show ends',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        await _type(game, boss);
        boss.takeHit(boss.remainingHits);
        expect(boss.readout, 'embedded');
        await game.ready();
        expect(arena.floor.children.whereType<TextLine>(), isEmpty);
        advance(game, 0.6);
        await game.ready();
        expect(arena.isResolved, isTrue);
        expect(arena.children.whereType<ResultPanel>(), isEmpty);
      },
    );
  });
}
