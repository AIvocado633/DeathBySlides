/// Every sound effect in the game, and how often each may overlap itself.
///
/// The files live in `assets/audio/` and are synthesised by
/// `tool/make_sounds.py`; [length] is each file's duration, which is how the
/// game knows a voice has finished without asking the platform.
enum Cue {
  /// A bullet point leaving the presenter. The one cue a player can trigger
  /// several times a second, so it is the one most tightly capped.
  bulletPoint('click.wav', length: 0.05, maxVoices: 3),

  /// A story caption typing itself out: a soft key, every few letters.
  keyClick('key_click.wav', length: 0.035, maxVoices: 1),

  /// The presenter shrinking a size.
  playerHit('player_hit.wav', length: 0.22),

  /// The presenter spinning out: something deflating.
  playerLost('player_lost.wav', length: 1.1, maxVoices: 1),

  shrinkToFitHit('shrink_to_fit_hit.wav', length: 0.1, maxVoices: 3),
  shrinkToFitDefeated('shrink_to_fit_defeated.wav', length: 0.7, maxVoices: 1),

  diagramHit('diagram_hit.wav', length: 0.12, maxVoices: 3),
  diagramShapeBroken('diagram_break.wav', length: 0.35),
  diagramReflow('diagram_reflow.wav', length: 0.4, maxVoices: 1),
  diagramDefeated('diagram_defeated.wav', length: 1, maxVoices: 1),

  /// A layout knocked on the Master Template.
  templateHit('template_hit.wav', length: 0.12, maxVoices: 3),

  /// A layout stripped off the master.
  templateLayoutOff('template_layout_off.wav', length: 0.45),

  /// "Applying theme…": the warning before the rules change.
  themeWarning('theme_warning.wav', length: 1.2, maxVoices: 1),

  /// The new theme landing on everything at once.
  themeApplied('theme_applied.wav', length: 0.8, maxVoices: 1),

  /// The Master Template closed for good.
  templateClosed('template_closed.wav', length: 1.1, maxVoices: 1),

  /// A Build Order tag knocked.
  buildTagHit('build_tag_hit.wav', length: 0.1, maxVoices: 3),

  /// A step deleted from the Build Order.
  buildStepDeleted('build_step_deleted.wav', length: 0.4),

  /// The Build Order reordering itself.
  buildReorder('build_reorder.wav', length: 0.6, maxVoices: 1),

  /// A build step starting: its attack is coming.
  buildStepStarted('build_step_started.wav', length: 0.3),

  /// The Build Order emptied at last.
  buildEmptied('build_emptied.wav', length: 1.2, maxVoices: 1),

  /// Alignment guides marked: a strike is coming along them.
  guideWarning('guide_warning.wav', length: 0.35, maxVoices: 1),

  /// Alignment guides striking.
  guideStrike('guide_strike.wav', length: 0.3, maxVoices: 1),

  /// Snap to Grid knocked.
  snapHit('snap_hit.wav', length: 0.1, maxVoices: 3),

  /// The grid getting finer.
  gridFiner('grid_finer.wav', length: 0.5, maxVoices: 1),

  /// Snapping switched off for good.
  snapOff('snap_off.wav', length: 1, maxVoices: 1),

  /// The Legacy Format knocked: a clack through a cheap speaker.
  legacyHit('legacy_hit.wav', length: 0.12, maxVoices: 3),

  /// A phase converted: the file saved one format forward.
  formatUpgraded('format_upgraded.wav', length: 0.6, maxVoices: 1),

  /// The Compatibility Checker coming up over the arena.
  compatibilityChecker('compatibility_checker.wav', length: 0.7, maxVoices: 1),

  /// The deck converted at last.
  legacyConverted('legacy_converted.wav', length: 1.6, maxVoices: 1),

  /// Embedded Video knocked ten seconds ahead.
  videoHit('video_hit.wav', length: 0.12, maxVoices: 3),

  /// The video stalling: everything in the air stops.
  videoBuffering('video_buffering.wav', length: 0.7, maxVoices: 1),

  /// An ad break: a jingle nobody asked for.
  videoAd('video_ad.wav', length: 0.8, maxVoices: 1),

  /// The ad skipped at last.
  videoAdSkipped('video_ad_skipped.wav', length: 0.35, maxVoices: 1),

  /// The video played to its end.
  videoEnded('video_ended.wav', length: 1.3, maxVoices: 1),

  /// Shared Deck knocked: the original, this time.
  sharedHit('shared_hit.wav', length: 0.12, maxVoices: 3),

  /// The wrong file hit: a copy bursting into comments.
  copyBurst('copy_burst.wav', length: 0.4),

  /// The files syncing.
  deckSync('deck_sync.wav', length: 0.9, maxVoices: 1),

  /// Somebody selecting part of the floor.
  lockWarning('lock_warning.wav', length: 0.4, maxVoices: 1),

  /// And locking it.
  lockClosed('lock_closed.wav', length: 0.3, maxVoices: 1),

  /// One person fewer in the file.
  editorLeft('editor_left.wav', length: 0.4, maxVoices: 1),

  /// Sharing switched off for good.
  sharingStopped('sharing_stopped.wav', length: 1.3, maxVoices: 1),

  /// Auto-Advance knocked: a tap on a stopwatch.
  advanceHit('advance_hit.wav', length: 0.1, maxVoices: 3),

  /// A transition announced: it is ticking.
  advanceWarning('advance_warning.wav', length: 1.2, maxVoices: 1),

  /// The next slide landing.
  advanceSlide('advance_slide.wav', length: 0.45, maxVoices: 1),

  /// The deck stopped for good.
  advanceStopped('advance_stopped.wav', length: 1.5, maxVoices: 1),

  /// Presenter View knocked.
  presenterHit('presenter_hit.wav', length: 0.12, maxVoices: 3),

  /// One speaker note fewer.
  noteLost('note_lost.wav', length: 0.35, maxVoices: 1),

  /// The notes about to scroll.
  notesWarning('notes_warning.wav', length: 0.6, maxVoices: 1),

  /// The displays about to swap.
  swapWarning('swap_warning.wav', length: 0.9, maxVoices: 1),

  /// The displays swapped.
  displaysSwapped('displays_swapped.wav', length: 0.5, maxVoices: 1),

  /// Presenter View closed for good.
  presenterClosed('presenter_closed.wav', length: 1.5, maxVoices: 1),

  /// Laser Pointer knocked.
  pointerHit('pointer_hit.wav', length: 0.12, maxVoices: 3),

  /// Ten percent of its battery gone.
  batteryDrained('battery_drained.wav', length: 0.35, maxVoices: 1),

  /// The dot stopped, and the beam is coming.
  laserLocked('laser_locked.wav', length: 0.5, maxVoices: 1),

  /// The dot started to circle or underline something.
  laserDrawing('laser_drawing.wav', length: 0.9, maxVoices: 1),

  /// What it drew, burning.
  laserBurn('laser_burn.wav', length: 0.4, maxVoices: 1),

  /// Laser Pointer out of battery.
  pointerFlat('pointer_flat.wav', length: 1.5, maxVoices: 1),

  /// Missing Font knocked.
  fontHit('font_hit.wav', length: 0.12, maxVoices: 3),

  /// One glyph fewer.
  glyphLost('glyph_lost.wav', length: 0.35, maxVoices: 1),

  /// A line of text being typed.
  lineTyped('line_typed.wav', length: 1, maxVoices: 1),

  /// The line's font turned out to be missing.
  fontMissing('font_missing.wav', length: 0.6, maxVoices: 1),

  /// Another font found, and the line set in it.
  fontReplaced('font_replaced.wav', length: 0.4, maxVoices: 1),

  /// A letter shot out of a line.
  letterBroken('letter_broken.wav', length: 0.18, maxVoices: 3),

  /// A shot stopped by an empty box.
  boxBlocked('box_blocked.wav', length: 0.14, maxVoices: 2),

  /// Missing Font embedded for good.
  fontEmbedded('font_embedded.wav', length: 1.6, maxVoices: 1),

  /// A page's fly-in entrances. Several things fly in at once, so it plays
  /// once per page rather than once per thing.
  whoosh('whoosh.wav', length: 0.42, maxVoices: 1),

  /// Into a fight.
  drumRoll('drum_roll.wav', length: 2.2, maxVoices: 1),

  /// A slide won.
  applause('applause.wav', length: 2.6, maxVoices: 1);

  const Cue(this.file, {required this.length, this.maxVoices = 2});

  /// The file under `assets/audio/`.
  final String file;

  /// How long the file plays, in seconds.
  final double length;

  /// How many copies may sound at once. One more is dropped rather than
  /// piled on, so a stream of shots stays a rhythm rather than a roar.
  final int maxVoices;
}

/// The music loops.
enum Track {
  /// Hold music for the menus, the way a template sounds while you wait.
  menu('menu_loop.wav'),

  /// The same template, at a deadline.
  fight('fight_loop.wav');

  const Track(this.file);

  final String file;
}
