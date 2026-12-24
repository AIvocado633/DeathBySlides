import 'package:death_by_slides/game/combat/projectiles.dart';
import 'package:death_by_slides/game/combat/shared_deck_boss.dart';
import 'package:death_by_slides/game/components/player.dart';
import 'package:death_by_slides/game/components/result_panel.dart';
import 'package:death_by_slides/game/death_by_slides_game.dart';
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

/// Opens the fight, still in its first sync.
Future<(ArenaPage, SharedDeckBoss)> _open(DeathBySlidesGame game) async {
  final arena = await openArena(game, level: _level);
  advance(game, 1 / 60);
  await game.ready();
  return (arena, arena.boss as SharedDeckBoss);
}

/// Opens the fight and lets the first sync finish.
Future<(ArenaPage, SharedDeckBoss)> _openSynced(DeathBySlidesGame game) async {
  final opened = await _open(game);
  advance(game, SharedDeckBoss.syncTime + 0.05);
  await game.ready();
  return opened;
}

/// A bullet point put right at the edge of a file at [centre].
Future<void> _shootAt(
  DeathBySlidesGame game,
  ArenaPage arena,
  Vector2 centre,
) async {
  arena.floor.add(
    BulletPoint(
      position: centre + Vector2(0, DeckWindow.windowSize.y / 2),
      velocity: Vector2.zero(),
    ),
  );
  await game.ready();
  advance(game, 0.05);
  await game.ready();
}

Iterable<CommentShot> _comments(ArenaPage arena) =>
    arena.floor.children.whereType<CommentShot>();

void main() {
  test('throws slower than the grace window', () {
    expect(SharedDeckBoss.fireInterval, greaterThan(Player.invulnerableFor));
  });

  group('parts of the floor', () {
    final arena = Vector2(900, 420);

    test('cover all of it', () {
      expect(LockArea.all, hasLength(LockArea.columns * LockArea.rows));
      for (final area in LockArea.all) {
        final centre = area.boundsIn(arena).center;
        expect(LockArea.at(Vector2(centre.dx, centre.dy), arena), area);
      }
    });

    test('are never locked twice, or corner to corner', () {
      const area = LockArea(1, 0);
      expect(area.leavesRoomBeside(area), isFalse);
      expect(area.leavesRoomBeside(const LockArea(2, 1)), isFalse);
      expect(area.leavesRoomBeside(const LockArea(0, 1)), isFalse);
      expect(area.leavesRoomBeside(const LockArea(1, 1)), isTrue);
      expect(area.leavesRoomBeside(const LockArea(2, 0)), isTrue);
      expect(area.leavesRoomBeside(const LockArea(3, 1)), isTrue);
    });

    test('always leave a full-size player a way out, from anywhere', () {
      const radius = ArenaPage.playerSize / 2;
      for (final first in LockArea.all) {
        for (final second in LockArea.all.where(first.leavesRoomBeside)) {
          final locked = [first.boundsIn(arena), second.boundsIn(arena)];
          for (var x = radius; x <= arena.x - radius; x += 20) {
            for (var y = radius; y <= arena.y - radius; y += 20) {
              final at = Vector2(x, y);
              final body = Rect.fromCircle(
                center: Offset(x, y),
                radius: radius - 0.1,
              );
              final out = wayOut(at, radius, locked, arena);
              expect(
                out != null,
                locked.any((area) => area.overlaps(body)),
                reason: '$first, $second at $at',
              );
              if (out != null) {
                expect(wayOut(at + out, radius, locked, arena), isNull);
              }
            }
          }
        }
      }
    });
  });

  group('Shared Deck boss', () {
    testWithGame<DeathBySlidesGame>(
      'its health is the people in the file, and they leave one by one',
      _game,
      (game) async {
        final (_, boss) = await _openSynced(game);
        expect(boss.readout, '9 people editing');
        boss.takeHit(SharedDeckBoss.hitsPerEditor);
        expect(boss.readout, '8 people editing');
        expect(boss.editors, isNot(contains(Editor.everyone.last)));
        boss.takeHit(boss.remainingHits - 1);
        expect(boss.readout, '1 person editing');
      },
    );

    testWithGame<DeathBySlidesGame>(
      'only its name tells the original from its copies, and not mid-sync',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        String? original() =>
            boss.children.whereType<DeckWindow>().single.name;
        expect(boss.isSyncing, isTrue);
        expect(original(), isNull);
        expect(boss.copies.map((copy) => copy.name), everyElement(isNull));

        advance(game, SharedDeckBoss.syncTime + 0.05);
        expect(boss.isSyncing, isFalse);
        expect(original(), SharedDeckBoss.originalName);
        final names = boss.copies.map((copy) => copy.name).toSet();
        expect(names, hasLength(2));
        expect(SharedDeckBoss.copyNames, containsAll(names));

        final places = {
          boss.position.x,
          for (final copy in boss.copies) copy.position.x,
        };
        expect(places, hasLength(3), reason: 'each in a slot of its own');
        expect(arena.floor.children.whereType<ConflictedCopy>(), hasLength(2));
      },
    );

    testWithGame<DeathBySlidesGame>(
      'shots fly past while it syncs',
      _game,
      (game) async {
        final (arena, boss) = await _open(game);
        await _shootAt(game, arena, boss.position);
        expect(boss.remainingHits, boss.totalHits);
        expect(boss.copies, hasLength(2));
      },
    );

    testWithGame<DeathBySlidesGame>(
      'hitting the original counts; hitting a copy only sets off comments',
      _game,
      (game) async {
        final (arena, boss) = await _openSynced(game);
        await _shootAt(game, arena, boss.position);
        expect(boss.remainingHits, boss.totalHits - 1);
        expect(_comments(arena), isEmpty);

        await _shootAt(game, arena, boss.copies.first.position);
        expect(boss.remainingHits, boss.totalHits - 1);
        expect(boss.copies, hasLength(1));
        expect(_comments(arena), hasLength(SharedDeckBoss.burstSize));
      },
    );

    testWithGame<DeathBySlidesGame>(
      'a sync brings every copy back, and one more once half have left',
      _game,
      (game) async {
        final (_, boss) = await _openSynced(game);
        boss.copies.first.burst();
        expect(boss.copies, hasLength(1));
        boss.sync();
        expect(boss.copies, hasLength(2));

        boss.takeHit(5 * SharedDeckBoss.hitsPerEditor);
        boss.sync();
        expect(boss.copies, hasLength(3));
      },
    );

    testWithGame<DeathBySlidesGame>(
      'a selection is only a warning, then it locks: a hit, and out you go',
      _game,
      (game) async {
        final (arena, boss) = await _openSynced(game);
        final player = arena.player;
        final full = player.health.current;
        final lock = boss.select(
          LockArea.at(player.position, arena.floor.size),
        );
        await game.ready();

        final before = player.position.clone();
        advance(game, lock.warning - 0.1);
        final hurtByShots = full - player.health.current;
        expect(player.position, before);
        // Whatever was thrown meanwhile is not what this is about.
        for (final shot in _comments(arena).toList()) {
          shot.removeFromParent();
        }
        advance(game, Player.graceWindow);
        expect(lock.isClosed, isTrue);
        expect(hurtByShots, lessThanOrEqualTo(1));
        expect(player.health.current, lessThan(full));
        expect(lock.overlaps(player.position, 50), isFalse);
      },
    );

    testWithGame<DeathBySlidesGame>(
      'nobody walks into a locked part, and it opens again',
      _game,
      (game) async {
        final (arena, boss) = await _openSynced(game);
        final player = arena.player;
        player.position.setValues(330, 330);
        final lock = boss.select(const LockArea(2, 1));
        await game.ready();
        advance(game, lock.warning);

        hold(player, {LogicalKeyboardKey.keyD});
        advance(game, 0.8);
        expect(
          player.position.x,
          closeTo(lock.bounds.left - player.scaledSize.x / 2, 6),
        );

        hold(player, {});
        advance(game, EditorLock.heldFor);
        await game.ready();
        expect(boss.locks, isNot(contains(lock)));
        expect(lock.isMounted, isFalse);
      },
    );

    testWithGame<DeathBySlidesGame>(
      'left alone, it never takes more of the floor than leaves a way out',
      _game,
      (game) async {
        final (arena, boss) = await _openSynced(game);
        var seen = 0;
        for (var t = 0.0; t < 30 && !arena.isResolved; t += 0.25) {
          advance(game, 0.25);
          await game.ready();
          final locks = boss.locks;
          seen += locks.length;
          expect(locks.length, lessThanOrEqualTo(SharedDeckBoss.maxLocks));
          if (locks.length == 2) {
            expect(locks[0].area.leavesRoomBeside(locks[1].area), isTrue);
          }
        }
        expect(seen, greaterThan(0));
      },
    );

    testWithGame<DeathBySlidesGame>(
      'sharing off: copies, locks and comments go, and the slide is won',
      _game,
      (game) async {
        final (arena, boss) = await _openSynced(game);
        boss
          ..select(const LockArea(0, 0))
          ..copies.first.burst();
        await game.ready();
        boss.takeHit(boss.remainingHits);
        expect(boss.readout, 'just you');
        await game.ready();
        final left = arena.floor.children;
        expect(left.whereType<ConflictedCopy>(), isEmpty);
        expect(left.whereType<EditorLock>(), isEmpty);
        expect(left.whereType<EnemyShot>(), isEmpty);
        advance(game, 0.6);
        await game.ready();
        expect(arena.children.whereType<ResultPanel>().single.won, isTrue);
      },
    );

    testWithGame<DeathBySlidesGame>(
      "Pep Talk's slower shots give longer to leave a selection",
      () => DeathBySlidesGame(
        unlockAll: true,
        saveStore: InMemorySaveStore(
          SaveData(
            settings: const Settings(pepTalk: PepTalk(slowerShots: true)),
          ).encode(),
        ),
      ),
      (game) async {
        final (_, boss) = await _openSynced(game);
        expect(
          boss.select(const LockArea(0, 0)).warning,
          closeTo(EditorLock.warningTime / 0.7, 1e-9),
        );
      },
    );
  });
}
