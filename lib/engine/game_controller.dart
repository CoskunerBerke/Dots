import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../levels/campaign_levels.dart';
import '../models/puzzle_models.dart';
import '../services/storage_service.dart';
import 'hint_engine.dart';
import 'level_generator.dart';

/// Core [ChangeNotifier] managing active Dots puzzle state, gesture handling,
/// undo history, smart hints, timer lifecycle, events, and persistence.
class GameController extends ChangeNotifier {
  GameController({
    StorageService? storage,
    List<PuzzleLevel>? campaignLevels,
    int initialCampaignIndex = 0,
    bool autoStartTimer = true,
    DateTime Function()? now,
  })  : _storage = storage ?? InMemoryStorageService(),
        _campaignLevels = List<PuzzleLevel>.unmodifiable(
          campaignLevels ?? CampaignLevels.all,
        ),
        _autoStartTimer = autoStartTimer,
        _now = now ?? _defaultNow {
    if (_campaignLevels.isEmpty) {
      throw ArgumentError('campaignLevels must not be empty');
    }
    final clampedIndex =
        initialCampaignIndex.clamp(0, _campaignLevels.length - 1);
    _campaignIndex = clampedIndex;
    _level = _campaignLevels[clampedIndex];
    _initializeBoardState(resetTimer: true, emitLoadedEvent: false);
  }

  static DateTime _defaultNow() => clock.now();

  final StorageService _storage;
  final List<PuzzleLevel> _campaignLevels;
  final bool _autoStartTimer;
  final DateTime Function() _now;

  final StreamController<MoveEvent> _eventController =
      StreamController<MoveEvent>.broadcast();

  late PuzzleLevel _level;
  GameMode _mode = GameMode.campaign;
  int _campaignIndex = 0;
  int _endlessIndex = 0;
  int? _preferredEndlessGridSize;

  List<GridCoord> _path = <GridCoord>[];
  final Set<GridCoord> _visitedCells = <GridCoord>{};
  final List<List<GridCoord>> _undoStack = <List<GridCoord>>[];

  int _highestVisitedCheckpoint = 1;
  bool _isCompleted = false;
  bool _reachedEndWithEmptyCells = false;
  HintSuggestion? _activeHint;
  int _hintsUsed = 0;

  Duration _accumulatedElapsed = Duration.zero;
  DateTime? _timerStartedAt;
  Timer? _timer;
  bool _isTimerPaused = false;

  bool _dragActive = false;
  bool _undoPushedInCurrentDrag = false;
  GridCoord? _dragLastCoord;

  int _eventSeq = 0;
  MoveEvent? _lastEvent;
  LevelProgress _progress = LevelProgress();
  bool _isDisposed = false;

  // Hydration & serialized save queue state.
  bool _hasHydrated = false;
  bool _loadAttempted = false;
  bool _hasFlushedToStorage = false;
  Future<void>? _activeLoadFuture;
  final Set<int> _preHydrationCompletedLevels = <int>{};
  final Map<int, int> _preHydrationBestTimes = <int, int>{};
  int _preHydrationEndlessDelta = 0;
  bool? _preHydrationSoundOverride;
  bool? _preHydrationHapticsOverride;

  bool _isSaving = false;
  bool _saveRequested = false;
  Completer<void>? _saveIdleCompleter;

  // --- Public Read-Only State ---

  PuzzleLevel get level => _level;
  GameMode get mode => _mode;
  int get campaignIndex => _campaignIndex;
  int get campaignLevelCount => _campaignLevels.length;
  List<PuzzleLevel> get campaignLevels => _campaignLevels;
  int get endlessIndex => _endlessIndex;

  List<GridCoord> get path => List<GridCoord>.unmodifiable(_path);
  Set<GridCoord> get visitedCells =>
      UnmodifiableSetView<GridCoord>(_visitedCells);
  GridCoord get head => _path.last;

  int get highestVisitedCheckpoint => _highestVisitedCheckpoint;
  int get nextExpectedCheckpoint => _highestVisitedCheckpoint < _level.maxNumber
      ? _highestVisitedCheckpoint + 1
      : _level.maxNumber;

  bool get isCompleted => _isCompleted;
  bool get reachedEndWithEmptyCells => _reachedEndWithEmptyCells;
  bool get canUndo => _undoStack.isNotEmpty && !_isCompleted;
  bool get canReset =>
      !_isCompleted && (_path.length > 1 || _activeHint != null);
  bool get hasNextCampaignLevel =>
      _mode == GameMode.campaign && _campaignIndex + 1 < _campaignLevels.length;

  int get elapsedSeconds => _currentElapsedDuration.inSeconds;
  bool get isTimerRunning =>
      _timerStartedAt != null && _timer != null && _timer!.isActive;
  int get hintsUsed => _hintsUsed;
  HintSuggestion? get activeHint => _activeHint;

  MoveEvent? get lastEvent => _lastEvent;
  Stream<MoveEvent> get events => _eventController.stream;

  LevelProgress get progress => _progress;
  bool get soundEnabled => _progress.soundEnabled;
  bool get hapticsEnabled => _progress.hapticsEnabled;

  double get fillProgress => _path.length / _level.totalCells;
  int get remainingCellsCount => _level.totalCells - _path.length;

  /// All board cells not yet covered by [path] (useful to pulse when
  /// [reachedEndWithEmptyCells] is true).
  Set<GridCoord> get unfilledCells {
    final result = <GridCoord>{};
    for (var r = 0; r < _level.rows; r++) {
      for (var c = 0; c < _level.cols; c++) {
        final coord = GridCoord(r, c);
        if (!_visitedCells.contains(coord)) {
          result.add(coord);
        }
      }
    }
    return result;
  }

  // --- Persistence & Settings ---

  /// Hydrates [progress] from [StorageService], merging any local wins or
  /// settings toggled before hydration completed so newer progress is never lost.
  Future<void> loadProgress() {
    if (_isDisposed) {
      return Future<void>.value();
    }
    if (_activeLoadFuture != null) {
      return _activeLoadFuture!;
    }

    final future = _performLoadProgress();
    _activeLoadFuture = future;
    return future.whenComplete(() {
      if (identical(_activeLoadFuture, future)) {
        _activeLoadFuture = null;
      }
    });
  }

  Future<void> _performLoadProgress() async {
    _loadAttempted = true;
    final LevelProgress loaded;
    try {
      loaded = await _storage.loadProgress();
    } catch (_) {
      // Leave _hasHydrated false so pending saves do not clobber unread disk data.
      return;
    }

    final hadPendingMutations = _preHydrationCompletedLevels.isNotEmpty ||
        _preHydrationBestTimes.isNotEmpty ||
        _preHydrationEndlessDelta > 0 ||
        _preHydrationSoundOverride != null ||
        _preHydrationHapticsOverride != null;

    final mergedCompleted = Set<int>.of(loaded.completedCampaignLevels)
      ..addAll(_preHydrationCompletedLevels);

    final mergedBestTimes = Map<int, int>.of(loaded.bestTimesSeconds);
    for (final entry in _preHydrationBestTimes.entries) {
      final existing = mergedBestTimes[entry.key];
      if (existing == null || entry.value < existing) {
        mergedBestTimes[entry.key] = entry.value;
      }
    }

    // If a pre-hydration win was never flushed to storage yet, add its delta;
    // if storage already had it flushed, keep the maximum without double-counting.
    final mergedEndless = _hasFlushedToStorage
        ? math.max(
            loaded.endlessCompletedCount,
            _progress.endlessCompletedCount,
          )
        : loaded.endlessCompletedCount + _preHydrationEndlessDelta;

    final mergedSound = _preHydrationSoundOverride ?? loaded.soundEnabled;
    final mergedHaptics = _preHydrationHapticsOverride ?? loaded.hapticsEnabled;

    _preHydrationCompletedLevels.clear();
    _preHydrationBestTimes.clear();
    _preHydrationEndlessDelta = 0;
    _preHydrationSoundOverride = null;
    _preHydrationHapticsOverride = null;
    _hasHydrated = true;

    _progress = LevelProgress(
      completedCampaignLevels: mergedCompleted,
      bestTimesSeconds: mergedBestTimes,
      endlessCompletedCount: mergedEndless,
      soundEnabled: mergedSound,
      hapticsEnabled: mergedHaptics,
    );
    _safeNotifyListeners();

    if (hadPendingMutations) {
      _scheduleSave();
    }
  }

  Future<void> setSoundEnabled(bool enabled) async {
    if (_isDisposed) return;
    if (_progress.soundEnabled == enabled &&
        (_hasHydrated || _preHydrationSoundOverride == enabled)) {
      return;
    }
    if (!_hasHydrated) {
      _preHydrationSoundOverride = enabled;
    }
    _progress = _progress.copyWith(soundEnabled: enabled);
    _safeNotifyListeners();
    await _scheduleSaveAndWait();
  }

  Future<void> setHapticsEnabled(bool enabled) async {
    if (_isDisposed) return;
    if (_progress.hapticsEnabled == enabled &&
        (_hasHydrated || _preHydrationHapticsOverride == enabled)) {
      return;
    }
    if (!_hasHydrated) {
      _preHydrationHapticsOverride = enabled;
    }
    _progress = _progress.copyWith(hapticsEnabled: enabled);
    _safeNotifyListeners();
    await _scheduleSaveAndWait();
  }

  // --- Level Lifecycle ---

  /// Loads a campaign level by 0-based [index].
  void loadCampaignLevel(int index) {
    if (_isDisposed) return;
    if (index < 0 || index >= _campaignLevels.length) {
      throw RangeError.index(index, _campaignLevels, 'index');
    }
    _mode = GameMode.campaign;
    _campaignIndex = index;
    _level = _campaignLevels[index];
    _initializeBoardState(resetTimer: true, emitLoadedEvent: true);
    _safeNotifyListeners();
  }

  /// Generates and starts a new Endless Mode puzzle.
  void startEndlessLevel({int? gridSize, int? seed}) {
    if (_isDisposed) return;
    _mode = GameMode.endless;
    _endlessIndex++;
    if (gridSize != null) {
      _preferredEndlessGridSize = gridSize;
    }
    _level = LevelGenerator.generateForEndlessIndex(
      _endlessIndex,
      gridSize: gridSize ?? _preferredEndlessGridSize,
      seed: seed,
    );
    _initializeBoardState(resetTimer: true, emitLoadedEvent: true);
    _safeNotifyListeners();
  }

  /// Advances to the next campaign level, or enters / continues Endless Mode
  /// after the final campaign level.
  void nextLevel() {
    if (_isDisposed) return;
    if (_mode == GameMode.campaign) {
      if (_campaignIndex + 1 < _campaignLevels.length) {
        loadCampaignLevel(_campaignIndex + 1);
      } else {
        startEndlessLevel();
      }
    } else {
      startEndlessLevel(gridSize: _preferredEndlessGridSize);
    }
  }

  /// Restarts the currently loaded level from scratch while preserving
  /// [mode], [campaignIndex], and [endlessIndex].
  void replayCurrentLevel() {
    if (_isDisposed) return;
    _initializeBoardState(resetTimer: true, emitLoadedEvent: true);
    _safeNotifyListeners();
  }

  void _initializeBoardState({
    required bool resetTimer,
    required bool emitLoadedEvent,
  }) {
    final start = _level.startCoord;
    _path = <GridCoord>[start];
    _visitedCells
      ..clear()
      ..add(start);
    _undoStack.clear();
    _highestVisitedCheckpoint = 1;
    _isCompleted = false;
    _reachedEndWithEmptyCells = false;
    _activeHint = null;
    _hintsUsed = 0;
    _dragActive = false;
    _undoPushedInCurrentDrag = false;
    _dragLastCoord = null;

    if (resetTimer) {
      _stopTimer();
      _accumulatedElapsed = Duration.zero;
      _isTimerPaused = false;
      if (_autoStartTimer) {
        _startTimer();
      }
    }

    if (emitLoadedEvent) {
      _emitEvent(
        MoveEventType.levelLoaded,
        coord: start,
        checkpointNumber: 1,
      );
    }
  }

  // --- Timer Lifecycle ---

  Duration get _currentElapsedDuration {
    if (_timerStartedAt == null) {
      return _accumulatedElapsed;
    }
    final delta = _now().difference(_timerStartedAt!);
    if (delta.isNegative) {
      return _accumulatedElapsed;
    }
    return _accumulatedElapsed + delta;
  }

  void pauseTimer() {
    if (_isDisposed) return;
    _isTimerPaused = true;
    _stopTimer();
    _safeNotifyListeners();
  }

  /// Clears a paused timer gate without starting the clock immediately,
  /// allowing the player's first gesture to start the timer when
  /// `autoStartTimer` is false.
  void clearTimerPause() {
    if (_isDisposed) return;
    _isTimerPaused = false;
  }

  void resumeTimer() {
    if (_isCompleted || _isDisposed) return;
    _isTimerPaused = false;
    _startTimer();
    _safeNotifyListeners();
  }

  void _startTimer() {
    if (_isDisposed || _isCompleted || _isTimerPaused) return;
    if (_timerStartedAt != null && _timer != null && _timer!.isActive) return;
    _timerStartedAt ??= _now();
    _scheduleNextSecondTick();
  }

  void _scheduleNextSecondTick() {
    _timer?.cancel();
    if (_isDisposed || _isCompleted || _isTimerPaused || _timerStartedAt == null) {
      _timer = null;
      return;
    }
    final elapsedMs = _currentElapsedDuration.inMilliseconds;
    final msUntilNextSecond = 1000 - (elapsedMs % 1000);
    _timer = Timer(Duration(milliseconds: msUntilNextSecond), () {
      if (_isDisposed || _isCompleted || _isTimerPaused) {
        _stopTimer();
        return;
      }
      _safeNotifyListeners();
      _scheduleNextSecondTick();
    });
  }

  void _stopTimer() {
    if (_timerStartedAt != null) {
      final delta = _now().difference(_timerStartedAt!);
      if (!delta.isNegative) {
        _accumulatedElapsed += delta;
      }
      _timerStartedAt = null;
    }
    _timer?.cancel();
    _timer = null;
  }

  // --- Drag & Tap Interactions ---

  /// Starts a drag gesture on [coord].
  ///
  /// - Touching the current path head (including checkpoint `1` at start)
  ///   anchors the drag cleanly without mutating the path.
  /// - Touching an earlier cell on the path rewinds directly to that cell and
  ///   continues dragging from there.
  /// - Touching an orthogonally adjacent cell to the current head immediately
  ///   anchors and advances into it.
  MoveOutcome beginDragAt(GridCoord coord) {
    if (_isDisposed || _isCompleted || !_level.isInBounds(coord)) {
      _finishCurrentStroke();
      return MoveOutcome.blocked;
    }

    _finishCurrentStroke();
    _ensureTimerStarted();
    _undoPushedInCurrentDrag = false;
    _dragLastCoord = coord;

    if (coord == _path.last) {
      _dragActive = true;
      return MoveOutcome.noop;
    }

    final existingIdx = _path.indexOf(coord);
    if (existingIdx != -1 && existingIdx < _path.length - 1) {
      _dragActive = true;
      return _rewindToIndex(existingIdx, isDrag: true);
    }

    if (_path.last.isOrthogonallyAdjacentTo(coord)) {
      _dragActive = true;
      return _attemptSingleForwardStep(coord, isDrag: true);
    }

    _dragActive = false;
    return MoveOutcome.blocked;
  }

  /// Continues an active drag gesture as the pointer enters [coord].
  ///
  /// Supports:
  /// - 1-step smooth backtracking onto `path[length - 2]`
  /// - Fast 2-step backtracking along the immediate tail without accidental
  ///   full-board wipes when brushing past earlier path segments
  /// - Fast corner-cutting assist across diagonals when a unique legal bridge exists
  /// - Fast straight-line 2-cell skip when the intermediate cell is uniquely legal
  MoveOutcome dragEnter(GridCoord coord) {
    if (_isDisposed || _isCompleted || !_level.isInBounds(coord)) {
      return MoveOutcome.blocked;
    }
    if (coord == _dragLastCoord) {
      return MoveOutcome.noop;
    }
    _dragLastCoord = coord;

    if (!_dragActive) {
      if (coord == _path.last) {
        _dragActive = true;
        _ensureTimerStarted();
        return MoveOutcome.noop;
      }
      if (_path.last.isOrthogonallyAdjacentTo(coord) &&
          !_visitedCells.contains(coord)) {
        _dragActive = true;
        _ensureTimerStarted();
        return _attemptSingleForwardStep(coord, isDrag: true);
      }
      return MoveOutcome.noop;
    }

    final currentHead = _path.last;
    if (coord == currentHead) {
      return MoveOutcome.noop;
    }

    // 1. One-step backtrack onto path[length - 2].
    if (_path.length >= 2 && coord == _path[_path.length - 2]) {
      return _rewindToIndex(_path.length - 2, isDrag: true);
    }

    // 2. Existing cell earlier in path: allow fast 2-step tail backtrack only;
    // prevent accidental full wipe when brushing an older parallel segment.
    if (_visitedCells.contains(coord)) {
      if (_path.length >= 3 && coord == _path[_path.length - 3]) {
        final isFastTwoStepBack = currentHead.isDiagonallyAdjacentTo(coord) ||
            _isStraightTwoCellsApart(currentHead, coord);
        if (isFastTwoStepBack) {
          return _rewindToIndex(_path.length - 3, isDrag: true);
        }
      }
      _emitEvent(MoveEventType.blocked, coord: coord);
      _safeNotifyListeners();
      return MoveOutcome.blocked;
    }

    // 3. Cannot extend forward after landing on final checkpoint early.
    if (_reachedEndWithEmptyCells) {
      _emitEvent(MoveEventType.blocked, coord: coord);
      _safeNotifyListeners();
      return MoveOutcome.blocked;
    }

    // 4. Direct orthogonal step.
    if (currentHead.isOrthogonallyAdjacentTo(coord)) {
      return _attemptSingleForwardStep(coord, isDrag: true);
    }

    // 5. Fast corner-cutting assist across diagonal (|dr| == 1 && |dc| == 1).
    if (currentHead.isDiagonallyAdjacentTo(coord)) {
      final b1 = GridCoord(currentHead.row, coord.col);
      final b2 = GridCoord(coord.row, currentHead.col);
      final b1Valid = _canTwoStepVia(b1, coord);
      final b2Valid = _canTwoStepVia(b2, coord);

      if (b1Valid != b2Valid) {
        final bridge = b1Valid ? b1 : b2;
        return _executeTwoStepForward(bridge, coord, isDrag: true);
      }

      // If neither bridge works because target is a wrong checkpoint, surface
      // wrongNumberOrder when a bridge is otherwise legal so the user gets guidance.
      final wrongOrderOutcome = _checkBridgesWrongOrder(<GridCoord>[b1, b2], coord);
      if (wrongOrderOutcome != null) {
        return wrongOrderOutcome;
      }

      _emitEvent(MoveEventType.blocked, coord: coord);
      _safeNotifyListeners();
      return MoveOutcome.blocked;
    }

    // 6. Fast straight-line 2-cell skip along a row or column.
    if (_isStraightTwoCellsApart(currentHead, coord)) {
      final mid = GridCoord(
        (currentHead.row + coord.row) ~/ 2,
        (currentHead.col + coord.col) ~/ 2,
      );
      if (_canTwoStepVia(mid, coord)) {
        return _executeTwoStepForward(mid, coord, isDrag: true);
      }
      final wrongOrderOutcome = _checkBridgesWrongOrder(<GridCoord>[mid], coord);
      if (wrongOrderOutcome != null) {
        return wrongOrderOutcome;
      }
    }

    _emitEvent(MoveEventType.blocked, coord: coord);
    _safeNotifyListeners();
    return MoveOutcome.blocked;
  }

  /// Finalizes the current drag stroke.
  void endDrag() {
    if (_isDisposed) return;
    _finishCurrentStroke(notifyOnCleanup: true);
  }

  /// Handles a single tap on [coord].
  ///
  /// - Tapping an earlier cell `path[i]` rewinds cleanly to `i`.
  /// - Tapping an unvisited cell adjacent to the current head advances by 1 cell.
  MoveOutcome tapCell(GridCoord coord) {
    if (_isDisposed || _isCompleted || !_level.isInBounds(coord)) {
      return MoveOutcome.blocked;
    }

    _finishCurrentStroke();
    _ensureTimerStarted();

    if (coord == _path.last) {
      return MoveOutcome.noop;
    }

    final existingIdx = _path.indexOf(coord);
    if (existingIdx != -1) {
      return _rewindToIndex(existingIdx, isDrag: false);
    }

    if (_reachedEndWithEmptyCells) {
      _emitEvent(MoveEventType.blocked, coord: coord);
      _safeNotifyListeners();
      return MoveOutcome.blocked;
    }

    if (_path.last.isOrthogonallyAdjacentTo(coord)) {
      return _attemptSingleForwardStep(coord, isDrag: false);
    }

    _emitEvent(MoveEventType.blocked, coord: coord);
    _safeNotifyListeners();
    return MoveOutcome.blocked;
  }

  // --- Undo, Reset, Hint ---

  /// Reverts the last stroke, tap step, hint rewind, or reset.
  bool undo() {
    if (_isDisposed || _isCompleted) {
      return false;
    }
    _finishCurrentStroke();
    if (_undoStack.isEmpty) {
      return false;
    }
    final previous = _undoStack.removeLast();
    final oldLen = _path.length;
    _applyPathSnapshot(previous);
    _activeHint = null;
    _emitEvent(
      MoveEventType.stepBack,
      coord: _path.last,
      stepsChanged: (oldLen - _path.length).abs(),
    );
    _safeNotifyListeners();
    return true;
  }

  /// Resets the board path back to `[level.startCoord]`.
  bool reset() {
    if (_isDisposed || _isCompleted) {
      return false;
    }
    _finishCurrentStroke();
    if (_path.length <= 1 && _activeHint == null) {
      return false;
    }
    if (_path.length > 1) {
      _undoStack.add(List<GridCoord>.of(_path));
    }
    final oldLen = _path.length;
    _applyPathSnapshot(<GridCoord>[_level.startCoord]);
    _activeHint = null;
    _emitEvent(
      MoveEventType.reset,
      coord: _level.startCoord,
      stepsChanged: oldLen - 1,
    );
    _safeNotifyListeners();
    return true;
  }

  /// Computes a smart hint for the current board state.
  ///
  /// If the player's current tail is a dead-end, automatically rewinds the
  /// invalid tail to the longest solvable prefix before illuminating the next moves.
  HintSuggestion? requestHint({int maxSteps = 3}) {
    if (_isDisposed || _isCompleted) {
      return null;
    }

    _finishCurrentStroke();
    _ensureTimerStarted();

    final suggestion = HintEngine.computeHint(
      _level,
      _path,
      maxSteps: maxSteps,
    );
    _hintsUsed++;

    var rewoundCells = 0;
    if (suggestion.requiresRewind) {
      final targetLength = suggestion.rewindToIndex + 1;
      if (targetLength >= 1 && targetLength < _path.length) {
        _undoStack.add(List<GridCoord>.of(_path));
        rewoundCells = _path.length - targetLength;
        _applyPathSnapshot(_path.sublist(0, targetLength));
      }
    }

    _activeHint = suggestion;
    _emitEvent(
      MoveEventType.hintApplied,
      coord: suggestion.nextCell ?? _path.last,
      stepsChanged: rewoundCells,
    );
    _safeNotifyListeners();
    return suggestion;
  }

  // --- Internal Move Validation & Execution ---

  void _finishCurrentStroke({bool notifyOnCleanup = false}) {
    var removedNoOp = false;
    if (_undoPushedInCurrentDrag &&
        _undoStack.isNotEmpty &&
        listEquals(_undoStack.last, _path)) {
      _undoStack.removeLast();
      removedNoOp = true;
    }
    _dragActive = false;
    _undoPushedInCurrentDrag = false;
    _dragLastCoord = null;
    if (notifyOnCleanup && removedNoOp) {
      _safeNotifyListeners();
    }
  }

  void _ensureTimerStarted() {
    if (!_isDisposed && !_isCompleted && !_isTimerPaused) {
      _startTimer();
    }
  }

  bool _isStraightTwoCellsApart(GridCoord a, GridCoord b) {
    final dr = (a.row - b.row).abs();
    final dc = (a.col - b.col).abs();
    return (dr == 2 && dc == 0) || (dr == 0 && dc == 2);
  }

  void _recordUndoSnapshot({required bool isDrag}) {
    if (isDrag) {
      if (!_undoPushedInCurrentDrag) {
        _undoStack.add(List<GridCoord>.of(_path));
        _undoPushedInCurrentDrag = true;
      }
    } else {
      _undoStack.add(List<GridCoord>.of(_path));
    }
  }

  MoveOutcome _evaluateStep(
    GridCoord target, {
    required Set<GridCoord> occupied,
    required int highestCp,
    required int currentLen,
  }) {
    if (!_level.isInBounds(target) || occupied.contains(target)) {
      return MoveOutcome.blocked;
    }
    if (highestCp >= _level.maxNumber) {
      return MoveOutcome.blocked;
    }

    final cp = _level.checkpointAt(target);
    if (cp != null) {
      if (cp != highestCp + 1) {
        return MoveOutcome.wrongNumberOrder;
      }
      if (cp == _level.maxNumber) {
        return (currentLen + 1 == _level.totalCells)
            ? MoveOutcome.won
            : MoveOutcome.reachedEndWithEmptyCells;
      }
      return MoveOutcome.checkpointReached;
    }
    return MoveOutcome.advanced;
  }

  bool _isLegalForwardOutcome(MoveOutcome outcome) =>
      outcome == MoveOutcome.advanced ||
      outcome == MoveOutcome.checkpointReached ||
      outcome == MoveOutcome.reachedEndWithEmptyCells ||
      outcome == MoveOutcome.won;

  bool _canTwoStepVia(GridCoord bridge, GridCoord target) {
    final firstOutcome = _evaluateStep(
      bridge,
      occupied: _visitedCells,
      highestCp: _highestVisitedCheckpoint,
      currentLen: _path.length,
    );
    if (firstOutcome != MoveOutcome.advanced &&
        firstOutcome != MoveOutcome.checkpointReached) {
      // Cannot continue through bridge if bridge ends or fails.
      return false;
    }

    final simOccupied = Set<GridCoord>.of(_visitedCells)..add(bridge);
    final simHighest = firstOutcome == MoveOutcome.checkpointReached
        ? _highestVisitedCheckpoint + 1
        : _highestVisitedCheckpoint;
    final secondOutcome = _evaluateStep(
      target,
      occupied: simOccupied,
      highestCp: simHighest,
      currentLen: _path.length + 1,
    );
    return _isLegalForwardOutcome(secondOutcome);
  }

  MoveOutcome? _checkBridgesWrongOrder(
    List<GridCoord> bridges,
    GridCoord target,
  ) {
    final targetCp = _level.checkpointAt(target);
    if (targetCp == null) return null;

    for (final bridge in bridges) {
      final firstOutcome = _evaluateStep(
        bridge,
        occupied: _visitedCells,
        highestCp: _highestVisitedCheckpoint,
        currentLen: _path.length,
      );
      if (firstOutcome == MoveOutcome.advanced ||
          firstOutcome == MoveOutcome.checkpointReached) {
        final nextExp = firstOutcome == MoveOutcome.checkpointReached
            ? _highestVisitedCheckpoint + 2
            : _highestVisitedCheckpoint + 1;
        if (targetCp != nextExp) {
          _emitEvent(
            MoveEventType.wrongOrder,
            coord: target,
            checkpointNumber: targetCp,
            expectedCheckpoint: _highestVisitedCheckpoint + 1,
          );
          _safeNotifyListeners();
          return MoveOutcome.wrongNumberOrder;
        }
      }
    }
    return null;
  }

  MoveOutcome _attemptSingleForwardStep(
    GridCoord target, {
    required bool isDrag,
  }) {
    final outcome = _evaluateStep(
      target,
      occupied: _visitedCells,
      highestCp: _highestVisitedCheckpoint,
      currentLen: _path.length,
    );

    if (outcome == MoveOutcome.wrongNumberOrder) {
      _emitEvent(
        MoveEventType.wrongOrder,
        coord: target,
        checkpointNumber: _level.checkpointAt(target),
        expectedCheckpoint: _highestVisitedCheckpoint + 1,
      );
      _safeNotifyListeners();
      return outcome;
    }

    if (!_isLegalForwardOutcome(outcome)) {
      _emitEvent(MoveEventType.blocked, coord: target);
      _safeNotifyListeners();
      return MoveOutcome.blocked;
    }

    _recordUndoSnapshot(isDrag: isDrag);
    _commitForwardCell(target, outcome);
    _safeNotifyListeners();
    return outcome;
  }

  MoveOutcome _executeTwoStepForward(
    GridCoord bridge,
    GridCoord target, {
    required bool isDrag,
  }) {
    _recordUndoSnapshot(isDrag: isDrag);

    final firstOutcome = _evaluateStep(
      bridge,
      occupied: _visitedCells,
      highestCp: _highestVisitedCheckpoint,
      currentLen: _path.length,
    );
    _commitForwardCell(bridge, firstOutcome);

    final secondOutcome = _evaluateStep(
      target,
      occupied: _visitedCells,
      highestCp: _highestVisitedCheckpoint,
      currentLen: _path.length,
    );
    _commitForwardCell(target, secondOutcome);

    _safeNotifyListeners();
    return secondOutcome;
  }

  void _commitForwardCell(GridCoord cell, MoveOutcome outcome) {
    _path.add(cell);
    _visitedCells.add(cell);

    final cp = _level.checkpointAt(cell);
    if (cp != null && cp == _highestVisitedCheckpoint + 1) {
      _highestVisitedCheckpoint = cp;
    }

    _updateHintAfterStep(cell);

    switch (outcome) {
      case MoveOutcome.advanced:
        _reachedEndWithEmptyCells = false;
        _emitEvent(
          MoveEventType.stepForward,
          coord: cell,
          stepsChanged: 1,
        );
      case MoveOutcome.checkpointReached:
        _reachedEndWithEmptyCells = false;
        _emitEvent(
          MoveEventType.checkpointHit,
          coord: cell,
          checkpointNumber: cp,
          stepsChanged: 1,
        );
      case MoveOutcome.reachedEndWithEmptyCells:
        _reachedEndWithEmptyCells = true;
        _emitEvent(
          MoveEventType.reachedEndIncomplete,
          coord: cell,
          checkpointNumber: cp,
          stepsChanged: 1,
        );
      case MoveOutcome.won:
        _reachedEndWithEmptyCells = false;
        _isCompleted = true;
        _activeHint = null;
        _dragActive = false;
        _undoPushedInCurrentDrag = false;
        _dragLastCoord = null;
        _stopTimer();
        _recordWinProgress();
        _emitEvent(
          MoveEventType.levelWon,
          coord: cell,
          checkpointNumber: cp,
          stepsChanged: 1,
        );
      case MoveOutcome.backtracked:
      case MoveOutcome.wrongNumberOrder:
      case MoveOutcome.blocked:
      case MoveOutcome.noop:
        break;
    }
  }

  void _updateHintAfterStep(GridCoord steppedCell) {
    final hint = _activeHint;
    if (hint == null) return;

    if (hint.suggestedNextCells.isNotEmpty &&
        hint.suggestedNextCells.first == steppedCell) {
      final remaining = hint.suggestedNextCells.sublist(1);
      if (remaining.isEmpty) {
        _activeHint = null;
      } else {
        _activeHint = HintSuggestion(
          requiresRewind: false,
          rewindToIndex: _path.length - 1,
          suggestedNextCells: remaining,
          fullSolutionFromPrefix: hint.fullSolutionFromPrefix,
          isFromCanonical: hint.isFromCanonical,
        );
      }
    } else {
      _activeHint = null;
    }
  }

  MoveOutcome _rewindToIndex(int targetIndex, {required bool isDrag}) {
    if (targetIndex < 0 || targetIndex >= _path.length - 1) {
      return MoveOutcome.noop;
    }
    _recordUndoSnapshot(isDrag: isDrag);
    final removedCount = (_path.length - 1) - targetIndex;
    _applyPathSnapshot(_path.sublist(0, targetIndex + 1));
    _activeHint = null;
    _emitEvent(
      MoveEventType.stepBack,
      coord: _path.last,
      stepsChanged: removedCount,
    );
    _safeNotifyListeners();
    return MoveOutcome.backtracked;
  }

  void _applyPathSnapshot(List<GridCoord> snapshot) {
    _path = List<GridCoord>.of(snapshot);
    _visitedCells
      ..clear()
      ..addAll(_path);

    var highest = 1;
    for (final cell in _path) {
      final cp = _level.checkpointAt(cell);
      if (cp != null && cp > highest) {
        highest = cp;
      }
    }
    _highestVisitedCheckpoint = highest;
    _reachedEndWithEmptyCells =
        _highestVisitedCheckpoint == _level.maxNumber &&
            _path.length < _level.totalCells;
  }

  void _recordWinProgress() {
    final recordedSeconds = elapsedSeconds;
    if (_mode == GameMode.campaign) {
      final levelNum = _level.levelNumber;
      final completed = Set<int>.of(_progress.completedCampaignLevels)
        ..add(levelNum);
      final times = Map<int, int>.of(_progress.bestTimesSeconds);
      final existingBest = times[levelNum];
      if (existingBest == null || recordedSeconds < existingBest) {
        times[levelNum] = recordedSeconds;
      }
      if (!_hasHydrated) {
        _preHydrationCompletedLevels.add(levelNum);
        final pendingBest = _preHydrationBestTimes[levelNum];
        if (pendingBest == null || recordedSeconds < pendingBest) {
          _preHydrationBestTimes[levelNum] = recordedSeconds;
        }
      }
      _progress = _progress.copyWith(
        completedCampaignLevels: completed,
        bestTimesSeconds: times,
      );
    } else {
      if (!_hasHydrated) {
        _preHydrationEndlessDelta++;
      }
      _progress = _progress.copyWith(
        endlessCompletedCount: _progress.endlessCompletedCount + 1,
      );
    }
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveRequested = true;
    _saveIdleCompleter ??= Completer<void>();
    if (!_isSaving) {
      unawaited(_drainSaveQueue());
    }
  }

  Future<void> _scheduleSaveAndWait() {
    _scheduleSave();
    return _saveIdleCompleter?.future ?? Future<void>.value();
  }

  Future<void> _drainSaveQueue() async {
    if (_isSaving) return;
    _isSaving = true;
    try {
      // Yield one microtask so synchronous bursts or an immediate loadProgress()
      // coalesce into a single serialized write.
      await Future<void>.microtask(() {});
      while (_saveRequested) {
        final pendingLoad = _activeLoadFuture;
        if (pendingLoad != null) {
          try {
            await pendingLoad;
          } catch (_) {}
          if (!_saveRequested) break;
        }
        // Never overwrite disk with an unhydrated snapshot if hydration was
        // attempted and did not succeed.
        if (_loadAttempted && !_hasHydrated) {
          _saveRequested = false;
          break;
        }
        _saveRequested = false;
        final snapshot = _progress;
        try {
          await _storage.saveProgress(snapshot);
          _hasFlushedToStorage = true;
        } catch (_) {
          // Storage errors must never interrupt gameplay or stall future saves.
        }
      }
    } finally {
      _isSaving = false;
      if (_saveRequested) {
        unawaited(_drainSaveQueue());
      } else {
        final completer = _saveIdleCompleter;
        _saveIdleCompleter = null;
        if (completer != null && !completer.isCompleted) {
          completer.complete();
        }
      }
    }
  }

  void _safeNotifyListeners() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void _emitEvent(
    MoveEventType type, {
    GridCoord? coord,
    int? checkpointNumber,
    int? expectedCheckpoint,
    int stepsChanged = 0,
  }) {
    final event = MoveEvent(
      sequence: ++_eventSeq,
      type: type,
      coord: coord,
      checkpointNumber: checkpointNumber,
      expectedCheckpoint: expectedCheckpoint,
      pathLength: _path.length,
      stepsChanged: stepsChanged,
    );
    _lastEvent = event;
    if (!_eventController.isClosed) {
      _eventController.add(event);
    }
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _stopTimer();
    unawaited(_eventController.close());
    super.dispose();
  }
}
