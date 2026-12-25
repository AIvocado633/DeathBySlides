import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flame/components.dart';

import '../audio/game_audio.dart';
import '../combat/build_order_boss.dart' show BuildPane, BuildQueue;
import '../combat/shared_deck_boss.dart' show Editor, paintEditorCursor;
import '../components/low_resolution.dart';
import '../components/shape_actor.dart';
import '../components/slide_painting.dart';
import '../slide/fly_in.dart';
import '../slide/slide_metrics.dart';
import '../theme/palette.dart';
import '../theme/slide_text.dart';
import 'cutscene_page.dart';

/// The story between two slides: the same night, a little later each time.
///
/// Scene [after] plays once slide [after] is won, on the way into the next
/// one. From scene 6 on the presenter is on stage, and scene 12 comes before the
/// end of the show. Each shows the clock moving on, the beaten feature gone, and the
/// next one turning up.
class StoryPage extends CutscenePage {
  StoryPage({required this.after})
    : assert(scenes.containsKey(after), 'No story after slide $after');

  /// The slide this scene follows.
  final int after;

  /// What each scene opens on: the time, and its first line.
  static const Map<int, ({String clock, String opening})> scenes = {
    1: (clock: '12:40 AM', opening: '12:40 AM. The title fits at last.'),
    2: (clock: '1:55 AM', opening: '1:55 AM. Bullets again. Much better.'),
    3: (clock: '3:30 AM', opening: '3:30 AM. Plain again. A bit dull, though.'),
    4: (clock: '5:10 AM', opening: '5:10 AM. The animations are gone.'),
    5: (clock: '7:45 AM', opening: '7:45 AM. Everything lines up.'),
    6: (clock: '8:59 AM', opening: '8:59 AM. The deck is done.'),
    7: (clock: '9:06 AM', opening: '9:06 AM. The video is over.'),
    8: (clock: '9:13 AM', opening: '9:13 AM. Everybody has left the file.'),
    9: (clock: '9:20 AM', opening: '9:20 AM. The deck has stopped.'),
    10: (clock: '9:31 AM', opening: '9:31 AM. The right screen, at last.'),
    11: (clock: '9:42 AM', opening: '9:42 AM. The battery is flat.'),
    12: (clock: '9:51 AM', opening: '9:51 AM. Every letter is back.'),
  };

  static const double sceneLength = 8.5;

  @override
  double get length => sceneLength;

  late final PositionComponent _editor;
  late final EditorScene _scene;

  @override
  Iterable<Cue> get cues => [
    ...super.cues,
    Cue.bulletPoint,
    Cue.buildStepStarted,
    Cue.themeApplied,
    Cue.buildReorder,
    Cue.snapHit,
    Cue.gridFiner,
    Cue.compatibilityChecker,
    Cue.videoBuffering,
    Cue.lockWarning,
    Cue.lockClosed,
    Cue.advanceSlide,
    Cue.advanceWarning,
    Cue.displaysSwapped,
    Cue.laserLocked,
    Cue.laserDrawing,
    Cue.fontMissing,
    Cue.fontReplaced,
    Cue.applause,
  ];

  @override
  Future<void> build() async {
    _editor = PositionComponent(size: slideSize);
    _scene = EditorScene(
      _editor,
      clock: scenes[after]!.clock,
      bullets: after != 1 && after != 4,
      presenterAt: after == 3 ? Vector2(900, 330) : null,
    );
    await add(_editor);
  }

  @override
  void markSeen() => unawaited(game.save.markStorySeen(after));

  @override
  void plan() {
    at(0, () => say(scenes[after]!.opening));
    switch (after) {
      case 1:
        _diagramWizardArrives();
      case 2:
        _masterTemplateArrives();
      case 3:
        _buildOrderArrives();
      case 4:
        _snapToGridArrives();
      case 5:
        _legacyFormatArrives();
      case 6:
        _embeddedVideoArrives();
      case 7:
        _sharedDeckArrives();
      case 8:
        _autoAdvanceArrives();
      case 9:
        _presenterViewArrives();
      case 10:
        _laserPointerArrives();
      case 11:
        _missingFontArrives();
      default:
        _theEnd();
    }
  }

  /// After Shrink-to-Fit: three bullets, and a suggestion with one button.
  void _diagramWizardArrives() {
    for (final (i, bullet) in _scene.bullets.indexed) {
      at(1.6 + i * 0.25, () {
        game.audio.play(Cue.bulletPoint);
        _editor.add(bullet..flyIn());
      });
    }
    at(3.2, () {
      say('Then the editor had a suggestion.');
      game.audio.play(Cue.buildStepStarted);
      popIn(
        this,
        EditorDialog(
          title: 'Design Ideas',
          message: 'Turn these bullets into a diagram?',
          button: 'Yes',
          position: Vector2(560, 400),
        ),
      );
    });
    at(5.2, () {
      say('There was only one button.');
      game.audio.play(Cue.diagramReflow);
      _scene.cameo(
        this,
        'diagram_wizard',
        Palette.diagramWizard,
        Vector2(820, 520),
      );
    });
  }

  /// After the Diagram Wizard: a quick look at the themes.
  void _masterTemplateArrives() {
    at(2.2, () {
      say('Just a quick look at the themes…');
      _scene.openTab('Tweak');
    });
    at(3.6, () {
      popIn(
        this,
        EditorDialog(
          title: 'Master Template',
          message: 'Apply this theme to every slide?',
          button: 'Apply to All',
          position: Vector2(560, 400),
        ),
      );
    });
    at(5.4, () {
      say('It applied to every slide.');
      game.audio.play(Cue.themeApplied);
      _scene.tint(const Color(0x40C77D1A));
      _scene.cameo(
        this,
        'master_template',
        Palette.masterTemplate,
        Vector2(700, 150),
      );
    });
  }

  /// After the Master Template: one animation, to make it pop.
  void _buildOrderArrives() {
    at(2.2, () {
      say('One animation, to make it pop.');
      game.audio.play(Cue.buildStepStarted);
      _scene.openTab('Motion');
      popIn(_editor, _Star(position: Vector2(560, 160)));
    });
    at(4.2, () {
      say('It came with sixteen friends.');
      game.audio.play(Cue.buildReorder);
      _scene.presenter.hit();
      _editor.add(
        BuildPane(
          queue: BuildQueue(BuildQueue.opening()),
          position: Vector2(1080, 150),
        )..flyIn(from: Vector2(220, 0)),
      );
    });
  }

  /// After the Build Order: a box that will not stay put.
  void _snapToGridArrives() {
    final box = _Box(position: Vector2(300, 380));
    at(0, () => _editor.add(box));
    at(2, () => say('Just a little to the left…'));
    for (final start in [2.0, 3.4]) {
      at(start, () => glide(box, Vector2(272, 380)));
      at(start + 0.7, () {
        game.audio.play(Cue.snapHit);
        glide(box, Vector2(300, 380), duration: 0.08);
      });
    }
    at(5.2, () {
      say('Snap to Grid had been on all along.');
      game.audio.play(Cue.gridFiner);
      _editor.add(_GridOverlay());
      _scene.cameo(this, 'snap_to_grid', Palette.snapToGrid, Vector2(720, 520));
    });
  }

  /// After Snap to Grid: save, and done.
  void _legacyFormatArrives() {
    at(2, () {
      say('Save, and done.');
      _scene.status('Saving…');
    });
    at(3.4, () {
      game.audio.play(Cue.compatibilityChecker);
      add(
        LegacyDialog(
          title: 'Save As',
          lines: const [
            'Q3 Results.sld',
            'This deck is in an old format.',
            'Keep it that way?',
          ],
        ),
      );
    });
    at(5.2, () {
      say('The deck had other plans.');
      _scene.presenter.hit();
      _editor.decorator.addLast(LowResolution(slideSize, factor: 3));
    });
  }

  /// The stage, lights down, with the presenter at [x].
  ShapeActor _onStage({required double x}) {
    final presenter = ShapeActor(
      actor: 'hero',
      position: Vector2(x, 400),
      size: Vector2.all(240),
      anchor: Anchor.center,
    )..priority = 5;
    at(0, () {
      blackout.opacity = 1;
      addAll([_Stage(), presenter]);
    });
    return presenter;
  }

  /// A feature turning up beside the presenter, on stage.
  void _interrupt(ShapeActor presenter, String actor, Color tint) {
    presenter.hit();
    popIn(
      this,
      ShapeActor(
        actor: actor,
        tint: tint,
        position: Vector2(900, 440),
        size: Vector2.all(160),
        anchor: Anchor.center,
      )..priority = 5,
    );
  }

  /// After the Legacy Format: on stage at last, with a video.
  void _embeddedVideoArrives() {
    final presenter = _onStage(x: -160);
    at(2.2, () {
      say('The presenter walks on stage.');
      presenter.walking = true;
      glide(presenter, Vector2(kSlideWidth / 2, 400), duration: 1.6);
    });
    at(3.9, () => presenter.walking = false);
    at(4.2, () {
      say('“Let us start with a short video.”');
      add(_Projection(1));
    });
    at(6, () {
      say('It had worked at home.');
      game.audio.play(Cue.videoBuffering);
      _interrupt(presenter, 'embedded_video', Palette.embeddedVideo);
    });
  }

  /// After Embedded Video: the presenter is not alone in the file.
  void _sharedDeckArrives() {
    final presenter = _onStage(x: kSlideWidth / 2);
    final wall = _Projection(2);
    at(0, () => add(wall));
    at(2.2, () => say('“Our numbers speak for themselves.”'));
    const cursors = [Offset(30, 32), Offset(130, 84), Offset(60, 116)];
    for (final (i, tip) in cursors.indexed) {
      at(3.8 + i * 0.6, () {
        game.audio.play(Cue.lockWarning);
        wall.cursors.add((tip: tip, editor: Editor.everyone[i]));
      });
    }
    at(5.8, () {
      say('Somebody had shared the link.');
      game.audio.play(Cue.lockClosed);
      _interrupt(presenter, 'shared_deck', Palette.sharedDeck);
    });
  }

  /// After Shared Deck: the slides move on by themselves.
  void _autoAdvanceArrives() {
    final presenter = _onStage(x: kSlideWidth / 2);
    final wall = _Projection(3);
    at(0, () => add(wall));
    at(2.2, () => say('“As you can see on this slide…”'));
    for (final (i, start) in [3.6, 4.4, 5.0].indexed) {
      at(start, () {
        game.audio.play(Cue.advanceSlide);
        wall.slide = 4 + i;
      });
    }
    at(5.6, () {
      say('Nobody had touched the clicker.');
      game.audio.play(Cue.advanceWarning);
      _interrupt(presenter, 'auto_advance', Palette.autoAdvance);
    });
  }

  /// After Auto-Advance: the audience gets to read along.
  void _presenterViewArrives() {
    final presenter = _onStage(x: kSlideWidth / 2);
    final wall = _Projection(9);
    at(0, () => add(wall));
    at(2.2, () => say('“Sales have never been better.”'));
    at(4, () {
      game.audio.play(Cue.displaysSwapped);
      wall.notes = const [
        'NOTES (private)',
        'Smile here.',
        'Do not mention sales.',
        'If asked: cough.',
      ];
    });
    at(5.6, () {
      say('Everybody could read the notes.');
      _interrupt(presenter, 'presenter_view', Palette.presenterView);
    });
  }

  /// After Presenter View: one number to point out, and a dot that has ideas
  /// of its own.
  void _laserPointerArrives() {
    final presenter = _onStage(x: kSlideWidth / 2);
    final wall = _Projection(10);
    at(0, () => add(wall));
    at(2.2, () => say('Just one number to point out…'));
    at(3.6, () {
      game.audio.play(Cue.laserLocked);
      wall.pointAt(const Offset(150, 96));
    });
    at(5.6, () {
      say('Nobody looked at anything else again.');
      game.audio.play(Cue.laserDrawing);
      _interrupt(presenter, 'laser_pointer', Palette.laserPointer);
    });
  }

  /// After Laser Pointer: the last slide, in a font that stayed at home.
  void _missingFontArrives() {
    final presenter = _onStage(x: kSlideWidth / 2);
    final wall = _Projection(12)..words = 'THANK YOU';
    at(0, () => add(wall));
    at(2.2, () => say('Only the last slide left. Two words.'));
    at(4, () {
      game.audio.play(Cue.fontMissing);
      wall.isFontMissing = true;
    });
    at(5.6, () {
      say('The font had stayed at home.');
      game.audio.play(Cue.fontReplaced);
      _interrupt(presenter, 'missing_font', Palette.missingFont);
    });
  }

  /// After Missing Font: the rest of the talk, and the applause.
  void _theEnd() {
    final presenter = _onStage(x: kSlideWidth / 2);
    at(2.4, () => say('The presenter does the rest by heart.'));
    at(4.8, () {
      say('And the slides, for once, behave.');
      presenter.cheering = true;
      game.audio.play(Cue.applause);
    });
  }
}

/// The star an editor puts beside anything animated.
class _Star extends PositionComponent {
  _Star({required super.position})
    : super(size: Vector2.all(56), anchor: Anchor.center);

  final Paint _paint = Paint()..color = Palette.emphasisStar;

  @override
  void render(Canvas canvas) => canvas.drawPath(
    starPath(Offset(width / 2, height / 2), width / 2),
    _paint,
  );
}

/// A box the presenter keeps trying to nudge.
class _Box extends PositionComponent {
  _Box({required super.position})
    : super(size: Vector2(220, 130), anchor: Anchor.center);

  final Paint _fill = Paint()..color = Palette.brandLight;
  final Paint _edge = Paint()
    ..color = Palette.brandDark
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4;

  @override
  void render(Canvas canvas) {
    final box = RRect.fromRectAndRadius(
      size.toRect(),
      const Radius.circular(10),
    );
    canvas
      ..drawRRect(box, _fill)
      ..drawRRect(box, _edge);
  }
}

/// The grid Snap to Grid had been snapping to all along.
class _GridOverlay extends PositionComponent {
  _GridOverlay()
    : super(
        position: Vector2(0, kContentTop),
        size: Vector2(kSlideWidth, kContentBottom - kContentTop),
      );

  final Paint _line = Paint()
    ..color = const Color(0x55D14FA8)
    ..strokeWidth = 1.5;

  @override
  void render(Canvas canvas) {
    const spacing = 40.0;
    for (var x = 0.0; x <= width; x += spacing) {
      canvas.drawLine(Offset(x, 0), Offset(x, height), _line);
    }
    for (var y = 0.0; y <= height; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(width, y), _line);
    }
  }
}

/// The slide on the wall behind the presenter, numbered, so the audience can
/// tell when it changes.
class _Projection extends PositionComponent {
  _Projection(this.slide)
    : super(
        position: Vector2(kSlideWidth / 2, 168),
        size: Vector2(300, 169),
        anchor: Anchor.center,
        priority: 5,
      );

  int slide;

  /// Who else is in the file, and what each is pointing at.
  final List<({Offset tip, Editor editor})> cursors = [];

  /// Speaker notes shown in place of the slide, once it is the wrong screen.
  List<String> notes = const [];

  /// The one thing on the slide, when it is the last one, and whether it is
  /// drawn as empty boxes.
  String words = '';
  bool isFontMissing = false;

  final Paint _box = Paint()
    ..color = Palette.ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3;

  void _paintWords(Canvas canvas) {
    const pitch = 28.0;
    final left = (width - words.length * pitch) / 2;
    for (var i = 0; i < words.length; i++) {
      final middle = Offset(left + (i + 0.5) * pitch, height / 2);
      if (words[i] == ' ') {
        continue;
      }
      if (isFontMissing) {
        canvas.drawRect(
          Rect.fromCenter(center: middle, width: 18, height: 28),
          _box,
        );
      } else {
        SlideText.glyph.render(
          canvas,
          words[i],
          Vector2(middle.dx, middle.dy),
          anchor: Anchor.center,
        );
      }
    }
  }

  /// What a laser pointer is circling, and for how long it has.
  Offset? _pointedAt;
  double _pointedFor = 0;

  void pointAt(Offset target) => _pointedAt = target;

  @override
  void update(double dt) {
    super.update(dt);
    if (_pointedAt != null) {
      _pointedFor += dt;
    }
  }

  final Paint _laser = Paint()..color = Palette.laser;
  final Paint _laserTrail = Paint()
    ..color = Palette.laser.withValues(alpha: 0.5)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3;

  /// Round and round the number, leaving its loop behind.
  void _paintLaser(Canvas canvas, Offset target) {
    final turned = _pointedFor * 4;
    final loop = Rect.fromCenter(center: target, width: 230, height: 62);
    canvas
      ..drawArc(loop, 0, math.min(turned, 2 * math.pi), false, _laserTrail)
      ..drawCircle(
        target +
            Offset(
              math.cos(turned) * loop.width / 2,
              math.sin(turned) * loop.height / 2,
            ),
        6,
        _laser,
      );
  }

  final Paint _surface = Paint()..color = Palette.slide;
  final Paint _title = Paint()..color = Palette.brand;
  final Paint _line = Paint()..color = Palette.placeholderStroke;

  @override
  void render(Canvas canvas) {
    if (words.isNotEmpty) {
      canvas.drawRect(size.toRect(), _surface);
      _paintWords(canvas);
      return;
    }
    if (notes.isNotEmpty) {
      canvas.drawRect(size.toRect(), _surface);
      for (final (i, line) in notes.indexed) {
        (i == 0 ? SlideText.timing : SlideText.dialogText).render(
          canvas,
          line,
          Vector2(22, 32.0 + i * 34),
          anchor: Anchor.centerLeft,
        );
      }
      return;
    }
    canvas
      ..drawRect(size.toRect(), _surface)
      ..drawRect(Rect.fromLTWH(22, 24, 120.0 + slide % 3 * 40, 16), _title);
    for (var i = 0; i < 3; i++) {
      canvas.drawRect(
        Rect.fromLTWH(22, 68.0 + i * 24, 200 - (i + slide) % 3 * 36, 9),
        _line,
      );
    }
    SlideText.thumbnailNumber.render(
      canvas,
      '$slide',
      Vector2(width - 14, height - 18),
      anchor: Anchor.centerRight,
    );
    for (final (:tip, :editor) in cursors) {
      paintEditorCursor(canvas, tip, editor);
    }
    if (_pointedAt case final target?) {
      _paintLaser(canvas, target);
    }
  }
}

/// A stage in the dark: a spotlight, and the audience's heads.
class _Stage extends PositionComponent {
  /// Above the blackout, under the caption.
  _Stage() : super(size: slideSize, priority: 5);

  final Paint _audience = Paint()..color = const Color(0xFF1E2638);

  @override
  void render(Canvas canvas) {
    final light = Offset(kSlideWidth / 2, 430);
    canvas.drawCircle(
      light,
      260,
      Paint()
        ..shader = Gradient.radial(light, 260, const [
          Color(0x55F4B942),
          Color(0x00F4B942),
        ]),
    );
    final random = math.Random(4);
    for (var x = 40.0; x < kSlideWidth; x += 70) {
      final y = 700 + random.nextDouble() * 12;
      canvas
        ..drawCircle(Offset(x, y - 34), 22, _audience)
        ..drawOval(
          Rect.fromCenter(center: Offset(x, y), width: 70, height: 40),
          _audience,
        );
    }
  }
}
