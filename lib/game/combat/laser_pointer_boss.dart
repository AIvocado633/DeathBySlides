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
import 'boss.dart';
import 'impact.dart';
import 'pep_talk.dart';
import 'projectiles.dart';

/// What the dot can do once it has found somebody.
enum StrokeKind { point, circle, underline }

/// What the boss is busy with.
enum PointerPhase { resting, tracking, drawing }

/// The eleventh boss: one red dot, and everybody looks at it.
///
/// It throws nothing. It has a single dot, which **chases the player**, stops,
/// and then draws one of three things a presenter does with a laser pointer:
///
///  * it **points**: a beam from the pointer through the dot to the wall;
///  * it **circles** what matters: everything inside the ring;
///  * it **underlines**: a line across the whole board.
///
/// Whatever it draws is harmless while it is being drawn, dashed, and burns
/// for a moment once it is done. As there is one dot, there is only ever one
/// stroke to get out of. From half its battery on, the beam bounces off the
/// first wall it reaches, and the dot rests for less.
///
/// Its health is its battery.
class LaserPointerBoss extends Boss with BulletTarget {
  LaserPointerBoss(super.context)
    : super(
        position: Vector2(context.arenaSize.x / 2, _hoverY),
        size: Vector2(96, 128),
      );

  static const double _hoverY = 82;
  static const double _swayWidth = 300;

  /// The battery drains in tenths, as its label shows it.
  static const int tenths = 10;
  static const int hitsPerTenth = 5;

  /// How long the dot chases the player before it stops.
  static const double trackTime = 0.8;

  /// How fast it does. Faster than a player at full size, so it cannot simply
  /// be outrun; what it draws can.
  static const double dotSpeed = 460;

  /// Between one stroke and the next chase.
  static const double restTime = 0.55;
  static const double shortRestTime = 0.25;

  /// The order it goes through, over and over.
  static const List<StrokeKind> routine = [
    StrokeKind.point,
    StrokeKind.point,
    StrokeKind.circle,
    StrokeKind.point,
    StrokeKind.underline,
  ];

  int _hitsLeft = tenths * hitsPerTenth;
  double _inPhase = 0;
  double _sway = 0;
  int _next = 0;

  late final ShapeActor _actor;
  late final _LaserDot _light;

  PointerPhase get phase => _phase;
  PointerPhase _phase = PointerPhase.resting;

  /// Where the red dot is, on the arena.
  late final Vector2 dot = lens + Vector2(0, 60);

  /// Where the beam leaves the pointer, on the arena.
  Vector2 get lens => position + Vector2(0, 50);

  /// What it is drawing, if anything.
  LaserStroke? get stroke => _stroke;
  LaserStroke? _stroke;

  int get tenthsLeft => (_hitsLeft / hitsPerTenth).ceil();

  /// Whether the beam bounces off the first wall.
  bool get bounces => _hitsLeft * 2 <= totalHits;

  @override
  int get remainingHits => _hitsLeft;

  @override
  int get totalHits => tenths * hitsPerTenth;

  @override
  String get readout => isDefeated ? 'flat' : '${tenthsLeft * 10}% power';

  @override
  bool get isDefeated => _hitsLeft == 0;

  @override
  bool get isTargetable => !isDefeated;

  @override
  Iterable<Cue> get cues => const [
    Cue.pointerHit,
    Cue.batteryDrained,
    Cue.laserLocked,
    Cue.laserDrawing,
    Cue.laserBurn,
    Cue.pointerFlat,
  ];

  @override
  Future<void> onLoad() async {
    await addAll([
      RectangleHitbox(),
      _actor = ShapeActor(
        actor: 'laser_pointer',
        tint: Palette.laserPointer,
        position: size / 2,
        size: Vector2.all(144),
        anchor: Anchor.center,
        bobbing: false,
      ),
    ]);
  }

  @override
  void onMount() {
    super.onMount();
    parent?.add(_light = _LaserDot(this));
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (isDefeated) {
      return;
    }
    _inPhase += dt;
    switch (_phase) {
      case PointerPhase.resting:
        _swayOn(dt);
        if (_inPhase >= (bounces ? shortRestTime : restTime)) {
          _enter(PointerPhase.tracking);
        }
      case PointerPhase.tracking:
        _swayOn(dt);
        dot.moveToTarget(aimAt(), dotSpeed * dt);
        if (_inPhase >= trackTime) {
          draw(routine[_next]);
          _next = (_next + 1) % routine.length;
        }
      case PointerPhase.drawing:
        // It holds still for this: a steady hand, and a good time to shoot.
        final stroke = _stroke!;
        dot.setFrom(stroke.tip);
        if (stroke.isOver) {
          stroke.removeFromParent();
          _stroke = null;
          _enter(PointerPhase.resting);
        }
    }
  }

  void _enter(PointerPhase phase) {
    _phase = phase;
    _inPhase = 0;
  }

  void _swayOn(double dt) {
    _sway += dt;
    position.x =
        context.arenaSize.x / 2 + math.sin(_sway * 0.7) * _swayWidth;
  }

  /// Draws [kind] where the dot is now. Public so a test need not wait.
  void draw(StrokeKind kind) {
    _stroke?.removeFromParent();
    _enter(PointerPhase.drawing);
    final stroke = switch (kind) {
      StrokeKind.point => BeamStroke(
        this,
        BeamStroke.pathOf(lens, dot, context.arenaSize, bounces: bounces),
      ),
      StrokeKind.circle => CircleStroke(this, dot.clone()),
      StrokeKind.underline => UnderlineStroke(this, dot.y),
    };
    _stroke = stroke;
    parent?.add(stroke);
    audio.play(kind == StrokeKind.point ? Cue.laserLocked : Cue.laserDrawing);
  }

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
    final before = tenthsLeft;
    _hitsLeft = math.max(0, _hitsLeft - amount);
    final lost = before - tenthsLeft;
    final board = parent;
    if (lost > 0 && board != null) {
      Impact.damage(
        board,
        position + Vector2(0, size.y / 2 + 14),
        '−${lost * 10}% power',
      );
    }
    if (isDefeated) {
      _goFlat();
      return;
    }
    Impact.hit(_actor);
    _actor.hit();
    audio.play(lost > 0 ? Cue.batteryDrained : Cue.pointerHit);
  }

  /// The light goes out first, with whatever it was drawing.
  void _goFlat() {
    _actor.die();
    audio.play(Cue.pointerFlat);
    _stroke?.removeFromParent();
    _stroke = null;
    _light.removeFromParent();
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

/// Something the dot draws: harmless until it is finished, then burning for a
/// moment.
abstract class LaserStroke extends Component with ParentIsA<ArenaFloor> {
  LaserStroke(this.boss, {required double warning})
    : warning = warning / PepTalk.current.shotSpeedScale,
      // Under the player, so nobody is lost behind it.
      super(priority: -1);

  final LaserPointerBoss boss;

  /// Seconds from the first mark to the burn. Pep Talk's slower shots stretch
  /// it, as they do every warning.
  final double warning;

  /// How long it burns. Shorter than the player's grace window, so one stroke
  /// never costs two hits.
  static const double burnTime = 0.35;

  double _age = 0;

  /// How much of it is drawn, from 0 to 1.
  double get drawn => math.min(_age / warning, 1);

  bool get isBurning => _age >= warning && !isOver;
  bool get isOver => _age >= warning + burnTime;

  /// Where the dot is while drawing it.
  Vector2 get tip;

  /// Whether it would hit somebody at [body], [radius] big.
  bool touches(Vector2 body, double radius);

  @override
  void update(double dt) {
    super.update(dt);
    final wasBurning = isBurning;
    _age += dt;
    if (!isBurning) {
      return;
    }
    if (!wasBurning) {
      boss.audio.play(Cue.laserBurn);
    }
    if (touches(boss.aimAt(), boss.context.playerRadius())) {
      boss.context.strikePlayer();
    }
  }

  /// Cut off at the edge of the board, like the light of a real one at the
  /// edge of the screen.
  @override
  void renderTree(Canvas canvas) {
    canvas
      ..save()
      ..clipRect(parent.size.toRect());
    super.renderTree(canvas);
    canvas.restore();
  }

  static const Color _red = Palette.laser;

  final Paint _areaWarning = Paint()..color = _red.withValues(alpha: 0.14);
  final Paint _areaBurning = Paint()..color = _red.withValues(alpha: 0.55);
  final Paint _mark = Paint()
    ..color = _red
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3;
  final Paint _core = Paint()
    ..color = const Color(0xFFFFE3E3)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5
    ..strokeCap = StrokeCap.round;

  Paint get _area => isBurning ? _areaBurning : _areaWarning;
}

/// Pointing: a beam from the pointer, through where the dot stopped, on to the
/// wall -- and off it again, once the battery is low.
class BeamStroke extends LaserStroke {
  BeamStroke(super.boss, this.path) : super(warning: warningTime);

  static const double warningTime = 0.6;

  /// Half as wide as the beam burns.
  static const double reach = 10;

  /// The corners of the beam, from the lens to the last wall.
  final List<Vector2> path;

  late final Vector2 _tip = path[1];

  @override
  Vector2 get tip => _tip;

  /// The beam from [from] through [through], ending at the wall of [arena], or
  /// at the next one if it [bounces].
  static List<Vector2> pathOf(
    Vector2 from,
    Vector2 through,
    Vector2 arena, {
    required bool bounces,
  }) {
    final heading = through - from;
    // The dot right on the lens points nowhere: straight down, then.
    if (heading.length2 < 1) {
      heading.setValues(0, 1);
    }
    heading.normalize();
    final path = [from.clone()];
    for (var leg = 0; leg < (bounces ? 2 : 1); leg++) {
      final at = path.last;
      double toWall(double position, double speed, double size) =>
          speed.abs() < 1e-9
          ? double.infinity
          : ((speed > 0 ? size : 0) - position) / speed;
      final x = toWall(at.x, heading.x, arena.x);
      final y = toWall(at.y, heading.y, arena.y);
      path.add(at + heading * math.min(x, y));
      if (x <= y) {
        heading.x = -heading.x;
      }
      if (y <= x) {
        heading.y = -heading.y;
      }
    }
    return path;
  }

  @override
  bool touches(Vector2 body, double radius) =>
      pathTouches(path, body, radius);

  static bool pathTouches(List<Vector2> path, Vector2 body, double radius) {
    for (var i = 1; i < path.length; i++) {
      final leg = path[i] - path[i - 1];
      final along = leg.length2 == 0
          ? 0.0
          : ((body - path[i - 1]).dot(leg) / leg.length2).clamp(0.0, 1.0);
      if ((path[i - 1] + leg * along).distanceTo(body) < reach + radius) {
        return true;
      }
    }
    return false;
  }

  late final Path _line = Path()
    ..addPolygon([for (final corner in path) corner.toOffset()], false);

  late final Paint _wide = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = reach * 2
    ..strokeJoin = StrokeJoin.round;

  @override
  void render(Canvas canvas) {
    canvas.drawPath(_line, _wide..color = _area.color);
    if (isBurning) {
      canvas.drawPath(_line, _core);
      return;
    }
    for (var i = 1; i < path.length; i++) {
      drawDashedLine(
        canvas,
        path[i - 1].toOffset(),
        path[i].toOffset(),
        _mark,
      );
    }
  }
}

/// Circling what matters, which is whoever was there: the ring closes, and
/// everything inside it burns.
class CircleStroke extends LaserStroke {
  CircleStroke(super.boss, this.centre) : super(warning: warningTime);

  static const double warningTime = 1.3;
  static const double radius = 115;

  final Vector2 centre;

  static const double _start = -math.pi / 2;

  @override
  Vector2 get tip {
    final angle = _start + drawn * 2 * math.pi;
    return centre + Vector2(math.cos(angle), math.sin(angle)) * radius;
  }

  @override
  bool touches(Vector2 body, double radius) =>
      centre.distanceTo(body) < CircleStroke.radius + radius;

  @override
  void render(Canvas canvas) {
    final ring = Rect.fromCircle(center: centre.toOffset(), radius: radius);
    canvas
      ..drawOval(ring, _area)
      ..drawArc(
        ring,
        _start,
        drawn * 2 * math.pi,
        false,
        isBurning ? _core : _mark,
      );
  }
}

/// Underlining: a line across the whole board, at the height the dot stopped.
class UnderlineStroke extends LaserStroke {
  UnderlineStroke(super.boss, this.y) : super(warning: warningTime);

  static const double warningTime = 1.1;

  /// Half as high as the line burns.
  static const double reach = 22;

  final double y;

  double get _width => boss.context.arenaSize.x;

  @override
  Vector2 get tip => Vector2(_width * drawn, y);

  @override
  bool touches(Vector2 body, double radius) =>
      (body.y - y).abs() < reach + radius;

  @override
  void render(Canvas canvas) {
    canvas
      ..drawRect(Rect.fromLTRB(0, y - reach, _width, y + reach), _area)
      ..drawLine(
        Offset(0, y),
        Offset(_width * drawn, y),
        isBurning ? _core : _mark,
      );
  }
}

/// The red dot itself, and the thin line it hangs on.
class _LaserDot extends Component with ParentIsA<ArenaFloor> {
  // Over the player: that is what it is pointing at.
  _LaserDot(this.boss) : super(priority: 6);

  final LaserPointerBoss boss;

  /// How big it is, glow and all.
  static const double _reach = 16;

  final Paint _thread = Paint()
    ..color = Palette.laser.withValues(alpha: 0.3)
    ..strokeWidth = 2;
  final Paint _glow = Paint()..color = Palette.laser.withValues(alpha: 0.35);
  final Paint _dot = Paint()..color = Palette.laser;
  final Paint _centre = Paint()..color = const Color(0xFFFFE3E3);

  @override
  void render(Canvas canvas) {
    // Kept on the board, along whose edge a circle may take it.
    final at = Offset(
      boss.dot.x.clamp(_reach, parent.size.x - _reach),
      boss.dot.y.clamp(_reach, parent.size.y - _reach),
    );
    canvas
      ..drawLine(boss.lens.toOffset(), at, _thread)
      ..drawCircle(at, _reach, _glow)
      ..drawCircle(at, 9, _dot)
      ..drawCircle(at, 4, _centre);
  }
}
