import 'dart:math' as math;
import 'dart:ui';

import 'package:flame/collisions.dart';
import 'package:flame/components.dart';
import 'package:flame/effects.dart';
import 'package:flutter/animation.dart';

import '../audio/game_audio.dart';
import '../components/arena_floor.dart';
import '../components/shape_actor.dart';
import '../components/slide_painting.dart';
import '../theme/palette.dart';
import '../theme/slide_text.dart';
import 'boss.dart';
import 'impact.dart';
import 'pep_talk.dart';
import 'projectiles.dart';

/// Which of the two screens: the player's own, or the one across from it.
enum Display {
  left,
  right;

  Display get other => this == left ? right : left;
}

/// What the boss is busy with.
enum PresenterPhase { throwing, readingNotes, announcingSwap, swapping }

/// The tenth and last boss: the view only the presenter was meant to see.
///
/// The arena is two screens. The player stands on the left one, and a
/// **mirror image** of it on the right, doing everything the other way round.
/// One of the two is the audience's, and that is where the boss is:
///
///  * **Whoever is on the audience's screen does the shooting.** On the right
///    that is the mirror image, so aiming left there means pushing right. A
///    faint reflection of the boss on the player's own screen shows where to.
///  * **Both of them can be hit**, and it is the player who pays. The boss
///    never attacks on both screens at once: it throws at whoever is on the
///    audience's, then scrolls its notes down the other, which marks the gap
///    to stand in first.
///  * **The displays swap.** The boss crosses over, and with it who shoots.
///
/// Its health is its speaker notes.
class PresenterViewBoss extends Boss with BulletTarget {
  PresenterViewBoss(super.context, {int? seed})
    : _random = math.Random(seed),
      super(
        position: Vector2(context.arenaSize.x * 0.75, _hoverY),
        size: Vector2(144, 124),
      );

  static const double _hoverY = 84;
  static const double _swayWidth = 120;

  final math.Random _random;

  static const int noteCount = 12;
  static const int hitsPerNote = 4;

  /// Seconds between throws. Longer than the player's grace window, as for
  /// every boss.
  static const double fireInterval = 1.3;

  /// How many throws come before the notes.
  static const int throwsPerRound = 2;

  /// Wider than other bosses' fans, because a screen is half an arena.
  static const double fanStep = 0.8;
  static const int ringSize = 6;

  /// How long the gap in the notes is marked before they come. Stretched by
  /// Pep Talk's slower shots, as every warning is.
  static const double notesWarning = 1.1;

  /// The notes: how far apart they are, and how far from the middle of the
  /// gap the nearest may be, which leaves a full-size player room.
  static const double noteSpacing = 45;
  static const double gapReach = 102;

  /// How long the notes take to fall. Slower shots need longer.
  static double get notesFallTime =>
      1.75 / PepTalk.current.shotSpeedScale;

  static const double swapWarning = 1.5;
  static const double swapTime = 0.8;

  int _hitsLeft = noteCount * hitsPerNote;
  double _inPhase = 0;
  double _sway = 0;
  int _throws = 0;
  int _throwsThisRound = 0;
  int _rounds = 0;
  bool _notesThrown = false;

  /// The middle of the gap in the notes, on the arena.
  double _gap = 0;

  late final ShapeActor _actor;
  late final MirrorImage _image;
  late final _Screens _screens;

  /// The audience's screen, where the boss is and the shots come from.
  Display get audience => _audience;
  Display _audience = Display.right;

  PresenterPhase get phase => _phase;
  PresenterPhase _phase = PresenterPhase.throwing;

  /// Where the notes leave room, while they are marked or falling.
  double? get gap => _phase == PresenterPhase.readingNotes ? _gap : null;

  MirrorImage get image => _image;

  double get _middle => context.arenaSize.x / 2;

  /// [position] on the other screen.
  Vector2 mirrored(Vector2 position) =>
      Vector2(context.arenaSize.x - position.x, position.y);

  /// Where the one on the audience's screen stands: who the boss throws at.
  Vector2 get _onStage =>
      _audience == Display.left ? aimAt() : mirrored(aimAt());

  int get notesLeft => (_hitsLeft / hitsPerNote).ceil();

  bool get _isHalfway => _hitsLeft * 2 <= totalHits;

  /// Rounds of throwing and notes between two swaps: fewer from halfway on.
  int get roundsPerSwap => _isHalfway ? 1 : 2;

  static double get _notesWarning =>
      notesWarning / PepTalk.current.shotSpeedScale;

  @override
  int get remainingHits => _hitsLeft;

  @override
  int get totalHits => noteCount * hitsPerNote;

  @override
  String get readout => switch (notesLeft) {
    0 => 'closed',
    1 => '1 note left',
    final count => '$count notes left',
  };

  /// The mirror image stands right behind it, so it has to stay short.
  @override
  bool get isNamedInReadout => false;

  @override
  bool get isDefeated => _hitsLeft == 0;

  @override
  bool get isTargetable => !isDefeated && _phase != PresenterPhase.swapping;

  @override
  Iterable<Cue> get cues => const [
    Cue.presenterHit,
    Cue.noteLost,
    Cue.notesWarning,
    Cue.swapWarning,
    Cue.displaysSwapped,
    Cue.presenterClosed,
  ];

  @override
  Future<void> onLoad() async {
    await addAll([
      RectangleHitbox(),
      _actor = ShapeActor(
        actor: 'presenter_view',
        tint: Palette.presenterView,
        position: size / 2,
        size: Vector2.all(132),
        anchor: Anchor.center,
        bobbing: false,
      ),
    ]);
  }

  @override
  void onMount() {
    super.onMount();
    // The player starts in the middle, which here is the frame between the
    // screens: onto its own.
    context.carryPlayer(Vector2(-_middle / 2, 0));
    _image = MirrorImage(onHit: context.strikePlayer);
    _placeImage(0);
    parent?.addAll([
      _screens = _Screens(this),
      _image,
      _ScreenEdge(this),
    ]);
    context.setPlayerShotSource(_shotSource);
  }

  /// Shots leave whoever is on the audience's screen, the way they face.
  ({Vector2 from, Vector2 direction}) _shotSource(
    Vector2 from,
    Vector2 direction,
  ) {
    _image.look(Vector2(-direction.x, direction.y));
    return _audience == Display.left
        ? (from: from, direction: direction)
        : (
            from: mirrored(from),
            direction: Vector2(-direction.x, direction.y),
          );
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (isDefeated) {
      return;
    }
    _inPhase += dt;
    if (_phase == PresenterPhase.swapping) {
      _crossOver();
      return;
    }
    _sway += dt;
    position.x = _swayX(_audience);
    switch (_phase) {
      case PresenterPhase.throwing:
        if (_inPhase >= fireInterval) {
          _inPhase = 0;
          if (_throwsThisRound == throwsPerRound) {
            readNotes();
          } else {
            _throwsThisRound++;
            _throwPages();
          }
        }
      case PresenterPhase.readingNotes:
        if (!_notesThrown && _inPhase >= _notesWarning) {
          _notesThrown = true;
          _scrollNotes();
        }
        // On once they are off the screen, so the two attacks never overlap.
        if (_inPhase >= _notesWarning + notesFallTime) {
          _rounds++;
          if (_rounds >= roundsPerSwap) {
            announceSwap();
          } else {
            _enter(PresenterPhase.throwing);
          }
        }
      case PresenterPhase.announcingSwap:
        if (_inPhase >= swapWarning) {
          _enter(PresenterPhase.swapping);
        }
      case PresenterPhase.swapping:
        break;
    }
  }

  void _enter(PresenterPhase phase) {
    _phase = phase;
    _inPhase = 0;
    _throwsThisRound = 0;
  }

  double _swayX(Display display) {
    final sway = math.sin(_sway * 0.8) * _swayWidth;
    return display == Display.left
        ? _middle * 0.5 - sway
        : _middle * 1.5 + sway;
  }

  // --- Attacks -------------------------------------------------------------

  /// A fan at whoever is on the audience's screen; every third time a ring
  /// around it instead.
  void _throwPages() {
    final toTarget = _onStage - position;
    final heading = math.atan2(toTarget.y, toTarget.x);
    if (++_throws % 3 == 0) {
      const step = 2 * math.pi / ringSize;
      for (var i = 0; i < ringSize; i++) {
        _throwPage(heading + step * (i + 0.5));
      }
      return;
    }
    for (var i = -1; i <= 1; i++) {
      _throwPage(heading + fanStep * i);
    }
  }

  void _throwPage(double angle) => parent?.add(
    NotePage(
      position: position.clone(),
      velocity: Vector2(math.cos(angle), math.sin(angle))
        ..scale(NotePage.speed),
    ),
  );

  /// Marks a gap on the presenter's screen, then scrolls the notes down
  /// around it. Public so a test need not wait.
  void readNotes() {
    _enter(PresenterPhase.readingNotes);
    _notesThrown = false;
    const inset = 90.0;
    final left = _audience == Display.left ? _middle : 0.0;
    _gap = left + inset + _random.nextDouble() * (_middle - inset * 2);
    audio.play(Cue.notesWarning);
  }

  void _scrollNotes() {
    final left = _audience == Display.left ? _middle : 0.0;
    // Counted out from the gap, so its width never depends on where it is.
    for (final side in [-1, 1]) {
      for (var reach = gapReach; ; reach += noteSpacing) {
        final x = _gap + side * reach;
        if (x <= left || x >= left + _middle) {
          break;
        }
        parent?.add(
          NotePage(
            position: Vector2(x, 2),
            velocity: Vector2(0, NotePage.scrollSpeed),
          ),
        );
      }
    }
  }

  // --- Swapping ------------------------------------------------------------

  /// Announces that the displays are about to swap. Public so a test need not
  /// wait.
  void announceSwap() {
    _enter(PresenterPhase.announcingSwap);
    _rounds = 0;
    audio.play(Cue.swapWarning);
  }

  /// Glides over to the other screen, which is the audience's from the moment
  /// it lands. Both screens are cleared, so nobody is hit by what was thrown
  /// at somebody else.
  void _crossOver() {
    final t = Curves.easeInOut.transform(math.min(_inPhase / swapTime, 1));
    final from = _swayX(_audience);
    position.x = from + (_swayX(_audience.other) - from) * t;
    if (_inPhase < swapTime) {
      return;
    }
    _audience = _audience.other;
    _clearShots<Projectile>();
    audio.play(Cue.displaysSwapped);
    _enter(PresenterPhase.throwing);
  }

  void _clearShots<T extends Projectile>() {
    for (final shot in [...?parent?.children.whereType<T>()]) {
      shot.removeFromParent();
    }
  }

  /// Puts the mirror image across from the player, as big as it is now.
  void _placeImage(double dt) => _image.follow(
    mirrored(aimAt()),
    context.playerRadius() * 2,
    dt,
  );

  // --- Hits ----------------------------------------------------------------

  @override
  void onCollisionStart(
    Set<Vector2> intersectionPoints,
    PositionComponent other,
  ) {
    super.onCollisionStart(intersectionPoints, other);
    if (other is! BulletPoint || !isTargetable) {
      return;
    }
    other.removeFromParent();
    takeHit(other.damage);
  }

  @override
  void takeHit([int amount = 1]) {
    if (isDefeated) {
      return;
    }
    final before = notesLeft;
    _hitsLeft = math.max(0, _hitsLeft - amount);
    final lost = before - notesLeft;
    final board = parent;
    if (lost > 0 && board != null) {
      Impact.damage(
        board,
        position + Vector2(0, size.y / 2 + 14),
        '−$lost ${lost == 1 ? 'note' : 'notes'}',
      );
    }
    if (isDefeated) {
      _close();
      return;
    }
    Impact.hit(_actor);
    _actor.hit();
    audio.play(lost > 0 ? Cue.noteLost : Cue.presenterHit);
  }

  /// Closed: one arena again, one player, and shots from where it stands.
  void _close() {
    _actor.die();
    audio.play(Cue.presenterClosed);
    context.setPlayerShotSource(null);
    _clearShots<EnemyShot>();
    _image.removeFromParent();
    _screens.removeFromParent();
    add(
      ScaleEffect.to(
        Vector2.zero(),
        EffectController(duration: 0.5, curve: Curves.easeInBack),
        onComplete: () {
          removeFromParent();
          onDefeated();
        },
      ),
    );
  }
}

/// The player as it appears on the other screen: everything it does, the
/// other way round. What hits it hits the player.
class MirrorImage extends PositionComponent with CollisionCallbacks {
  MirrorImage({required this.onHit})
    : super(size: Vector2.all(_fullSize), anchor: Anchor.center);

  static const double _fullSize = 120;

  final void Function() onHit;

  late final ShapeActor _actor = ShapeActor(
    actor: 'hero',
    tint: Palette.brand,
    position: size / 2,
    size: size.clone(),
    anchor: Anchor.center,
  );

  /// Seconds for which it keeps facing the way it last shot.
  double _aiming = 0;

  /// Slightly see-through: it is only an image.
  final Paint _ghost = Paint()..color = const Color(0xB8000000);

  @override
  Future<void> onLoad() async => addAll([_actor, CircleHitbox()]);

  /// Turns it the way a shot goes.
  void look(Vector2 direction) {
    _aiming = 0.5;
    _face(direction);
  }

  void _face(Vector2 direction) {
    final octant = (math.atan2(direction.y, direction.x) / (math.pi / 4))
        .round();
    _actor.facing = Facing.values[(octant + 8) % 8];
  }

  /// Puts it at [to], [diameter] across.
  void follow(Vector2 to, double diameter, double dt) {
    final step = to - position;
    final moved = dt > 0 && step.length2 > 0.01;
    _aiming = math.max(0, _aiming - dt);
    if (moved && _aiming == 0) {
      _face(step);
    }
    _actor.walking = moved;
    position.setFrom(to);
    scale = Vector2.all(diameter / _fullSize);
  }

  @override
  void onCollisionStart(
    Set<Vector2> intersectionPoints,
    PositionComponent other,
  ) {
    super.onCollisionStart(intersectionPoints, other);
    if (other is! EnemyShot) {
      return;
    }
    other.removeFromParent();
    Impact.hit(_actor);
    onHit();
  }

  @override
  void renderTree(Canvas canvas) {
    canvas.saveLayer(null, _ghost);
    super.renderTree(canvas);
    canvas.restore();
  }
}

/// Keeps everyone on their own screen: the player on the left, its image
/// across from it, and every shot on the screen it was fired on.
///
/// Apart from the boss because it has to run after the player has walked, and
/// components update in the order of their priority.
class _ScreenEdge extends Component with ParentIsA<ArenaFloor> {
  _ScreenEdge(this.boss) : super(priority: 5);

  final PresenterViewBoss boss;

  @override
  void update(double dt) {
    super.update(dt);
    if (boss.isDefeated) {
      removeFromParent();
      return;
    }
    final middle = boss._middle;
    final over = boss.aimAt().x + boss.context.playerRadius() - middle;
    if (over > 0) {
      boss.context.carryPlayer(Vector2(-over, 0));
    }
    boss._placeImage(dt);
    for (final shot in parent.children.whereType<Projectile>().toList()) {
      final before = shot.position.x - shot.velocity.x * dt;
      // The middle itself counts as the right, so no shot is ever on neither.
      if ((before < middle) != (shot.position.x < middle)) {
        shot.removeFromParent();
      }
    }
  }
}

/// The two screens as drawn on the floor: which is whose, the reflection of
/// the boss to aim by, the gap in the notes, and the swap coming.
class _Screens extends PositionComponent with ParentIsA<ArenaFloor> {
  _Screens(this.boss) : super(priority: -1);

  final PresenterViewBoss boss;

  final Paint _frame = Paint()
    ..color = Palette.chromeInkSoft
    ..strokeWidth = 6;
  final Paint _wash = Paint()..color = const Color(0x33B4D44A);
  final Paint _live = Paint()
    ..color = Palette.presenterView
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5;
  final Paint _reflection = Paint()
    ..color = const Color(0x99B4D44A)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3;
  final Paint _gapFill = Paint()..color = const Color(0x40F4B942);
  final Paint _gapEdge = Paint()
    ..color = Palette.highlight
    ..strokeWidth = 3;
  final Paint _arrow = Paint()..color = Palette.highlight;

  @override
  void render(Canvas canvas) {
    final arena = parent.size;
    final middle = arena.x / 2;
    Rect screen(Display display) => Rect.fromLTWH(
      display == Display.left ? 0 : middle,
      0,
      middle,
      arena.y,
    );
    final audience = screen(boss.audience);
    canvas
      ..drawRect(audience, _wash)
      ..drawLine(Offset(middle, 0), Offset(middle, arena.y), _frame)
      ..drawRect(audience.deflate(5), _live);
    for (final display in Display.values) {
      SlideText.showBody.render(
        canvas,
        display == boss.audience ? 'Audience · you shoot here' : 'Presenter',
        Vector2(screen(display).center.dx, arena.y - 20),
        anchor: Anchor.center,
      );
    }
    // Only needed where the shooting is the other way round.
    if (boss.audience == Display.right && boss.isTargetable) {
      final at = boss.mirrored(boss.position);
      drawDashedRRect(
        canvas,
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: at.toOffset(),
            width: boss.size.x,
            height: boss.size.y,
          ),
          const Radius.circular(10),
        ),
        _reflection,
      );
      SlideText.showBody.render(canvas, 'Aim here', at, anchor: Anchor.center);
    }
    final gap = boss.gap;
    if (gap != null) {
      const half = PresenterViewBoss.gapReach - 13;
      canvas.drawRect(
        Rect.fromLTRB(gap - half, 0, gap + half, arena.y),
        _gapFill,
      );
      for (final x in [gap - half, gap + half]) {
        drawDashedLine(canvas, Offset(x, 0), Offset(x, arena.y), _gapEdge);
      }
    }
    if (boss.phase == PresenterPhase.announcingSwap ||
        boss.phase == PresenterPhase.swapping) {
      final centre = Offset(middle, arena.y / 2);
      canvas.drawPath(
        blockArrowPath(centre.translate(70, 24), 90),
        _arrow,
      );
      canvas
        ..save()
        ..translate(centre.dx - 70, centre.dy + 24)
        ..rotate(math.pi)
        ..drawPath(blockArrowPath(Offset.zero, 90), _arrow)
        ..restore();
      SlideText.showBody.render(
        canvas,
        'Swapping displays…',
        Vector2(middle, arena.y / 2 - 28),
        anchor: Anchor.center,
      );
    }
  }
}

/// A page of speaker notes, thrown or scrolled: private, and hard to miss.
class NotePage extends EnemyShot {
  NotePage({required super.position, required super.velocity})
    : super(size: 26);

  static const double speed = 235;

  /// How fast the notes scroll down.
  static const double scrollSpeed = 230;

  /// It stays the right way up, to be read.
  @override
  bool get pointsAlongVelocity => false;

  final Paint _paper = Paint()..color = const Color(0xFFD8EC8A);
  final Paint _line = Paint()
    ..color = Palette.ink
    ..strokeWidth = 2;

  @override
  void render(Canvas canvas) {
    canvas.drawRect(const Rect.fromLTWH(3, 0, 20, 26), _paper);
    for (final (i, end) in [19.0, 16.0, 19.0, 12.0].indexed) {
      final y = 5.0 + i * 5;
      canvas.drawLine(Offset(7, y), Offset(end, y), _line);
    }
  }
}
