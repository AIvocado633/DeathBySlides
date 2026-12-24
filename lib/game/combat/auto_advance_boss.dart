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
import '../slide/motion.dart';
import '../theme/palette.dart';
import '../theme/slide_text.dart';
import 'boss.dart';
import 'impact.dart';
import 'master_template_boss.dart' show SlideTheme;
import 'pep_talk.dart';
import 'projectiles.dart';

/// How one slide gives way to the next: which way everything on the board is
/// carried, and where the old slide ends.
enum SlideTransition {
  pushLeft('Push Left', -1, 0),
  pushRight('Push Right', 1, 0),
  pushUp('Push Up', 0, -1),
  pushDown('Push Down', 0, 1),

  /// Everything is drawn into the middle.
  collapse('Collapse', 0, 0);

  const SlideTransition(this.label, this._dx, this._dy);

  final String label;
  final double _dx;
  final double _dy;

  /// How deep the strip along the far wall is that goes with the old slide,
  /// and how wide the hole in the middle is for [collapse].
  static const double edgeDepth = 56;
  static const double holeRadius = 84;

  /// How much of a body has to be in the danger zone for it to count: the
  /// very rim of the player is let off.
  static const double _forgiveness = 0.8;

  /// Which way something at [position] is carried, at most unit length.
  Vector2 pullAt(Vector2 position, Vector2 arena) {
    if (this != collapse) {
      return Vector2(_dx, _dy);
    }
    final inwards = arena / 2 - position;
    // Settles in the middle rather than shivering across it.
    return inwards.length < 4 ? Vector2.zero() : inwards.normalized();
  }

  /// Whether a round body of [radius] at [position] is somewhere that goes
  /// with the old slide.
  bool catches(Vector2 position, double radius, Vector2 arena) {
    final reach = radius * _forgiveness;
    return switch (this) {
      pushLeft => position.x - reach < edgeDepth,
      pushRight => position.x + reach > arena.x - edgeDepth,
      pushUp => position.y - reach < edgeDepth,
      pushDown => position.y + reach > arena.y - edgeDepth,
      collapse => position.distanceTo(arena / 2) < holeRadius + reach,
    };
  }

  /// The danger zone, to be drawn.
  Path dangerZone(Vector2 arena) => switch (this) {
    pushLeft => Path()..addRect(Rect.fromLTWH(0, 0, edgeDepth, arena.y)),
    pushRight => Path()
      ..addRect(Rect.fromLTWH(arena.x - edgeDepth, 0, edgeDepth, arena.y)),
    pushUp => Path()..addRect(Rect.fromLTWH(0, 0, arena.x, edgeDepth)),
    pushDown => Path()
      ..addRect(Rect.fromLTWH(0, arena.y - edgeDepth, arena.x, edgeDepth)),
    collapse => Path()
      ..addOval(
        Rect.fromCircle(center: (arena / 2).toOffset(), radius: holeRadius),
      ),
  };
}

/// Where Auto-Advance is between two slides.
enum AdvancePhase { holding, warning, moving }

/// The eighth and last boss: the setting that shows the next slide whether
/// or not anyone is ready for it.
///
/// Every few seconds the deck **advances**, and the transition takes the
/// whole board with it: the player and every shot in the air are carried
/// towards one wall, or into the middle. Whoever is still in the marked zone
/// when the new slide lands goes with the old one. Walking is faster than any
/// transition, so the answer is always to walk against it -- once you have
/// read which way it is going.
///
/// Its health is the slides it has left. The fewer there are, the less time
/// it gives each. A hit holds the slide on screen a moment longer.
class AutoAdvanceBoss extends Boss with BulletTarget {
  AutoAdvanceBoss(super.context, {int? seed})
    : _random = math.Random(seed),
      super(
        position: Vector2(context.arenaSize.x / 2, _hoverY),
        size: Vector2.all(128),
      );

  static const double _hoverY = 96;

  final math.Random _random;

  static const int slideCount = 8;
  static const int hitsPerSlide = 5;

  /// How long a slide stays up with every slide left, and with one left.
  static const double longestHold = 4.4;
  static const double shortestHold = 2.8;

  /// How much longer each hit keeps the slide up.
  static const double holdPerHit = 0.12;

  /// How long a transition is announced for. Stretched by Pep Talk's slower
  /// shots, which slow the [carrySpeed] as well: a transition is this fight's
  /// biggest shot.
  static const double warningTime = 1.4;
  static double get warning => warningTime / PepTalk.current.shotSpeedScale;

  static const double moveTime = 1.3;

  /// How fast a transition carries things. Well under the player's own
  /// walking pace, even at full size.
  static const double baseCarrySpeed = 180;
  static double get carrySpeed =>
      baseCarrySpeed * PepTalk.current.shotSpeedScale;

  /// Seconds between throws. Longer than the player's grace window, as for
  /// every boss.
  static const double fireInterval = 1.3;
  static const double fanStep = 0.62;
  static const int ringSize = 8;

  int _hitsLeft = slideCount * hitsPerSlide;
  int _advances = 0;
  int _throws = 0;
  double _roam = 0;
  double _sinceThrow = 0;
  late double _untilNext = holdTime;
  late final ShapeActor _actor;

  AdvancePhase get phase => _phase;
  AdvancePhase _phase = AdvancePhase.holding;

  /// The transition coming or under way, or null while a slide holds.
  SlideTransition? get transition => _transition;
  SlideTransition? _transition;
  SlideTransition? _lastTransition;
  TransitionOverlay? _overlay;

  int get slidesLeft => (_hitsLeft / hitsPerSlide).ceil();

  /// How long the current slide gets, going by how many are left.
  double get holdTime =>
      shortestHold +
      (longestHold - shortestHold) * (slidesLeft - 1) / (slideCount - 1);

  /// Seconds until the current phase is over.
  double get untilNext => _untilNext;

  @override
  int get remainingHits => _hitsLeft;

  @override
  int get totalHits => slideCount * hitsPerSlide;

  @override
  String get readout => switch (slidesLeft) {
    0 => 'stopped',
    1 => '1 slide left',
    final count => '$count slides left',
  };

  @override
  bool get isDefeated => _hitsLeft == 0;

  @override
  bool get isTargetable => !isDefeated;

  @override
  Iterable<Cue> get cues => const [
    Cue.advanceHit,
    Cue.advanceWarning,
    Cue.advanceSlide,
    Cue.advanceStopped,
  ];

  ArenaFloor? get _floor {
    final floor = parent;
    return floor is ArenaFloor ? floor : null;
  }

  @override
  Future<void> onLoad() async {
    await addAll([
      CircleHitbox(),
      _actor = ShapeActor(
        actor: 'auto_advance',
        tint: Palette.autoAdvance,
        position: size / 2,
        size: Vector2.all(104),
        anchor: Anchor.center,
        bobbing: false,
      ),
    ]);
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (isDefeated) {
      return;
    }
    _roam += dt;
    position.setValues(
      context.arenaSize.x / 2 + math.sin(_roam * 0.6) * 290,
      _hoverY + math.sin(_roam * 1.3) * 18,
    );
    if (_phase == AdvancePhase.moving) {
      // Never past the end of the phase, so a slow frame carries no further.
      _carryEverything(math.min(dt, _untilNext));
    }
    _untilNext -= dt;
    switch (_phase) {
      case AdvancePhase.holding:
        _sinceThrow += dt;
        if (_sinceThrow >= fireInterval) {
          _sinceThrow = 0;
          _throwSlides();
        }
        if (_untilNext <= 0) {
          announce(_pickTransition());
        }
      case AdvancePhase.warning:
        if (_untilNext <= 0) {
          _phase = AdvancePhase.moving;
          _untilNext = moveTime;
          _overlay?.moving = true;
        }
      case AdvancePhase.moving:
        if (_untilNext <= 0) {
          _land();
        }
    }
  }

  /// Any transition but the last one, so the answer is never just to stay.
  SlideTransition _pickTransition() {
    final choices = [
      for (final transition in SlideTransition.values)
        if (transition != _lastTransition) transition,
    ];
    return choices[_random.nextInt(choices.length)];
  }

  /// Announces [transition]: marks where not to be, and which way everything
  /// is about to go. Public so a test can choose one.
  void announce(SlideTransition transition) {
    _transition = _lastTransition = transition;
    _phase = AdvancePhase.warning;
    _untilNext = warning;
    _overlay?.removeFromParent();
    _floor?.add(_overlay = TransitionOverlay(transition));
    audio.play(Cue.advanceWarning);
  }

  /// Carries the player and every shot along; only the boss stays put.
  void _carryEverything(double dt) {
    final transition = _transition!;
    final step = carrySpeed * dt;
    Vector2 carried(Vector2 from) =>
        transition.pullAt(from, context.arenaSize)..scale(step);
    context.carryPlayer(carried(aimAt()));
    for (final shot in [...?_floor?.children.whereType<Projectile>()]) {
      shot.position.add(carried(shot.position));
    }
  }

  /// The new slide lands, with a look of its own, and takes with it whoever
  /// is still where the old one was.
  void _land() {
    if (_transition!.catches(
      aimAt(),
      context.playerRadius(),
      context.arenaSize,
    )) {
      context.strikePlayer();
    }
    audio.play(Cue.advanceSlide);
    _clearTransition();
    _advances++;
    _floor?.look =
        SlideTheme.values[_advances % SlideTheme.values.length].floor;
    _phase = AdvancePhase.holding;
    _untilNext = holdTime;
    // A moment to look around before anything is thrown.
    _sinceThrow = 0;
  }

  void _clearTransition() {
    _transition = null;
    _overlay?.removeFromParent();
    _overlay = null;
  }

  /// A fan at the player, then a ring around it, turn and turn about.
  void _throwSlides() {
    final toPlayer = aimAt() - position;
    final heading = math.atan2(toPlayer.y, toPlayer.x);
    if ((_throws++).isEven) {
      for (var i = -1; i <= 1; i++) {
        _throwSlide(heading + fanStep * i);
      }
      return;
    }
    const step = 2 * math.pi / ringSize;
    for (var i = 0; i < ringSize; i++) {
      _throwSlide(heading + step * (i + 0.5));
    }
  }

  void _throwSlide(double angle) => parent?.add(
    ThrownSlide(
      position: position.clone(),
      velocity: Vector2(math.cos(angle), math.sin(angle))
        ..scale(ThrownSlide.speed),
    ),
  );

  @override
  void onCollisionStart(
    Set<Vector2> intersectionPoints,
    PositionComponent other,
  ) {
    super.onCollisionStart(intersectionPoints, other);
    if (other is! BulletPoint || isDefeated) {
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
    final before = slidesLeft;
    _hitsLeft = math.max(0, _hitsLeft - amount);
    final lost = before - slidesLeft;
    final floor = _floor;
    if (lost > 0 && floor != null) {
      Impact.damage(
        floor,
        position - Vector2(0, size.y / 2),
        '−$lost ${lost == 1 ? 'slide' : 'slides'}',
      );
    }
    if (isDefeated) {
      _stop();
      return;
    }
    Impact.hit(_actor);
    _actor.hit();
    audio.play(Cue.advanceHit);
    if (_phase == AdvancePhase.holding) {
      _untilNext = math.min(_untilNext + holdPerHit * amount, holdTime);
    }
  }

  /// The deck stops where it is, back on a plain slide.
  void _stop() {
    _clearTransition();
    _actor.die();
    audio.play(Cue.advanceStopped);
    _floor?.look = FloorLook.standard;
    for (final shot in [...?_floor?.children.whereType<EnemyShot>()]) {
      shot.removeFromParent();
    }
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

  final Paint _dial = Paint()
    ..color = const Color(0x55FFFCF5)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 7;
  final Paint _hand = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 7;

  /// The time this slide has left runs down as a ring around it.
  @override
  void render(Canvas canvas) {
    final ring = Rect.fromCircle(
      center: Offset(width / 2, height / 2),
      radius: width / 2 - 4,
    );
    final holding = _phase == AdvancePhase.holding;
    final left = holding ? (_untilNext / holdTime).clamp(0.0, 1.0) : 1.0;
    canvas
      ..drawArc(ring, 0, 2 * math.pi, false, _dial)
      ..drawArc(
        ring,
        -math.pi / 2,
        2 * math.pi * left,
        false,
        _hand..color = holding ? Palette.autoAdvance : Palette.exitStar,
      );
  }
}

/// A transition drawn on the floor: its name, arrows the way it carries
/// everything, and the zone that goes with the old slide.
class TransitionOverlay extends PositionComponent with ParentIsA<ArenaFloor> {
  TransitionOverlay(this.transition) : super(priority: -1);

  final SlideTransition transition;

  /// Whether it is under way, rather than only announced.
  bool moving = false;

  double _march = 0;

  static const double _spacing = 130;

  final Paint _zone = Paint()..color = const Color(0x66D9534F);
  final Paint _zoneEdge = Paint()
    ..color = Palette.exitStar
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4;
  final Paint _arrow = Paint();

  @override
  void update(double dt) {
    super.update(dt);
    // The arrows march to say which way, faster once it is under way.
    // Without motion they still point.
    if (!Motion.reduced) {
      _march = (_march + dt * (moving ? 180 : 60)) % _spacing;
    }
  }

  @override
  void render(Canvas canvas) {
    final arena = parent.size;
    final zone = transition.dangerZone(arena);
    _arrow.color = Palette.highlight.withValues(alpha: moving ? 0.6 : 0.35);
    canvas
      ..save()
      ..clipRect(arena.toRect())
      ..drawPath(zone, _zone)
      ..drawPath(zone, _zoneEdge);
    if (transition == SlideTransition.collapse) {
      _inwardArrows(canvas, arena);
    } else {
      _pushArrows(canvas, arena);
    }
    canvas.restore();
    SlideText.showBody.render(
      canvas,
      transition.label,
      arena / 2,
      anchor: Anchor.center,
    );
  }

  void _pushArrows(Canvas canvas, Vector2 arena) {
    final pull = transition.pullAt(Vector2.zero(), arena);
    final angle = math.atan2(pull.y, pull.x);
    for (var x = -_spacing / 2; x < arena.x + _spacing; x += _spacing) {
      for (var y = -_spacing / 2; y < arena.y + _spacing; y += _spacing) {
        _drawArrow(canvas, x + pull.x * _march, y + pull.y * _march, angle);
      }
    }
  }

  void _inwardArrows(Canvas canvas, Vector2 arena) {
    const spokes = 12;
    for (var i = 0; i < spokes; i++) {
      final angle = 2 * math.pi * i / spokes;
      for (var r = 4; r >= 1; r--) {
        final distance = r * _spacing - _march;
        if (distance < SlideTransition.holeRadius + 20) {
          continue;
        }
        _drawArrow(
          canvas,
          arena.x / 2 + math.cos(angle) * distance,
          arena.y / 2 + math.sin(angle) * distance,
          angle + math.pi,
        );
      }
    }
  }

  void _drawArrow(Canvas canvas, double x, double y, double angle) {
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(angle)
      ..drawPath(blockArrowPath(Offset.zero, 40), _arrow)
      ..restore();
  }
}

/// What Auto-Advance throws: a small slide, title, bullets and all.
class ThrownSlide extends EnemyShot {
  ThrownSlide({required super.position, required super.velocity})
    : super(size: 26);

  static const double speed = 250;

  /// It stays the right way up, whichever way it flies.
  @override
  bool get pointsAlongVelocity => false;

  final Paint _paper = Paint()..color = Palette.slide;
  final Paint _title = Paint()..color = Palette.autoAdvance;
  final Paint _line = Paint()..color = Palette.inkFaint;

  @override
  void render(Canvas canvas) {
    final card = Rect.fromCenter(
      center: Offset(width / 2, height / 2),
      width: width,
      height: width * 0.76,
    );
    canvas
      ..drawRect(card, _paper)
      ..drawRect(Rect.fromLTWH(card.left + 3, card.top + 3, 14, 4), _title)
      ..drawRect(Rect.fromLTWH(card.left + 3, card.top + 10, 18, 2), _line)
      ..drawRect(Rect.fromLTWH(card.left + 3, card.top + 14, 12, 2), _line);
  }
}
