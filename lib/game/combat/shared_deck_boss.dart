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
import 'pep_talk.dart';
import 'projectiles.dart';

/// Somebody else in the file: a name nobody recognises, and a colour.
class Editor {
  const Editor(this.name, this.colour);

  final String name;
  final Color colour;

  /// Everyone who has the link. They leave from the end of the list.
  static const List<Editor> everyone = [
    Editor('Capybara', Color(0xFFE0662F)),
    Editor('Axolotl', Color(0xFFD14FA8)),
    Editor('Narwhal', Color(0xFF4F8DF0)),
    Editor('Pangolin', Color(0xFFC9962B)),
    Editor('Quokka', Color(0xFF3FA37A)),
    Editor('Tapir', Color(0xFF9B7BE0)),
    Editor('Wombat', Color(0xFFD9534F)),
    Editor('Lemur', Color(0xFF2FA3A1)),
    Editor('Someone from Legal', Color(0xFF98A3BA)),
  ];
}

/// The eighth boss: the deck nine people are editing while it is presented.
///
/// Every other feature is one thing. This one is about **whose** it is:
///
///  * **The boss is one of several files.** Beside *Q3 Results* there are
///    conflicted copies that look exactly like it, apart from the name. Hit a
///    copy and it bursts into comments. Every few seconds the files sync, and
///    come back in another order.
///  * **The floor is not yours either.** Editors select parts of it, and a
///    moment later that part is locked: whoever is standing there is hit and
///    put out, and nobody gets back in until they let go.
///
/// Its health is the people in the file. Every few hits one of them leaves.
class SharedDeckBoss extends Boss with BulletTarget {
  SharedDeckBoss(super.context, {int? seed})
    : _random = math.Random(seed),
      super(
        position: Vector2(context.arenaSize.x / 2, slotY),
        size: DeckWindow.windowSize,
      );

  final math.Random _random;

  static const int hitsPerEditor = 3;

  /// How many places there are for a file, and how high they hang.
  static const int slotCount = 4;
  static const double slotY = 82;

  /// The names copies go by. The original is the only [originalName].
  static const String originalName = 'Q3 Results';
  static const List<String> copyNames = [
    'Q3 Results (1)',
    'Q3 Results OLD',
    'Copy of Q3 Results',
  ];

  static const double syncInterval = 7;
  static const double syncTime = 0.9;

  /// Seconds between throws. Longer than the player's grace window, as for
  /// every boss.
  static const double fireInterval = 1.4;
  static const double fanStep = 0.62;

  /// How many comments a copy bursts into: few enough to slip between.
  static const int burstSize = 8;

  static const double lockInterval = 2.7;

  /// How many parts of the floor can be taken at once.
  static const int maxLocks = 2;

  int _hitsLeft = Editor.everyone.length * hitsPerEditor;
  double _sinceSync = 0;
  double _sinceThrow = 0;
  double _sinceLock = 0;
  int _lockTurn = 0;

  /// How far into a sync the files are, or null between two.
  double? _syncing;
  late Vector2 _from = position.clone();
  late Vector2 _to = position.clone();

  late final DeckWindow _window;
  final List<ConflictedCopy> _copies = [];
  final List<EditorLock> _locks = [];

  /// The copies hanging beside the original just now.
  List<ConflictedCopy> get copies => List.unmodifiable(_copies);

  /// The parts of the floor marked or locked just now.
  List<EditorLock> get locks => List.unmodifiable(_locks);

  bool get isSyncing => _syncing != null;

  /// Everyone still in the file.
  Iterable<Editor> get editors => Editor.everyone.take(editorsLeft);

  int get editorsLeft => (_hitsLeft / hitsPerEditor).ceil();

  @override
  int get remainingHits => _hitsLeft;

  @override
  int get totalHits => Editor.everyone.length * hitsPerEditor;

  @override
  String get readout => switch (editorsLeft) {
    0 => 'just you',
    1 => '1 person editing',
    final count => '$count people editing',
  };

  @override
  bool get isDefeated => _hitsLeft == 0;

  @override
  bool get isTargetable => !isDefeated && !isSyncing;

  @override
  Iterable<Cue> get cues => const [
    Cue.sharedHit,
    Cue.copyBurst,
    Cue.deckSync,
    Cue.lockWarning,
    Cue.lockClosed,
    Cue.editorLeft,
    Cue.sharingStopped,
  ];

  /// Where the file in [slot] hangs.
  Vector2 slotPosition(int slot) =>
      Vector2(context.arenaSize.x * (slot + 0.5) / slotCount, slotY);

  @override
  Future<void> onLoad() async {
    await addAll([RectangleHitbox(), _window = DeckWindow(originalName)]);
  }

  @override
  void onMount() {
    super.onMount();
    parent?.add(_LockKeeper(this));
    sync();
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (isDefeated) {
      return;
    }
    final syncing = _syncing;
    if (syncing != null) {
      _advanceSync(syncing + dt);
    } else {
      _sinceSync += dt;
      _sinceThrow += dt;
      if (_sinceThrow >= fireInterval) {
        _sinceThrow = 0;
        _throwComments();
      }
      if (_sinceSync >= syncInterval) {
        sync();
      }
    }
    _sinceLock += dt;
    if (_sinceLock >= lockInterval) {
      _sinceLock = 0;
      _selectSomewhere();
    }
  }

  // --- Files ---------------------------------------------------------------

  /// Syncs the files: they run together, unnamed, and come apart again in
  /// another order, with every copy back. Two copies at first, and one more
  /// once half the editors have gone. Public so a test need not wait.
  void sync() {
    final wanted = editorsLeft * 2 > Editor.everyone.length ? 2 : 3;
    while (_copies.length < wanted) {
      final copy = ConflictedCopy(
        position: position.clone(),
        onBurst: _onCopyBurst,
      );
      _copies.add(copy);
      parent?.add(copy);
    }
    final names = [...copyNames]..shuffle(_random);
    final slots = [for (var i = 0; i < slotCount; i++) i]..shuffle(_random);
    _from = position.clone();
    _to = slotPosition(slots.first);
    _window.name = null;
    for (final (i, copy) in _copies.indexed) {
      copy
        ..from = copy.position.clone()
        ..to = slotPosition(slots[i + 1])
        ..nextName = names[i]
        ..isSyncing = true;
    }
    _syncing = 0;
    _sinceSync = 0;
    audio.play(Cue.deckSync);
  }

  void _advanceSync(double elapsed) {
    final t = math.min(elapsed / syncTime, 1.0);
    _syncing = elapsed;
    position.setFrom(_onTheWay(_from, _to, t));
    for (final copy in _copies) {
      copy.position.setFrom(_onTheWay(copy.from, copy.to, t));
    }
    if (t < 1) {
      return;
    }
    _syncing = null;
    // A moment to read the names before anything is thrown.
    _sinceThrow = 0;
    _window.name = originalName;
    for (final copy in _copies) {
      copy.isSyncing = false;
    }
  }

  /// All the way into one pile for the first half, and out for the second,
  /// so nobody can follow the original with their eyes: it has to be read.
  Vector2 _onTheWay(Vector2 from, Vector2 to, double t) {
    final pile = Vector2(context.arenaSize.x / 2, slotY);
    return t < 0.5
        ? from + (pile - from) * Curves.easeInOut.transform(t * 2)
        : pile + (to - pile) * Curves.easeInOut.transform(t * 2 - 1);
  }

  /// The wrong file: it comes apart into comments, and stays gone until the
  /// next sync.
  void _onCopyBurst(ConflictedCopy copy) {
    _copies.remove(copy);
    audio.play(Cue.copyBurst);
    final toPlayer = aimAt() - copy.position;
    final heading = math.atan2(toPlayer.y, toPlayer.x);
    const step = 2 * math.pi / burstSize;
    for (var i = 0; i < burstSize; i++) {
      _throwComment(copy.position, heading + step * i);
    }
  }

  void _throwComments() {
    final toPlayer = aimAt() - position;
    final heading = math.atan2(toPlayer.y, toPlayer.x);
    for (var i = -1; i <= 1; i++) {
      _throwComment(position, heading + fanStep * i);
    }
  }

  void _throwComment(Vector2 from, double angle) => parent?.add(
    CommentShot(
      position: from.clone(),
      velocity: Vector2(math.cos(angle), math.sin(angle))
        ..scale(CommentShot.speed),
    ),
  );

  // --- Locks ---------------------------------------------------------------

  /// Every other time an editor wants exactly the part the player is in, and
  /// otherwise any part at all.
  void _selectSomewhere() {
    if (_locks.length >= maxLocks) {
      return;
    }
    final free = [
      for (final area in LockArea.all)
        if (_locks.every((lock) => lock.area.leavesRoomBeside(area))) area,
    ];
    final wanted = LockArea.at(aimAt(), context.arenaSize);
    final area = _lockTurn.isEven && free.contains(wanted)
        ? wanted
        : free[_random.nextInt(free.length)];
    select(area);
  }

  /// Has an editor select [area]: a warning first, then it is locked. Public
  /// so a test can choose one.
  EditorLock select(LockArea area) {
    final lock = EditorLock(
      area: area,
      editor: Editor.everyone[_lockTurn++ % editorsLeft],
      bounds: area.boundsIn(context.arenaSize),
      onClosed: _onLockClosed,
      onReleased: _locks.remove,
    );
    _locks.add(lock);
    parent?.add(lock);
    audio.play(Cue.lockWarning);
    return lock;
  }

  void _onLockClosed(EditorLock lock) {
    audio.play(Cue.lockClosed);
    if (lock.overlaps(aimAt(), context.playerRadius() * 0.8)) {
      context.strikePlayer();
    }
  }

  // --- Hits ----------------------------------------------------------------

  @override
  void onCollisionStart(
    Set<Vector2> intersectionPoints,
    PositionComponent other,
  ) {
    super.onCollisionStart(intersectionPoints, other);
    // Mid-sync the files are nobody's in particular: shots fly past.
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
    final before = editorsLeft;
    _hitsLeft = math.max(0, _hitsLeft - amount);
    final left = before - editorsLeft;
    final board = parent;
    if (left > 0 && board != null) {
      Impact.damage(
        board,
        position + Vector2(0, size.y / 2 + 20),
        left == 1 ? '${Editor.everyone[before - 1].name} left' : '−$left people',
      );
    }
    if (isDefeated) {
      _stopSharing();
      return;
    }
    Impact.hit(_window.actor);
    _window.actor.hit();
    audio.play(left > 0 ? Cue.editorLeft : Cue.sharedHit);
  }

  /// Sharing switched off: the copies, the locks and the comments all go.
  void _stopSharing() {
    _window.actor.die();
    audio.play(Cue.sharingStopped);
    for (final gone in <Component>[
      ..._copies,
      ..._locks,
      ...?parent?.children.whereType<EnemyShot>(),
    ]) {
      gone.removeFromParent();
    }
    _copies.clear();
    _locks.clear();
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
}

/// A file as it hangs in the arena. The original and its copies are drawn by
/// this one class, so nothing but the name can give them away.
class DeckWindow extends PositionComponent {
  DeckWindow(this.name) : super(size: windowSize);

  static Vector2 get windowSize => Vector2(186, 132);

  static const double _bar = 32;

  /// The file's name, or null while it syncs.
  String? name;

  final ShapeActor actor = ShapeActor(
    actor: 'shared_deck',
    tint: Palette.sharedDeck,
    position: Vector2(93, 80),
    size: Vector2.all(94),
    anchor: Anchor.center,
    bobbing: false,
  );

  @override
  Future<void> onLoad() async => add(actor);

  final Paint _paper = Paint()..color = Palette.slide;
  final Paint _title = Paint()..color = Palette.sharedDeckDark;
  final Paint _edge = Paint()
    ..color = Palette.sharedDeck
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3;

  @override
  void render(Canvas canvas) {
    final window = RRect.fromRectAndRadius(
      size.toRect(),
      const Radius.circular(8),
    );
    canvas
      ..save()
      ..clipRRect(window)
      ..drawRRect(window, _paper)
      ..drawRect(Rect.fromLTWH(0, 0, width, _bar), _title)
      ..restore()
      ..drawRRect(window, _edge);
    SlideText.paneTitle.render(
      canvas,
      name ?? 'Syncing…',
      Vector2(width / 2, _bar / 2),
      anchor: Anchor.center,
    );
  }
}

/// Another file, very nearly the right one. Aim assist does not fall for it.
class ConflictedCopy extends PositionComponent with CollisionCallbacks {
  ConflictedCopy({required super.position, required this.onBurst})
    : super(size: DeckWindow.windowSize, anchor: Anchor.center);

  final void Function(ConflictedCopy copy) onBurst;

  final DeckWindow _window = DeckWindow(null);

  /// Where the sync under way takes it, and what it is called afterwards.
  Vector2 from = Vector2.zero();
  Vector2 to = Vector2.zero();
  String nextName = '';

  String? get name => _window.name;

  bool get isSyncing => _isSyncing;
  bool _isSyncing = false;
  set isSyncing(bool value) {
    _isSyncing = value;
    _window.name = value ? null : nextName;
  }

  bool _burst = false;

  @override
  Future<void> onLoad() async => addAll([RectangleHitbox(), _window]);

  @override
  void onCollisionStart(
    Set<Vector2> intersectionPoints,
    PositionComponent other,
  ) {
    super.onCollisionStart(intersectionPoints, other);
    if (other is! BulletPoint || _isSyncing) {
      return;
    }
    other.removeFromParent();
    burst();
  }

  /// Comes apart. One hit is enough: there was never much in it.
  void burst() {
    if (_burst) {
      return;
    }
    _burst = true;
    removeFromParent();
    onBurst(this);
  }
}

/// One of the parts the floor is divided into for editors to select.
class LockArea {
  const LockArea(this.column, this.row);

  static const int columns = 4;
  static const int rows = 2;

  final int column;
  final int row;

  static final List<LockArea> all = [
    for (var row = 0; row < rows; row++)
      for (var column = 0; column < columns; column++) LockArea(column, row),
  ];

  /// The part [position] lies in.
  static LockArea at(Vector2 position, Vector2 arena) => LockArea(
    (position.x / arena.x * columns).floor().clamp(0, columns - 1),
    (position.y / arena.y * rows).floor().clamp(0, rows - 1),
  );

  Rect boundsIn(Vector2 arena) {
    final width = arena.x / columns;
    final height = arena.y / rows;
    return Rect.fromLTWH(column * width, row * height, width, height);
  }

  /// Whether this and [other] can both be locked. Not the same part twice,
  /// and not two that meet at a corner: between them they would shut
  /// somebody in.
  bool leavesRoomBeside(LockArea other) {
    final across = (column - other.column).abs();
    final down = (row - other.row).abs();
    return across + down > 0 && !(across == 1 && down == 1);
  }

  @override
  bool operator ==(Object other) =>
      other is LockArea && other.column == column && other.row == row;

  @override
  int get hashCode => Object.hash(column, row);

  @override
  String toString() => 'LockArea($column, $row)';
}

/// A part of the floor an editor has selected: dashed while it is only
/// selected, solid once it is locked, and gone again when they let go.
class EditorLock extends PositionComponent {
  EditorLock({
    required this.area,
    required this.editor,
    required this.bounds,
    required this.onClosed,
    required this.onReleased,
  }) : warning = warningTime / PepTalk.current.shotSpeedScale,
       super(
         position: Vector2(bounds.left, bounds.top),
         size: Vector2(bounds.width, bounds.height),
         // On the floor, under everyone.
         priority: -1,
       );

  /// How long a selection shows before it locks. Stretched by Pep Talk's
  /// slower shots, as every warning is.
  static const double warningTime = 1.5;
  final double warning;

  static const double heldFor = 2.8;

  final LockArea area;
  final Editor editor;
  final Rect bounds;

  final void Function(EditorLock lock) onClosed;
  final void Function(EditorLock lock) onReleased;

  double _elapsed = 0;

  bool get isClosed => _elapsed >= warning;

  /// Whether a body of [radius] at [position] is in it.
  bool overlaps(Vector2 position, double radius) {
    final nearest = Vector2(
      position.x.clamp(bounds.left, bounds.right),
      position.y.clamp(bounds.top, bounds.bottom),
    );
    return nearest.distanceTo(position) < radius;
  }

  @override
  void update(double dt) {
    super.update(dt);
    final wasClosed = isClosed;
    _elapsed += dt;
    if (!wasClosed && isClosed) {
      onClosed(this);
    }
    if (_elapsed >= warning + heldFor) {
      removeFromParent();
      onReleased(this);
    }
  }

  late final Paint _fill = Paint();
  late final Paint _edge = Paint()
    ..color = editor.colour
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4;

  @override
  void render(Canvas canvas) {
    final area = size.toRect().deflate(4);
    final frame = RRect.fromRectAndRadius(area, const Radius.circular(6));
    // It fills up as it is about to lock, so the time left can be seen.
    _fill.color = editor.colour.withValues(alpha: isClosed ? 0.5 : 0.16);
    canvas.drawRRect(frame, _fill);
    if (isClosed) {
      canvas.drawRRect(frame, _edge);
      _drawPadlock(canvas, area.center);
    } else {
      final filled = area.height * (_elapsed / warning);
      canvas.drawRect(
        Rect.fromLTRB(area.left, area.bottom - filled, area.right, area.bottom),
        _fill,
      );
      drawDashedRRect(canvas, frame, _edge);
    }
    // The cursor comes in from outside and settles where the name is read.
    final arrival = Motion.reduced ? 1.0 : math.min(_elapsed / 0.4, 1.0);
    final offset = (1 - Curves.easeOut.transform(arrival)) * 60;
    paintEditorCursor(
      canvas,
      Offset(area.left + 14 + offset, area.bottom - 50 + offset),
      editor,
    );
  }

  void _drawPadlock(Canvas canvas, Offset centre) {
    final body = Paint()..color = Palette.slide;
    final shackle = Paint()
      ..color = Palette.slide
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    canvas
      ..drawArc(
        Rect.fromCenter(
          center: centre.translate(0, -14),
          width: 26,
          height: 32,
        ),
        math.pi,
        math.pi,
        false,
        shackle,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: centre, width: 42, height: 30),
          const Radius.circular(5),
        ),
        body,
      );
  }
}

/// Draws a shared cursor with its owner's name on a flag, pointing at [tip].
void paintEditorCursor(Canvas canvas, Offset tip, Editor editor) {
  final colour = Paint()..color = editor.colour;
  final arrow = Path()
    ..moveTo(tip.dx, tip.dy)
    ..lineTo(tip.dx + 5, tip.dy + 20)
    ..lineTo(tip.dx + 10, tip.dy + 12)
    ..lineTo(tip.dx + 19, tip.dy + 11)
    ..close();
  final text = SlideText.editorName;
  final width = text.getLineMetrics(editor.name).width;
  final flag = Rect.fromLTWH(tip.dx + 14, tip.dy + 17, width + 14, 24);
  canvas
    ..drawPath(arrow, colour)
    ..drawRRect(
      RRect.fromRectAndRadius(flag, const Radius.circular(4)),
      colour,
    );
  text.render(
    canvas,
    editor.name,
    Vector2(flag.left + 7, flag.center.dy),
    anchor: Anchor.centerLeft,
  );
}

/// Keeps the player out of whatever is locked.
///
/// Apart from the boss because it has to run after the player has walked,
/// and components update in the order of their priority.
class _LockKeeper extends Component with ParentIsA<ArenaFloor> {
  _LockKeeper(this.boss) : super(priority: 5);

  final SharedDeckBoss boss;

  /// How fast somebody caught inside is put out. Faster than anyone walks,
  /// so it also holds against walking in.
  static const double pushSpeed = 1100;

  @override
  void update(double dt) {
    super.update(dt);
    if (boss.isDefeated) {
      removeFromParent();
      return;
    }
    final out = wayOut(
      boss.aimAt(),
      boss.context.playerRadius(),
      [
        for (final lock in boss.locks)
          if (lock.isClosed) lock.bounds,
      ],
      boss.context.arenaSize,
    );
    if (out == null) {
      return;
    }
    final step = pushSpeed * dt;
    boss.context.carryPlayer(
      out.length > step ? (out..scaleTo(step)) : out,
    );
  }
}

/// The shortest way for a body of [radius] at [position] to be clear of every
/// one of [locked], staying inside [arena]; null when it already is, or when
/// there is none.
Vector2? wayOut(
  Vector2 position,
  double radius,
  List<Rect> locked,
  Vector2 arena,
) {
  bool isIn(Vector2 at, Rect area) =>
      at.x + radius > area.left + 0.01 &&
      at.x - radius < area.right - 0.01 &&
      at.y + radius > area.top + 0.01 &&
      at.y - radius < area.bottom - 0.01;
  bool fits(Vector2 at) =>
      at.x >= radius - 0.01 &&
      at.x <= arena.x - radius + 0.01 &&
      at.y >= radius - 0.01 &&
      at.y <= arena.y - radius + 0.01 &&
      !locked.any((area) => isIn(at, area));

  if (!locked.any((area) => isIn(position, area))) {
    return null;
  }
  Vector2? best;
  for (final area in locked) {
    for (final exit in [
      Vector2(area.left - radius, position.y),
      Vector2(area.right + radius, position.y),
      Vector2(position.x, area.top - radius),
      Vector2(position.x, area.bottom + radius),
    ]) {
      final offset = exit - position;
      if (fits(exit) && (best == null || offset.length < best.length)) {
        best = offset;
      }
    }
  }
  return best;
}

/// What a shared deck throws: a comment nobody has resolved.
class CommentShot extends EnemyShot {
  CommentShot({required super.position, required super.velocity})
    : super(size: 26);

  static const double speed = 235;

  /// It stays the right way up, to be read.
  @override
  bool get pointsAlongVelocity => false;

  final Paint _bubble = Paint()..color = Palette.highlight;
  final Paint _line = Paint()
    ..color = Palette.ink
    ..strokeWidth = 2;

  @override
  void render(Canvas canvas) {
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(0, 2, 26, 18),
          const Radius.circular(5),
        ),
        _bubble,
      )
      ..drawPath(
        Path()
          ..moveTo(5, 18)
          ..lineTo(5, 26)
          ..lineTo(13, 19)
          ..close(),
        _bubble,
      )
      ..drawLine(const Offset(5, 8), const Offset(21, 8), _line)
      ..drawLine(const Offset(5, 13), const Offset(16, 13), _line);
  }
}
