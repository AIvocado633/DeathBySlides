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

/// The twelfth and last boss: the box that is drawn where a letter should be.
///
/// It fights with **text**. A line of three words is typed across the top of
/// the board, wall to wall, and falls. The only way past is through the
/// **spaces between the words** -- and half way there the font turns out to be
/// missing. The line stops, another font is found for it, every letter gets a
/// new width, and the spaces end up somewhere else.
///
///  * The new spaces are marked before the line moves.
///  * **A letter can be shot out** of a line; **an empty box cannot.** The
///    substitute font lacks some of the letters, and more from half on.
///  * Between lines it throws single characters.
///
/// Its health is the glyphs it still has.
class MissingFontBoss extends Boss with BulletTarget {
  MissingFontBoss(super.context, {int? seed})
    : _random = math.Random(seed),
      super(
        position: Vector2(context.arenaSize.x / 2, _hoverY),
        size: Vector2(104, 116),
      );

  static const double _hoverY = 86;
  static const double _swayWidth = 290;

  final math.Random _random;

  static const int glyphCount = 12;
  static const int hitsPerGlyph = 4;

  /// Seconds between throws. Longer than the player's grace window, as for
  /// every boss.
  static const double fireInterval = 1.2;

  /// How many throws come before the next line.
  static const int throwsPerRound = 3;
  static const double fanStep = 0.42;

  /// Which part of a line's letters the substitute font lacks.
  static const double boxShare = 0.35;
  static const double lateBoxShare = 0.65;

  /// What it writes: three words, which leaves two spaces.
  static const List<List<String>> phrases = [
    ['THE', 'FONT', 'VANISHED'],
    ['LOOKS', 'FINE', 'HERE'],
    ['PLEASE', 'EMBED', 'FONTS'],
    ['TITLE', 'GOES', 'HERE'],
    ['SEE', 'YOUR', 'NOTES'],
    ['ONE', 'LAST', 'SLIDE'],
  ];

  /// What it finds instead of the font it wants.
  static const List<String> substitutes = [
    'Wide Load',
    'Narrow Escape',
    'Slab Unpleasant',
    'Plan B Sans',
    'Mono Tonous',
  ];

  int _hitsLeft = glyphCount * hitsPerGlyph;
  double _sinceThrow = 0;
  double _sway = 0;
  int _throws = 0;
  late int _nextPhrase = _random.nextInt(phrases.length);

  late final ShapeActor _actor;

  /// The line on the board, if there is one.
  TextLine? get line => _line;
  TextLine? _line;

  int get glyphsLeft => (_hitsLeft / hitsPerGlyph).ceil();

  bool get _isHalfway => _hitsLeft * 2 <= totalHits;

  @override
  int get remainingHits => _hitsLeft;

  @override
  int get totalHits => glyphCount * hitsPerGlyph;

  @override
  String get readout => switch (glyphsLeft) {
    0 => 'embedded',
    1 => '1 glyph',
    final count => '$count glyphs',
  };

  @override
  bool get isDefeated => _hitsLeft == 0;

  @override
  bool get isTargetable => !isDefeated;

  @override
  Iterable<Cue> get cues => const [
    Cue.fontHit,
    Cue.glyphLost,
    Cue.lineTyped,
    Cue.fontMissing,
    Cue.fontReplaced,
    Cue.letterBroken,
    Cue.boxBlocked,
    Cue.fontEmbedded,
  ];

  @override
  Future<void> onLoad() async {
    await addAll([
      RectangleHitbox(),
      _actor = ShapeActor(
        actor: 'missing_font',
        tint: Palette.missingFont,
        position: size / 2,
        size: Vector2.all(136),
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
    _sway += dt;
    position.x = context.arenaSize.x / 2 + math.sin(_sway * 0.75) * _swayWidth;
    final line = _line;
    if (line != null) {
      // One thing at a time: nothing is thrown at somebody in a space.
      if (line.isOver) {
        line.removeFromParent();
        _line = null;
        _sinceThrow = 0;
      }
      return;
    }
    _sinceThrow += dt;
    if (_sinceThrow < fireInterval) {
      return;
    }
    _sinceThrow = 0;
    if (_throws == throwsPerRound) {
      _throws = 0;
      typeLine();
    } else {
      _throws++;
      _throwGlyphs();
    }
  }

  /// Types the next line. Public so a test need not wait.
  void typeLine() {
    _line?.removeFromParent();
    final before = LineLayout.random(_random);
    _nextPhrase = (_nextPhrase + 1) % phrases.length;
    final line = _line = TextLine(
      this,
      words: phrases[_nextPhrase],
      before: before,
      after: LineLayout.random(_random, instead: before),
      substitute: substitutes[_random.nextInt(substitutes.length)],
      boxShare: _isHalfway ? lateBoxShare : boxShare,
      random: _random,
    );
    parent?.add(line);
    audio.play(Cue.lineTyped);
  }

  void _throwGlyphs() {
    final toPlayer = aimAt() - position;
    final heading = math.atan2(toPlayer.y, toPlayer.x);
    for (var i = -1; i <= 1; i++) {
      final angle = heading + fanStep * i;
      parent?.add(
        GlyphShot(
          character: GlyphShot.characters[_random.nextInt(
            GlyphShot.characters.length,
          )],
          position: position.clone(),
          velocity: Vector2(math.cos(angle), math.sin(angle))
            ..scale(GlyphShot.speed),
        ),
      );
    }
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
    final before = glyphsLeft;
    _hitsLeft = math.max(0, _hitsLeft - amount);
    final lost = before - glyphsLeft;
    final board = parent;
    if (lost > 0 && board != null) {
      Impact.damage(
        board,
        position + Vector2(0, size.y / 2 + 14),
        '−$lost ${lost == 1 ? 'glyph' : 'glyphs'}',
      );
    }
    if (isDefeated) {
      _embed();
      return;
    }
    Impact.hit(_actor);
    _actor.hit();
    audio.play(lost > 0 ? Cue.glyphLost : Cue.fontHit);
  }

  /// Embedded in the file, where it should have been all along.
  void _embed() {
    _actor.die();
    audio.play(Cue.fontEmbedded);
    _line?.removeFromParent();
    _line = null;
    for (final shot in [...?parent?.children.whereType<EnemyShot>()]) {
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
}

/// Where the two spaces of a line are, by their middles. The words fill
/// whatever is between them, wall to wall, however wide that makes a letter.
class LineLayout {
  const LineLayout(this.first, this.second);

  /// Both spaces to the left, both to the right, or one either way. Two
  /// different ones never share a space.
  static const List<LineLayout> _kinds = [
    LineLayout(210, 540),
    LineLayout(360, 690),
    LineLayout(210, 690),
  ];

  /// How far a space may be off its place.
  static const double _slack = 20;

  /// A layout like none of [instead]'s kind.
  factory LineLayout.random(math.Random random, {LineLayout? instead}) {
    final kinds = [
      for (final kind in _kinds)
        if (instead == null ||
            (kind.first - instead.first).abs() > _slack ||
            (kind.second - instead.second).abs() > _slack)
          kind,
    ];
    final kind = kinds[random.nextInt(kinds.length)];
    double off() => (random.nextDouble() * 2 - 1) * _slack;
    return LineLayout(kind.first + off(), kind.second + off());
  }

  /// How wide a space is: a full-size player, with room to be a bit off.
  static const double space = 160;

  final double first;
  final double second;

  List<double> get spaces => [first, second];

  /// Where every letter of [words] goes in a line [width] wide.
  List<Rect> letters(List<String> words, double width) {
    const half = space / 2;
    final spans = [
      (0.0, first - half),
      (first + half, second - half),
      (second + half, width),
    ];
    return [
      for (final (i, word) in words.indexed)
        for (var k = 0; k < word.length; k++)
          Rect.fromLTWH(
            spans[i].$1 + (spans[i].$2 - spans[i].$1) / word.length * k,
            0,
            (spans[i].$2 - spans[i].$1) / word.length,
            TextLine.lineHeight,
          ),
    ];
  }
}

/// What a line is doing.
enum LinePhase { typing, falling, substituting, reflowed }

/// A line of text falling down the board, with a font change on the way.
class TextLine extends PositionComponent with ParentIsA<ArenaFloor> {
  TextLine(
    this.boss, {
    required this.words,
    required this.before,
    required this.after,
    required this.substitute,
    required double boxShare,
    required math.Random random,
  }) : super(
         position: Vector2(0, topY),
         size: Vector2(boss.context.arenaSize.x, lineHeight),
         // Over the player: nobody is to wonder what hit them.
         priority: 4,
       ) {
    final characters = words.join();
    final places = before.letters(words, size.x);
    // Which ones the substitute lacks: exactly its share, wherever they are.
    final order = [for (var i = 0; i < characters.length; i++) i]
      ..shuffle(random);
    final missing = order
        .take((characters.length * boxShare).round())
        .toSet();
    for (var i = 0; i < characters.length; i++) {
      letters.add(
        LineLetter(
          index: i,
          character: characters[i],
          isMissing: missing.contains(i),
          place: places[i],
        ),
      );
    }
  }

  static const double lineHeight = 40;

  /// Where a line is typed, and where its font turns out to be missing.
  static const double topY = 4;
  static const double substituteY = 118;

  static const double typingTime = 1;
  static const double substituteTime = 1;
  static const double fallSpeed = 130;

  final MissingFontBoss boss;
  final List<String> words;

  /// Where its spaces are at first, and once it has another font.
  final LineLayout before;
  final LineLayout after;
  final String substitute;

  /// Every letter, broken ones left out.
  final List<LineLetter> letters = [];

  LinePhase get phase => _phase;
  LinePhase _phase = LinePhase.typing;
  double _inPhase = 0;

  /// Pep Talk's slower shots slow a line as well, and stretch its warnings.
  static double get _pace => PepTalk.current.shotSpeedScale;

  /// One line costs one hit at most, however long it takes to pass.
  bool _hasStruck = false;

  bool get isOver => y >= boss.context.arenaSize.y;

  @override
  Future<void> onLoad() async => addAll(letters);

  @override
  void update(double dt) {
    super.update(dt);
    if (boss.isDefeated) {
      return;
    }
    _inPhase += dt * _pace;
    switch (_phase) {
      case LinePhase.typing:
        final typed = _inPhase / typingTime * letters.length;
        for (final (i, letter) in letters.indexed) {
          letter.isTyped = i < typed;
        }
        if (_inPhase >= typingTime) {
          _enter(LinePhase.falling);
        }
      case LinePhase.falling:
        y += fallSpeed * _pace * dt;
        if (y >= substituteY) {
          y = substituteY;
          _enter(LinePhase.substituting);
          boss.audio.play(Cue.fontMissing);
        }
      case LinePhase.substituting:
        if (_inPhase >= substituteTime) {
          _enter(LinePhase.reflowed);
          _reflow();
        }
      case LinePhase.reflowed:
        y += fallSpeed * _pace * dt;
    }
    _strike();
  }

  void _enter(LinePhase phase) {
    _phase = phase;
    _inPhase = 0;
  }

  /// Gives every letter that is left its new width, and those the substitute
  /// lacks their box.
  void _reflow() {
    final places = after.letters(words, size.x);
    // Broken letters keep their place: a hole shot into a word stays there.
    for (final letter in letters) {
      letter.reflow(places[letter.index]);
    }
    boss.audio.play(Cue.fontReplaced);
  }

  void _strike() {
    letters.removeWhere((letter) => letter.isBroken);
    if (_hasStruck || _phase == LinePhase.typing) {
      return;
    }
    if (touches(boss.aimAt(), boss.context.playerRadius())) {
      _hasStruck = true;
      boss.context.strikePlayer();
    }
  }

  /// Whether a letter is on somebody at [body], [radius] big.
  bool touches(Vector2 body, double radius) => letters.any(
    (letter) => rectTouches(
      letter.place.translate(0, y),
      body,
      radius,
    ),
  );

  static bool rectTouches(Rect rect, Vector2 body, double radius) {
    final dx = body.x - body.x.clamp(rect.left, rect.right);
    final dy = body.y - body.y.clamp(rect.top, rect.bottom);
    return dx * dx + dy * dy < radius * radius;
  }

  final Paint _space = Paint()..color = const Color(0x33F4B942);
  final Paint _spaceEdge = Paint()
    ..color = Palette.highlight
    ..strokeWidth = 3;

  /// Drawn by the line but not clipped with it: where the spaces will be.
  void _paintNewSpaces(Canvas canvas) {
    final floor = parent.size.y - y;
    for (final middle in after.spaces) {
      const half = LineLayout.space / 2;
      canvas.drawRect(
        Rect.fromLTRB(middle - half, 0, middle + half, floor),
        _space,
      );
      for (final x in [middle - half, middle + half]) {
        drawDashedLine(canvas, Offset(x, 0), Offset(x, floor), _spaceEdge);
      }
    }
    SlideText.showBody.render(
      canvas,
      'Font missing. Using $substitute.',
      Vector2(size.x / 2, lineHeight + 24),
      anchor: Anchor.center,
    );
  }

  /// Cut off at the edge of the board, where it leaves.
  @override
  void renderTree(Canvas canvas) {
    canvas
      ..save()
      ..clipRect(parent.size.toRect());
    super.renderTree(canvas);
    canvas.restore();
  }

  @override
  void render(Canvas canvas) {
    if (_phase == LinePhase.substituting) {
      _paintNewSpaces(canvas);
    }
  }
}

/// One letter of a line. A bullet point breaks it, unless the font lacks it.
class LineLetter extends PositionComponent
    with CollisionCallbacks, HasAudio, ParentIsA<TextLine> {
  LineLetter({
    required this.index,
    required this.character,
    required this.isMissing,
    required Rect place,
  }) : _place = place,
       super(
         position: Vector2(place.left, place.top),
         size: Vector2(place.width, place.height),
         children: [RectangleHitbox()],
       );

  final String character;

  /// Whether the substitute font lacks it, so it becomes an empty box.
  final bool isMissing;

  /// Which letter of the line it is, counting broken ones.
  final int index;

  /// Where it is in the line.
  Rect get place => _place;
  Rect _place;

  bool isTyped = false;

  /// Whether it is a box by now.
  bool get isBox => _isBox;
  bool _isBox = false;
  bool _isSubstituted = false;

  bool get isBroken => _isBroken;
  bool _isBroken = false;

  void reflow(Rect place) {
    _place = place;
    position.setValues(place.left, place.top);
    size.setValues(place.width, place.height);
    _isSubstituted = true;
    _isBox = isMissing;
  }

  @override
  void onCollisionStart(
    Set<Vector2> intersectionPoints,
    PositionComponent other,
  ) {
    super.onCollisionStart(intersectionPoints, other);
    if (other is! BulletPoint || !isTyped || _isBroken) {
      return;
    }
    other.removeFromParent();
    if (_isBox) {
      audio.play(Cue.boxBlocked);
      return;
    }
    _isBroken = true;
    audio.play(Cue.letterBroken);
    removeFromParent();
  }

  final Paint _fill = Paint()..color = const Color(0xE6FFFCF5);
  final Paint _substituted = Paint()..color = const Color(0xE6F2DFAF);
  final Paint _boxFill = Paint()..color = const Color(0xE61A2233);
  final Paint _boxEdge = Paint()
    ..color = Palette.missingFont
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4;

  @override
  void render(Canvas canvas) {
    if (!isTyped) {
      return;
    }
    final tile = size.toRect().deflate(1.5);
    if (_isBox) {
      canvas
        ..drawRect(tile, _boxFill)
        ..drawRect(tile.deflate(4), _boxEdge);
      return;
    }
    canvas.drawRect(tile, _isSubstituted ? _substituted : _fill);
    // As wide as the font makes it, which is the whole trouble.
    final natural = SlideText.glyph.getLineMetrics(character).width;
    canvas
      ..save()
      ..translate(width / 2, height / 2)
      ..scale((width - 8) / math.max(natural, 1), 1);
    SlideText.glyph.render(
      canvas,
      character,
      Vector2.zero(),
      anchor: Anchor.center,
    );
    canvas.restore();
  }
}

/// A single character, thrown between lines.
class GlyphShot extends EnemyShot {
  GlyphShot({
    required this.character,
    required super.position,
    required super.velocity,
  }) : super(size: 28);

  static const double speed = 240;

  /// The ones that always go first. An empty one is a box.
  static const List<String> characters = ['&', '@', '?', '%', ''];

  final String character;

  /// It stays the right way up, to be read.
  @override
  bool get pointsAlongVelocity => false;

  final Paint _tile = Paint()..color = Palette.missingFont;
  final Paint _box = Paint()
    ..color = Palette.ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3;

  @override
  void render(Canvas canvas) {
    canvas.drawRect(size.toRect(), _tile);
    if (character.isEmpty) {
      canvas.drawRect(size.toRect().deflate(6), _box);
      return;
    }
    SlideText.glyphSmall.render(
      canvas,
      character,
      size / 2,
      anchor: Anchor.center,
    );
  }
}
