import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/puzzle_models.dart';

/// Psychoacoustic audio and tactile haptic feedback engine for Dots.
///
/// Uses a rotating pool of lightweight [AudioPlayer] instances so rapid grid
/// dragging produces natural overlapping wooden marimba/kalimba decays without
/// cutting off previous notes or overlapping concurrent `play()` calls on the
/// same voice. A dedicated celebration voice preserves the full 1.45s Cmaj9
/// victory arpeggio.
///
/// Setting [enableAudio] to `false` cleanly skips all `audioplayers` platform
/// calls for deterministic headless widget tests. Every audio and haptic call
/// is wrapped in safe `try/catch` guards so Web autoplay policies, simulators,
/// and test bindings never crash.
class SoundEngine {
  /// Default number of polyphonic SFX voices in the rotating pool.
  static const int defaultPoolSize = 6;

  /// Number of ascending pentatonic step assets (`step_0.wav` .. `step_7.wav`).
  static const int stepSoundCount = 8;

  /// Number of ascending checkpoint chime assets (`node_hit_1.wav` .. `node_hit_10.wav`).
  static const int nodeHitSoundCount = 10;

  static const String undoAssetPath = 'audio/undo.wav';
  static const String bumpAssetPath = 'audio/bump.wav';
  static const String hintAssetPath = 'audio/hint.wav';
  static const String winAssetPath = 'audio/win.wav';

  static const Duration _stepAudioMinInterval = Duration(milliseconds: 28);
  static const Duration _stepHapticMinInterval = Duration(milliseconds: 35);
  static const Duration _bumpAudioMinInterval = Duration(milliseconds: 120);
  static const Duration _bumpHapticMinInterval = Duration(milliseconds: 180);

  bool _soundEnabled;
  bool _hapticsEnabled;
  final bool _enableAudio;
  final int _poolSize;

  final List<_PoolVoice> _sfxPool = <_PoolVoice>[];
  final List<Timer> _pendingTimers = <Timer>[];
  _PoolVoice? _celebrationVoice;
  int _nextPoolIndex = 0;

  Future<void>? _audioContextFuture;
  bool _audioContextConfigured = false;
  int _playbackGeneration = 0;
  bool _disposed = false;

  DateTime? _lastStepAudioAt;
  DateTime? _lastStepHapticAt;
  DateTime? _lastBumpAudioAt;
  DateTime? _lastBumpHapticAt;

  /// Creates a [SoundEngine] with configurable [soundEnabled], [hapticsEnabled],
  /// and [enableAudio] (set `false` in headless widget tests to skip platform
  /// `audioplayers` calls cleanly).
  SoundEngine({
    bool soundEnabled = true,
    bool hapticsEnabled = true,
    bool enableAudio = true,
    int poolSize = defaultPoolSize,
  })  : _soundEnabled = soundEnabled,
        _hapticsEnabled = hapticsEnabled,
        _enableAudio = enableAudio,
        _poolSize = poolSize < 1 ? 1 : poolSize;

  /// Whether synthesized sound effects are enabled.
  bool get soundEnabled => _soundEnabled;

  /// Toggles synthesized sound effects on or off.
  ///
  /// Muting immediately invalidates in-flight audio dispatches and stops any
  /// active voices (such as a ringing victory chord).
  set soundEnabled(bool value) {
    if (_soundEnabled == value) {
      return;
    }
    _soundEnabled = value;
    if (!value) {
      _playbackGeneration++;
      _stopAllActiveVoices();
    }
  }

  /// Whether tactile haptic feedback is enabled.
  bool get hapticsEnabled => _hapticsEnabled;

  /// Toggles tactile haptic feedback on or off, cancelling any scheduled win
  /// haptic flourish timers when disabled.
  set hapticsEnabled(bool value) {
    if (_hapticsEnabled == value) {
      return;
    }
    _hapticsEnabled = value;
    if (!value) {
      _cancelPendingTimers();
    }
  }

  /// Whether platform `audioplayers` playback is active on this instance.
  bool get enableAudio => _enableAudio;

  /// Whether [dispose] has been called on this engine.
  bool get isDisposed => _disposed;

  /// Maps a board path length onto the 0..7 C5 pentatonic step index.
  ///
  /// A fresh board starts anchored at checkpoint `1` (`pathLength == 1`), so
  /// the first `stepForward` (`pathLength == 2`) maps cleanly to `0` (C5).
  static int stepIndexForPathLength(int pathLength) {
    if (pathLength <= 2) {
      return 0;
    }
    return (pathLength - 2) % stepSoundCount;
  }

  /// Clamps a checkpoint number into the valid 1..10 chime range.
  static int nodeIndexForNumber(int number) {
    if (number < 1) {
      return 1;
    }
    if (number > nodeHitSoundCount) {
      return nodeHitSoundCount;
    }
    return number;
  }

  /// Relative asset path (resolved under `assets/` by `audioplayers`) for a step tap.
  static String stepAssetPath(int pathLength) {
    return 'audio/step_${stepIndexForPathLength(pathLength)}.wav';
  }

  /// Relative asset path (resolved under `assets/` by `audioplayers`) for a checkpoint hit.
  static String nodeHitAssetPath(int number) {
    return 'audio/node_hit_${nodeIndexForNumber(number)}.wav';
  }

  bool get _canUsePlatformAudio =>
      !_disposed && _enableAudio && _soundEnabled && _hasFlutterBinding();

  bool _isPlaybackGenerationActive(int generation) =>
      _canUsePlatformAudio && _playbackGeneration == generation;

  bool get _useLowLatencyMode {
    if (kIsWeb) {
      return false;
    }
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  /// Initializes the ambient mobile audio session so SFX mix gently with
  /// background music and respect the iOS hardware silent switch.
  ///
  /// Safe to call multiple times, on Web, or in headless tests.
  Future<void> init() async {
    if (_disposed || !_enableAudio || !_hasFlutterBinding()) {
      return;
    }
    await _ensureAudioContext();
  }

  /// Routes a [MoveEvent] emitted by `GameController.events` to its paired
  /// psychoacoustic sound effect and haptic pattern.
  void handleMoveEvent(MoveEvent event) {
    if (_disposed) {
      return;
    }
    switch (event.type) {
      case MoveEventType.stepForward:
        unawaited(playStep(event.pathLength));
      case MoveEventType.checkpointHit:
        unawaited(playNodeHit(event.checkpointNumber ?? 1));
      case MoveEventType.stepBack:
        unawaited(playUndo());
      case MoveEventType.wrongOrder:
      case MoveEventType.blocked:
      case MoveEventType.reachedEndIncomplete:
        unawaited(playBump());
      case MoveEventType.hintApplied:
        unawaited(playHint());
      case MoveEventType.levelWon:
        unawaited(playWin());
      case MoveEventType.reset:
        unawaited(playUndo());
      case MoveEventType.levelLoaded:
        break;
    }
  }

  /// Plays a warm wooden marimba/kalimba step tap ascending along the C5
  /// pentatonic scale, paired with a throttled `selectionClick` haptic.
  Future<void> playStep(int pathLength) async {
    if (_disposed) {
      return;
    }
    final DateTime now = DateTime.now();

    final bool shouldHaptic = _lastStepHapticAt == null ||
        now.difference(_lastStepHapticAt!) >= _stepHapticMinInterval;
    if (shouldHaptic) {
      _lastStepHapticAt = now;
      _triggerHaptic(_HapticKind.selection);
    }

    final bool shouldAudio = _lastStepAudioAt == null ||
        now.difference(_lastStepAudioAt!) >= _stepAudioMinInterval;
    if (shouldAudio && _canUsePlatformAudio) {
      _lastStepAudioAt = now;
      await _playOnPool(
        stepAssetPath(pathLength),
        volume: 0.78,
      );
    }
  }

  /// Plays a resonant glass-marimba harmonic chime for reaching numbered
  /// checkpoint [number] (1..10), paired with a tactile impact haptic.
  Future<void> playNodeHit(int number) async {
    if (_disposed) {
      return;
    }
    final int clamped = nodeIndexForNumber(number);
    _triggerHaptic(
      clamped >= 5 ? _HapticKind.medium : _HapticKind.light,
    );
    if (_canUsePlatformAudio) {
      await _playOnPool(
        nodeHitAssetPath(clamped),
        volume: 0.90,
      );
    }
  }

  /// Plays a gentle descending wooden double-tick (`G4 -> E4`) and a light
  /// `selectionClick` haptic when stepping back, undoing, or resetting.
  Future<void> playUndo() async {
    if (_disposed) {
      return;
    }
    _triggerHaptic(_HapticKind.selection);
    if (_canUsePlatformAudio) {
      await _playOnPool(
        undoAssetPath,
        volume: 0.74,
      );
    }
  }

  /// Plays an ultra-soft muffled wooden thud (~150Hz) with a debounced
  /// `lightImpact` haptic for blocked, incomplete-end, or wrong-order moves.
  Future<void> playBump() async {
    if (_disposed) {
      return;
    }
    final DateTime now = DateTime.now();

    final bool shouldHaptic = _lastBumpHapticAt == null ||
        now.difference(_lastBumpHapticAt!) >= _bumpHapticMinInterval;
    if (shouldHaptic) {
      _lastBumpHapticAt = now;
      _triggerHaptic(_HapticKind.light);
    }

    final bool shouldAudio = _lastBumpAudioAt == null ||
        now.difference(_lastBumpAudioAt!) >= _bumpAudioMinInterval;
    if (shouldAudio && _canUsePlatformAudio) {
      _lastBumpAudioAt = now;
      await _playOnPool(
        bumpAssetPath,
        volume: 0.70,
      );
    }
  }

  /// Plays a shimmering celesta/harp fifth bloom (`E5 -> B5`) with a tactile
  /// `mediumImpact` haptic when illuminating a hint.
  Future<void> playHint() async {
    if (_disposed) {
      return;
    }
    _triggerHaptic(_HapticKind.medium);
    if (_canUsePlatformAudio) {
      await _playOnPool(
        hintAssetPath,
        volume: 0.84,
      );
    }
  }

  /// Plays the celebratory Cmaj9 chord arpeggio on a dedicated player (never
  /// clipped by subsequent taps), paired with a cascading 3-beat haptic flourish.
  Future<void> playWin() async {
    if (_disposed) {
      return;
    }
    if (_hapticsEnabled) {
      _playWinHapticFlourish();
    }
    if (_canUsePlatformAudio) {
      await _playCelebration(
        winAssetPath,
        volume: 0.95,
      );
    }
  }

  /// Cancels any scheduled haptic timers and safely releases all pooled and
  /// dedicated [AudioPlayer] resources.
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _playbackGeneration++;
    _cancelPendingTimers();

    final List<_PoolVoice> voicesToDispose = <_PoolVoice>[
      ..._sfxPool,
      if (_celebrationVoice != null) _celebrationVoice!,
    ];
    _sfxPool.clear();
    _celebrationVoice = null;

    for (final _PoolVoice voice in voicesToDispose) {
      voice.generation++;
    }
    for (final _PoolVoice voice in voicesToDispose) {
      try {
        await voice.serialChain;
      } on Object {
        // Ignore in-flight errors before disposing native resources.
      }
      try {
        await voice.player.stop();
      } on Object {
        // Ignore platform errors during shutdown or headless test teardown.
      }
      try {
        await voice.player.dispose();
      } on Object {
        // Ignore platform errors during shutdown or headless test teardown.
      }
    }
  }

  bool _hasFlutterBinding() {
    try {
      ServicesBinding.instance;
      return true;
    } on Object {
      return false;
    }
  }

  Future<void> _ensureAudioContext() {
    if (_audioContextConfigured ||
        !_enableAudio ||
        kIsWeb ||
        !_hasFlutterBinding()) {
      return Future<void>.value();
    }
    final Future<void>? inFlight = _audioContextFuture;
    if (inFlight != null) {
      return inFlight;
    }
    final Future<void> future = _configureAudioContext();
    _audioContextFuture = future;
    return future;
  }

  Future<void> _configureAudioContext() async {
    try {
      final AudioContext context = AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn: false,
          stayAwake: false,
          contentType: AndroidContentType.sonification,
          usageType: AndroidUsageType.game,
          audioFocus: AndroidAudioFocus.none,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.ambient,
        ),
      );
      await AudioPlayer.global.setAudioContext(context);
      _audioContextConfigured = true;
    } on Object {
      // Leave _audioContextConfigured false so a future call can retry safely.
    } finally {
      _audioContextFuture = null;
    }
  }

  AudioPlayer _createPlayer() {
    final AudioPlayer player = AudioPlayer();
    // Disable per-frame FramePositionUpdater polling (crucial on Android
    // SoundPool low-latency voices, which do not emit completion callbacks).
    player.positionUpdater = null;
    return player;
  }

  _PoolVoice? _acquirePoolVoice() {
    if (_disposed || !_enableAudio || !_hasFlutterBinding()) {
      return null;
    }
    try {
      if (_sfxPool.length < _poolSize) {
        final _PoolVoice voice = _PoolVoice(_createPlayer());
        _sfxPool.add(voice);
        _nextPoolIndex = _sfxPool.length % _poolSize;
        return voice;
      }

      // Prefer an idle voice first so rapid bursts never contend on a busy one.
      final int count = _sfxPool.length;
      for (int offset = 0; offset < count; offset++) {
        final int idx = (_nextPoolIndex + offset) % count;
        final _PoolVoice candidate = _sfxPool[idx];
        if (!candidate.inFlight) {
          _nextPoolIndex = (idx + 1) % count;
          return candidate;
        }
      }

      // All voices are mid-dispatch; pick the next rotating slot and let
      // _dispatchToVoice serialize safely via its per-voice queue.
      final int fallbackIdx = _nextPoolIndex % count;
      _nextPoolIndex = (fallbackIdx + 1) % count;
      return _sfxPool[fallbackIdx];
    } on Object {
      return null;
    }
  }

  _PoolVoice? _acquireCelebrationVoice() {
    if (_disposed || !_enableAudio || !_hasFlutterBinding()) {
      return null;
    }
    try {
      _celebrationVoice ??= _PoolVoice(_createPlayer());
      return _celebrationVoice;
    } on Object {
      return null;
    }
  }

  Future<void> _playOnPool(
    String assetPath, {
    required double volume,
  }) async {
    if (!_canUsePlatformAudio) {
      return;
    }
    final int generation = _playbackGeneration;
    try {
      await _ensureAudioContext();
      if (!_isPlaybackGenerationActive(generation)) {
        return;
      }
      final _PoolVoice? voice = _acquirePoolVoice();
      if (voice == null) {
        return;
      }
      final PlayerMode mode =
          _useLowLatencyMode ? PlayerMode.lowLatency : PlayerMode.mediaPlayer;

      await _dispatchToVoice(
        voice,
        assetPath,
        volume: volume,
        mode: mode,
        playbackGeneration: generation,
      );
    } on Object {
      // Gracefully absorb browser autoplay blocks, missing plugins, or busy codecs.
    }
  }

  Future<void> _playCelebration(
    String assetPath, {
    required double volume,
  }) async {
    if (!_canUsePlatformAudio) {
      return;
    }
    final int generation = _playbackGeneration;
    try {
      await _ensureAudioContext();
      if (!_isPlaybackGenerationActive(generation)) {
        return;
      }
      final _PoolVoice? voice = _acquireCelebrationVoice();
      if (voice == null) {
        return;
      }
      await _dispatchToVoice(
        voice,
        assetPath,
        volume: volume,
        mode: PlayerMode.mediaPlayer,
        playbackGeneration: generation,
      );
    } on Object {
      // Gracefully absorb platform or browser autoplay exceptions.
    }
  }

  Future<void> _dispatchToVoice(
    _PoolVoice voice,
    String assetPath, {
    required double volume,
    required PlayerMode mode,
    required int playbackGeneration,
  }) {
    final int voiceTicket = ++voice.generation;
    final Future<void> nextOp = voice.serialChain.then((_) async {
      if (voice.generation != voiceTicket ||
          !_isPlaybackGenerationActive(playbackGeneration)) {
        return;
      }
      voice.inFlight = true;
      try {
        // Always stop previously played voices — including Android SoundPool
        // low-latency players, which keep `playing == true` without a
        // completion callback and would otherwise stay silent on reuse.
        if (voice.hasPlayed) {
          try {
            await voice.player.stop();
            voice.hasPlayed = false;
          } on Object {
            // Ignore stop errors on fresh or already-idle players.
          }
        }
        if (voice.generation != voiceTicket ||
            !_isPlaybackGenerationActive(playbackGeneration)) {
          return;
        }
        voice.hasPlayed = true;
        await voice.player.play(
          AssetSource(assetPath, mimeType: 'audio/wav'),
          volume: volume,
          mode: mode,
        );
        if (!_isPlaybackGenerationActive(playbackGeneration)) {
          try {
            await voice.player.stop();
            voice.hasPlayed = false;
          } on Object {
            // Ignore stop errors during mute or teardown.
          }
        }
      } on Object {
        // Gracefully absorb browser autoplay blocks, missing plugins, or codecs.
      } finally {
        voice.inFlight = false;
      }
    });
    voice.serialChain = nextOp.catchError((Object _) {});
    return nextOp;
  }

  void _stopAllActiveVoices() {
    if (!_enableAudio || !_hasFlutterBinding()) {
      return;
    }
    final List<_PoolVoice> voices = <_PoolVoice>[
      ..._sfxPool,
      if (_celebrationVoice != null) _celebrationVoice!,
    ];
    for (final _PoolVoice voice in voices) {
      voice.generation++;
      final Future<void> stopOp = voice.serialChain.then((_) async {
        if (!voice.hasPlayed) {
          return;
        }
        try {
          await voice.player.stop();
          voice.hasPlayed = false;
        } on Object {
          // Ignore stop errors on idle or already-disposed players.
        }
      });
      voice.serialChain = stopOp.catchError((Object _) {});
    }
  }

  void _triggerHaptic(_HapticKind kind) {
    if (_disposed || !_hapticsEnabled || kIsWeb || !_hasFlutterBinding()) {
      return;
    }
    unawaited(_invokeHaptic(kind));
  }

  Future<void> _invokeHaptic(_HapticKind kind) async {
    if (_disposed || !_hapticsEnabled) {
      return;
    }
    try {
      switch (kind) {
        case _HapticKind.selection:
          await HapticFeedback.selectionClick();
        case _HapticKind.light:
          await HapticFeedback.lightImpact();
        case _HapticKind.medium:
          await HapticFeedback.mediumImpact();
        case _HapticKind.heavy:
          await HapticFeedback.heavyImpact();
      }
    } on Object {
      // Ignore haptic failures on simulators, desktop, or headless environments.
    }
  }

  void _playWinHapticFlourish() {
    if (_disposed || !_hapticsEnabled || kIsWeb || !_hasFlutterBinding()) {
      return;
    }
    unawaited(_invokeHaptic(_HapticKind.light));
    _scheduleTimer(const Duration(milliseconds: 90), () {
      if (_hapticsEnabled) {
        unawaited(_invokeHaptic(_HapticKind.medium));
      }
    });
    _scheduleTimer(const Duration(milliseconds: 200), () {
      if (_hapticsEnabled) {
        unawaited(_invokeHaptic(_HapticKind.heavy));
      }
    });
  }

  void _scheduleTimer(Duration delay, VoidCallback callback) {
    if (_disposed) {
      return;
    }
    late final Timer timer;
    timer = Timer(delay, () {
      _pendingTimers.remove(timer);
      if (!_disposed) {
        callback();
      }
    });
    _pendingTimers.add(timer);
  }

  void _cancelPendingTimers() {
    for (final Timer timer in _pendingTimers) {
      timer.cancel();
    }
    _pendingTimers.clear();
  }
}

class _PoolVoice {
  _PoolVoice(this.player);

  final AudioPlayer player;
  bool inFlight = false;
  bool hasPlayed = false;
  int generation = 0;
  Future<void> serialChain = Future<void>.value();
}

enum _HapticKind {
  selection,
  light,
  medium,
  heavy,
}
