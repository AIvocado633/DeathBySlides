import 'package:death_by_slides/game/combat/embedded_video_boss.dart';
import 'package:death_by_slides/game/combat/projectiles.dart';
import 'package:death_by_slides/game/components/player.dart';
import 'package:death_by_slides/game/components/result_panel.dart';
import 'package:death_by_slides/game/death_by_slides_game.dart';
import 'package:death_by_slides/game/pages/arena_page.dart';
import 'package:flame/components.dart';
import 'package:flame_test/flame_test.dart';
import 'package:flutter_test/flutter_test.dart';

import 'arena_harness.dart';

const int _level = 7;

DeathBySlidesGame _game() => DeathBySlidesGame(unlockAll: true);

Future<(ArenaPage, EmbeddedVideoBoss)> _open(DeathBySlidesGame game) async {
  final arena = await openArena(game, level: _level);
  advance(game, 1 / 60);
  await game.ready();
  return (arena, arena.boss as EmbeddedVideoBoss);
}

List<VideoFrame> _frames(ArenaPage arena) =>
    arena.floor.children.whereType<VideoFrame>().toList();

/// Runs the video up to its first throw.
Future<void> _untilThrown(DeathBySlidesGame game) async {
  advance(game, EmbeddedVideoBoss.fireInterval + 0.05);
  await game.ready();
}

/// Brings the fight to its first ad.
Future<VideoAd> _toAd(DeathBySlidesGame game, EmbeddedVideoBoss boss) async {
  boss.takeHit(EmbeddedVideoBoss.hitsPerAd);
  await game.ready();
  return boss.ad!;
}

void main() {
  test('writes times as a video player does', () {
    expect(EmbeddedVideoBoss.timeLabel(240), '4:00');
    expect(EmbeddedVideoBoss.timeLabel(65), '1:05');
    expect(EmbeddedVideoBoss.timeLabel(0), '0:00');
  });

  test('throws slower than the grace window', () {
    expect(EmbeddedVideoBoss.fireInterval, greaterThan(Player.invulnerableFor));
    expect(VideoAd.fireInterval, greaterThan(Player.invulnerableFor));
  });

  group('Embedded Video boss', () {
    testWithGame<DeathBySlidesGame>(
      'its health is the time left, ten seconds a hit',
      _game,
      (game) async {
        final (_, boss) = await _open(game);
        expect(boss.readout, '4:00 left');
        boss.takeHit(2);
        expect(boss.readout, '3:40 left');
      },
    );

    testWithGame<DeathBySlidesGame>(
      'buffering stops every frame in the air, and catching up doubles it',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        await _untilThrown(game);
        final frame = _frames(arena).first;

        Vector2 movedIn(double seconds) {
          final from = frame.position.clone();
          advance(game, seconds);
          return frame.position - from;
        }

        final played = movedIn(0.1).length;
        expect(played, closeTo(VideoFrame.speed * 0.1, 0.5));

        boss.buffer();
        expect(movedIn(0.1).length, 0);
        final still = boss.position.x;
        advance(game, EmbeddedVideoBoss.bufferFor - 0.05);
        expect(boss.position.x, still, reason: 'the video stalls as well');
        expect(boss.playback, Playback.catchingUp);
        expect(movedIn(0.1).length, closeTo(played * 2, 0.5));
      },
    );

    testWithGame<DeathBySlidesGame>(
      'a frame hanging in the air still hurts',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        await _untilThrown(game);
        boss.buffer();
        final full = arena.player.health.current;
        // Touching it, rather than right on top: hitboxes meet at their edges.
        arena.player.position.setFrom(
          _frames(arena).first.position + Vector2(50, 0),
        );
        advance(game, 0.05);
        expect(arena.player.health.current, full - 1);
      },
    );

    testWithGame<DeathBySlidesGame>(
      'every minute there is an ad, and the video cannot be hit behind it',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        await _toAd(game, boss);
        expect(boss.readout, '3:00 left');
        expect(boss.playback, Playback.adBreak);
        expect(boss.isTargetable, isFalse);

        final shot = BulletPoint(
          position: boss.position.clone(),
          velocity: Vector2.zero(),
        );
        arena.floor.add(shot);
        await game.ready();
        advance(game, 0.1);
        expect(boss.readout, '3:00 left');
        expect(shot.isMounted, isTrue, reason: 'it flies straight past');
      },
    );

    testWithGame<DeathBySlidesGame>(
      'an ad opens across the arena, and only skips after its countdown',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        arena.player.position.x = 200;
        final ad = await _toAd(game, boss);
        expect(ad.position.x, greaterThan(arena.floor.size.x / 2));

        expect(ad.buttonLabel, 'Skip in 2');
        ad.takeHit();
        ad.takeHit();
        expect(boss.ad, ad, reason: 'not yet');
        advance(game, 1.1);
        expect(ad.buttonLabel, 'Skip in 1');
        advance(game, 1);
        expect(ad.buttonLabel, 'Skip Ad');
        for (var i = 0; i < VideoAd.hitsToSkip; i++) {
          ad.takeHit();
        }
        expect(boss.ad, isNull);
        expect(boss.playback, Playback.playing);
        expect(boss.isTargetable, isTrue);
        await game.ready();
        expect(ad.isMounted, isFalse);
      },
    );

    testWithGame<DeathBySlidesGame>(
      'there are three ads in the whole video',
      _game,
      (game) async {
        final (_, boss) = await _open(game);
        var ads = 0;
        while (!boss.isDefeated) {
          boss.takeHit();
          final ad = boss.ad;
          if (ad != null) {
            ads++;
            await game.ready();
            advance(game, VideoAd.countdown + 0.05);
            ad
              ..takeHit()
              ..takeHit();
          }
        }
        expect(ads, 3);
      },
    );

    testWithGame<DeathBySlidesGame>(
      'played to the end, it takes the ad and its frames along, and is won',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        await _untilThrown(game);
        await _toAd(game, boss);
        expect(_frames(arena), isNotEmpty);

        boss.takeHit(boss.remainingHits);
        expect(boss.readout, 'The end');
        await game.ready();
        expect(arena.floor.children.whereType<EnemyShot>(), isEmpty);
        expect(arena.floor.children.whereType<VideoAd>(), isEmpty);
        advance(game, 0.6);
        await game.ready();
        expect(arena.children.whereType<ResultPanel>().single.won, isTrue);
      },
    );
  });
}
