import 'dart:math' as math;
import 'dart:ui';

import 'package:flame/collisions.dart';
import 'package:flame/components.dart';
import 'package:flame/effects.dart';
import 'package:flutter/animation.dart';

import '../audio/game_audio.dart';
import '../components/shape_actor.dart';
import '../components/slide_painting.dart';
import '../slide/motion.dart';
import '../theme/palette.dart';
import '../theme/slide_text.dart';
import 'boss.dart';
import 'impact.dart';
import 'projectiles.dart';

/// What the video is doing, and how fast its frames fly while it does.
enum Playback {
  playing(1),

  /// Nothing it has thrown moves; all of it still hurts.
  buffering(0),

  /// Making up for lost time.
  catchingUp(2),

  /// Paused behind an ad.
  adBreak(0);

  const Playback(this.rate);

  /// Multiplies the speed of every [VideoFrame] in the air.
  final double rate;
}

/// The seventh boss: the video somebody put on slide 7.
///
/// The other fights are about where things are. This one is about *when*.
/// While the video plays it throws frames; then it **buffers**, and every
/// frame in the air stops where it is. The board turns into a minefield to
/// find a place in, because a moment later it catches up at double speed. A
/// buffering video also holds still itself, so that is the time to hit it.
///
/// Its health is the time left: every hit skips ten seconds ahead. After each
/// minute there is an **ad break**. The video cannot be touched until the ad
/// has been skipped, and the ad cannot be skipped straight away.
class EmbeddedVideoBoss extends Boss with BulletTarget {
  EmbeddedVideoBoss(super.context, {int? seed})
    : _random = math.Random(seed),
      super(
        position: Vector2(context.arenaSize.x / 2, _hoverY),
        size: Vector2(196, 132),
      );

  static const double _hoverY = 92;

  final math.Random _random;

  static const int hitCount = 24;
  static const int secondsPerHit = 10;

  /// Hits between ad breaks: a minute of video.
  static const int hitsPerAd = 6;

  static const double playFor = 4.6;
  static const double bufferFor = 1.7;
  static const double catchUpFor = 1;

  /// Seconds between throws. Longer than the player's grace window, as for
  /// every boss.
  static const double fireInterval = 1.3;

  /// The angle between two frames of an aimed fan, and how many frames a
  /// burst has: both leave room for a full-size player to slip between them.
  static const double fanStep = 0.62;
  static const int burstSize = 8;

  static const double _roamWidth = 270;

  int _hitsLeft = hitCount;
  double _inPhase = 0;
  double _roam = 0;
  double _sinceThrow = 0;
  int _throws = 0;
  double _spin = 0;
  late final ShapeActor _actor;

  Playback get playback => _playback;
  Playback _playback = Playback.playing;

  /// The ad in the way, while there is one.
  VideoAd? get ad => _ad;
  VideoAd? _ad;

  @override
  int get remainingHits => _hitsLeft;

  @override
  int get totalHits => hitCount;

  @override
  String get readout =>
      _hitsLeft == 0 ? 'The end' : '${timeLabel(_hitsLeft * secondsPerHit)} left';

  /// Seconds as a video player writes them: `3:20`.
  static String timeLabel(int seconds) =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

  @override
  bool get isDefeated => _hitsLeft == 0;

  @override
  bool get isTargetable => !isDefeated && _playback != Playback.adBreak;

  @override
  Iterable<Cue> get cues => const [
    Cue.videoHit,
    Cue.videoBuffering,
    Cue.videoAd,
    Cue.videoAdSkipped,
    Cue.videoEnded,
  ];

  @override
  Future<void> onLoad() async {
    await addAll([
      RectangleHitbox(),
      _actor = ShapeActor(
        actor: 'embedded_video',
        tint: Palette.embeddedVideo,
        position: Vector2(size.x / 2, 52),
        size: Vector2.all(88),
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
    _inPhase += dt;
    switch (_playback) {
      case Playback.playing:
        _roam += dt * 0.7;
        position.x =
            context.arenaSize.x / 2 + math.sin(_roam) * _roamWidth;
        _sinceThrow += dt;
        if (_sinceThrow >= fireInterval) {
          _sinceThrow = 0;
          _throwFrames();
        }
        if (_inPhase >= playFor) {
          _enter(Playback.buffering);
        }
      case Playback.buffering:
        _spin += dt * 5;
        if (_inPhase >= bufferFor) {
          _enter(Playback.catchingUp);
        }
      case Playback.catchingUp:
        if (_inPhase >= catchUpFor) {
          _enter(Playback.playing);
        }
      case Playback.adBreak:
        break;
    }
  }

  void _enter(Playback next) {
    _playback = next;
    _inPhase = 0;
    if (next == Playback.buffering) {
      audio.play(Cue.videoBuffering);
    }
  }

  /// Stalls the video now. Public so a test need not wait for it.
  void buffer() => _enter(Playback.buffering);

  /// Two fans at the player, then a burst all round.
  void _throwFrames() {
    final toPlayer = aimAt() - position;
    final heading = math.atan2(toPlayer.y, toPlayer.x);
    if (++_throws % 3 == 0) {
      // Turned half a gap off the player, so a burst never aims at anyone.
      const step = 2 * math.pi / burstSize;
      for (var i = 0; i < burstSize; i++) {
        _throwFrame(heading + step * (i + 0.5));
      }
      return;
    }
    for (var i = -1; i <= 1; i++) {
      _throwFrame(heading + fanStep * i);
    }
  }

  void _throwFrame(double angle) => parent?.add(
    VideoFrame(
      position: position.clone(),
      velocity: Vector2(math.cos(angle), math.sin(angle))
        ..scale(VideoFrame.speed),
      rate: () => _playback.rate,
    ),
  );

  @override
  void onCollisionStart(
    Set<Vector2> intersectionPoints,
    PositionComponent other,
  ) {
    super.onCollisionStart(intersectionPoints, other);
    // Behind an ad, shots fly straight past.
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
    final before = _hitsLeft;
    _hitsLeft = math.max(0, _hitsLeft - amount);
    final board = parent;
    if (board != null) {
      Impact.damage(
        board,
        position - Vector2(0, size.y / 2),
        '−${timeLabel((before - _hitsLeft) * secondsPerHit)}',
      );
    }
    if (isDefeated) {
      _end();
      return;
    }
    Impact.hit(_actor);
    _actor.hit();
    audio.play(Cue.videoHit);
    // A minute mark was reached or passed.
    if (_ad == null &&
        (before - 1) ~/ hitsPerAd > (_hitsLeft - 1) ~/ hitsPerAd) {
      _startAd();
    }
  }

  /// The video stops, frames and all, and an ad opens on whichever side of
  /// the arena the player is not.
  void _startAd() {
    _enter(Playback.adBreak);
    audio.play(Cue.videoAd);
    final onLeft = aimAt().x > context.arenaSize.x / 2;
    final ad = _ad = VideoAd(
      position: Vector2(
        onLeft ? 160 : context.arenaSize.x - 160,
        context.arenaSize.y / 2 + 40,
      ),
      phase: _random.nextDouble() * math.pi,
      onSkipped: _onAdSkipped,
    );
    parent?.add(ad);
  }

  void _onAdSkipped() {
    _ad = null;
    if (!isDefeated) {
      _enter(Playback.playing);
      _sinceThrow = 0;
    }
  }

  /// The video runs out: the ad and everything it left hanging go with it.
  void _end() {
    _actor.die();
    audio.play(Cue.videoEnded);
    _ad?.removeFromParent();
    _ad = null;
    for (final shot in [...?parent?.children.whereType<EnemyShot>()]) {
      shot.removeFromParent();
    }
    add(
      ScaleEffect.to(
        Vector2.zero(),
        EffectController(duration: 0.45, curve: Curves.easeInBack),
        onComplete: () {
          removeFromParent();
          onDefeated();
        },
      ),
    );
  }

  final Paint _screen = Paint()..color = const Color(0xFF0E131F);
  final Paint _bar = Paint()..color = Palette.toolbar;
  final Paint _track = Paint()..color = const Color(0xFF55607A);
  final Paint _played = Paint()..color = Palette.embeddedVideo;
  final Paint _edge = Paint()
    ..color = Palette.embeddedVideoDark
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3;
  final Paint _spinner = Paint()
    ..color = Palette.slide
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5
    ..strokeCap = StrokeCap.round;

  /// A video player: the screen, and under it a scrubber and the time left.
  @override
  void render(Canvas canvas) {
    final window = RRect.fromRectAndRadius(
      size.toRect(),
      const Radius.circular(8),
    );
    canvas
      ..save()
      ..clipRRect(window)
      ..drawRRect(window, _screen)
      ..drawRect(Rect.fromLTWH(0, height - 30, width, 30), _bar)
      ..restore();
    final scrubber = Rect.fromLTWH(12, height - 17, width - 76, 5);
    final done = scrubber.width * (1 - _hitsLeft / hitCount);
    canvas
      ..drawRect(scrubber, _track)
      ..drawRect(
        Rect.fromLTWH(scrubber.left, scrubber.top, done, scrubber.height),
        _played,
      )
      ..drawCircle(Offset(scrubber.left + done, scrubber.center.dy), 6, _played);
    SlideText.paneTrigger.render(
      canvas,
      timeLabel(_hitsLeft * secondsPerHit),
      Vector2(width - 10, height - 15),
      anchor: Anchor.centerRight,
    );
    canvas.drawRRect(window, _edge);
    if (_playback == Playback.buffering) {
      // It turns even with Reduce Motion: it is how long is left, not
      // decoration, but then it fills up instead of going round.
      final from = Motion.reduced ? -math.pi / 2 : _spin;
      final sweep = Motion.reduced
          ? 2 * math.pi * (_inPhase / bufferFor)
          : math.pi * 1.4;
      canvas.drawArc(
        Rect.fromCircle(center: Offset(width / 2, 52), radius: 48),
        from,
        sweep,
        false,
        _spinner,
      );
    }
  }
}

/// A frame of film, thrown by the video, that flies only as fast as the
/// video plays: not at all while it buffers.
class VideoFrame extends EnemyShot {
  VideoFrame({
    required super.position,
    required super.velocity,
    required this.rate,
  }) : super(size: 24);

  static const double speed = 220;

  /// How fast the video is playing just now.
  final double Function() rate;

  final Paint _film = Paint()..color = Palette.embeddedVideo;
  final Paint _hole = Paint()..color = Palette.slide;
  final Paint _stalled = Paint()
    ..color = Palette.highlight
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2;

  @override
  void update(double dt) => super.update(dt * rate());

  @override
  void render(Canvas canvas) {
    final rect = size.toRect().deflate(1);
    canvas
      ..drawRect(rect, _film)
      ..drawPath(trianglePath(rect.center, 12), _hole);
    for (var x = 4.0; x < width; x += 7) {
      canvas
        ..drawRect(Rect.fromLTWH(x, 2.5, 3, 3), _hole)
        ..drawRect(Rect.fromLTWH(x, height - 5.5, 3, 3), _hole);
    }
    // Outlined while it hangs there, so what is stuck reads as stuck.
    if (rate() == 0) {
      canvas.drawRect(rect.inflate(3), _stalled);
    }
  }
}

/// An ad in the middle of the video. *Skip in 2*, *Skip in 1*, and only then
/// a button that can be hit. It throws its offers while it is up.
class VideoAd extends PositionComponent
    with CollisionCallbacks, HasAudio, BulletTarget {
  VideoAd({
    required super.position,
    required this.onSkipped,
    this.phase = 0,
  }) : super(
         size: Vector2(230, 128),
         anchor: Anchor.center,
         children: [RectangleHitbox()],
       );

  /// How long before it can be skipped, and how many hits that then takes.
  static const double countdown = 2;
  static const int hitsToSkip = 2;

  static const double fireInterval = 1.5;
  static const int offersPerThrow = 6;

  final void Function() onSkipped;

  /// Which way the first ring of offers is turned, in radians.
  final double phase;

  double _shown = 0;
  double _sinceThrow = 0;
  int _hits = 0;
  int _throws = 0;

  bool get canSkip => _shown >= countdown;

  @override
  bool get isTargetable => canSkip && _hits < hitsToSkip;

  /// What the button reads.
  String get buttonLabel =>
      canSkip ? 'Skip Ad' : 'Skip in ${(countdown - _shown).ceil()}';

  @override
  void update(double dt) {
    super.update(dt);
    _shown += dt;
    _sinceThrow += dt;
    if (_sinceThrow >= fireInterval) {
      _sinceThrow = 0;
      _throwOffers();
    }
  }

  void _throwOffers() {
    const step = 2 * math.pi / offersPerThrow;
    // Every other ring goes through the gaps of the one before.
    final turned = phase + (_throws++).remainder(2) * step / 2;
    for (var i = 0; i < offersPerThrow; i++) {
      final angle = turned + step * i;
      parent?.add(
        SpecialOffer(
          position: position.clone(),
          velocity: Vector2(math.cos(angle), math.sin(angle))
            ..scale(SpecialOffer.speed),
        ),
      );
    }
  }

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
    takeHit();
  }

  /// A hit on the button. Nothing happens until it is one.
  void takeHit() {
    if (!isTargetable) {
      return;
    }
    _hits++;
    if (_hits < hitsToSkip) {
      Impact.hit(this);
      audio.play(Cue.videoHit);
      return;
    }
    audio.play(Cue.videoAdSkipped);
    removeFromParent();
    onSkipped();
  }

  final Paint _card = Paint()..color = Palette.slide;
  final Paint _banner = Paint()..color = Palette.highlight;
  final Paint _waiting = Paint()..color = Palette.inkFaint;
  final Paint _ready = Paint()..color = Palette.embeddedVideoDark;

  @override
  void render(Canvas canvas) {
    final card = RRect.fromRectAndRadius(
      size.toRect(),
      const Radius.circular(8),
    );
    canvas
      ..save()
      ..clipRRect(card)
      ..drawRRect(card, _card)
      ..drawRect(Rect.fromLTWH(0, 0, width, 34), _banner)
      ..restore();
    SlideText.dialogText
      ..render(canvas, 'Ad', Vector2(12, 17), anchor: Anchor.centerLeft)
      ..render(
        canvas,
        'Tired of slides?',
        Vector2(width / 2, 57),
        anchor: Anchor.center,
      );
    final button = RRect.fromRectAndRadius(
      Rect.fromLTWH(width / 2 - 70, height - 48, 140, 36),
      const Radius.circular(18),
    );
    canvas.drawRRect(button, canSkip ? _ready : _waiting);
    SlideText.chipOnBrand.render(
      canvas,
      buttonLabel,
      Vector2(button.center.dx, button.center.dy),
      anchor: Anchor.center,
    );
  }
}

/// What an ad throws: a starburst, of the kind that says SALE.
class SpecialOffer extends EnemyShot {
  SpecialOffer({required super.position, required super.velocity})
    : super(size: 26);

  static const double speed = 200;

  final Paint _burst = Paint()..color = Palette.highlight;

  @override
  void render(Canvas canvas) => canvas.drawPath(
    starPath(Offset(width / 2, height / 2), width / 2, points: 8),
    _burst,
  );
}
