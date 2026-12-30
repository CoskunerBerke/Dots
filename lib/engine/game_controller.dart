import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../levels/saga_level_repository.dart';
import '../models/puzzle_models.dart';
import '../services/storage_service.dart';
import 'hamiltonian_solver.dart';
import 'hint_engine.dart';

/// Core [ChangeNotifier] managing the 1 → 500 Nokto Saga state, gesture
/// handling, stroke-grouped undo history, smart hints, accurate timer lifecycle,
/// semantic events, and ACID mid-level persistence.
class GameController extends ChangeNotifier {
  GameController({
    required SagaLevelRepository repository,
    StorageService? storage,
    LevelProgress? initialProgress,
    int? initialLevelNumber,
    bool autoStartTimer = true,
    DateTime Function()? now,
  })  : _repository = repository,
        _storage = storage ?? InMemoryStorageService(),
        _autoStartTimer = autoStartTimer,
        _explicitInitialLevelNumber = initialLevelNumber,
        _now = now ?? _defaultNow {
    if (initialProgress != null) {
      _progress = initialProgress;
      _hasHydrated = true;
    }

    final total = _repository.totalLevels;
    final startLevelNumber = initialLevelNumber != null
        ? initialLevelNumber.clamp(1, total)
        : _progress.currentLevel.clamp(
            1,
            _progress.effectiveHighestUnlocked(totalLevels: total),
          );

    _level = _repository.levelByNumber(startLevelNumber);
    _initializeBoardState(
      resetTimer: true,
      emitLoadedEvent: false,
      restoreSnapshot: initialProgress?.inProgress,
    );
  }

  static DateTime _defaultNow() => clock.now();

  final SagaLevelRepository _repository;
  final StorageService _storage;
  final bool _autoStartTimer;
  final int? _explicitInitialLevelNumber;
  final DateTime Function() _now;

  final StreamController<MoveEvent> _eventController =
      StreamController<MoveEvent>.broadcast();

  late PuzzleLevel _level;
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
  bool _dragMutatedPath = false;
  GridCoord? _dragLastCoord;

  int _eventSeq = 0;
  MoveEvent? _lastEvent;
  LevelProgress _progress = LevelProgress();
  bool _isDisposed = false;
  bool _hasUserInteracted = false;

  // Hydration & serialized save queue state.
  bool _hasHydrated = false;
  bool _loadAttempted = false;
  Future<void>? _activeLoadFuture;
  final Set<int> _preHydrationCompletedLevels = <int>{};
  final Map<int, int> _preHydrationBestTimes = <int, int>{};
  final Map<int, int> _preHydrationBestHints = <int, int>{};
  int? _preHydrationCurrentLevelOverride;
  int _preHydrationHighestUnlocked = 1;
  InProgressSnapshot? _preHydrationInProgressOverride;
  bool _preHydrationInProgressTouched = false;
  bool? _preHydrationSoundOverride;
  bool? _preHydrationHapticsOverride;

  bool _isSaving = false;
  bool _saveRequested = false;
  bool _isDirty = false;
  bool _lastSaveSucceeded = true;
  Completer<bool>? _saveIdleCompleter;

  // --- Public Read-Only State ---

  SagaLevelRepository get repository => _repository;
  PuzzleLevel get level => _level;
  int get currentLevelNumber => _level.levelNumber;
  int get totalLevels => _repository.totalLevels;
  int get highestUnlockedLevel =>
      _progress.effectiveHighestUnlocked(totalLevels: totalLevels);

  bool isLevelUnlocked(int levelNumber) =>
      _progress.isLevelUnlocked(levelNumber, totalLevels: totalLevels);

  bool isLevelCompleted(int levelNumber) =>
      _progress.isLevelCompleted(levelNumber);

  bool get hasNextLevel => _level.levelNumber < totalLevels;
  bool get isFinalLevel => _level.levelNumber == totalLevels;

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

  /// Hydrates [progress] from [StorageService], merging any local wins,
  /// mid-level progress, or settings toggled before hydration completed.
  ///
  /// No-ops once hydration has already succeeded so post-hydration calls cannot
  /// clobber active gameplay.
  Future<void> loadProgress() {
    if (_isDisposed || _hasHydrated) {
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
        _preHydrationBestHints.isNotEmpty ||
        _preHydrationCurrentLevelOverride != null ||
        _preHydrationInProgressTouched ||
        _preHydrationSoundOverride != null ||
        _preHydrationHapticsOverride != null;

    final mergedCompleted = Set<int>.of(loaded.completedLevels)
      ..addAll(_preHydrationCompletedLevels);

    final mergedBestTimes = Map<int, int>.of(loaded.bestTimesSeconds);
    for (final entry in _preHydrationBestTimes.entries) {
      final existing = mergedBestTimes[entry.key];
      if (existing == null || entry.value < existing) {
        mergedBestTimes[entry.key] = entry.value;
      }
    }

    final mergedBestHints = Map<int, int>.of(loaded.bestHintsUsed);
    for (final entry in _preHydrationBestHints.entries) {
      final existing = mergedBestHints[entry.key];
      if (existing == null || entry.value < existing) {
        mergedBestHints[entry.key] = entry.value;
      }
    }

    final mergedHighestUnlocked = math.max(
      loaded.effectiveHighestUnlocked(totalLevels: totalLevels),
      _preHydrationHighestUnlocked.clamp(1, totalLevels),
    );
    final mergedCurrent = (_preHydrationCurrentLevelOverride ??
            loaded.currentLevel)
        .clamp(1, mergedHighestUnlocked);
    final mergedInProgress = _preHydrationInProgressTouched
        ? _preHydrationInProgressOverride
        : loaded.inProgress;
    final mergedSound = _preHydrationSoundOverride ?? loaded.soundEnabled;
    final mergedHaptics = _preHydrationHapticsOverride ?? loaded.hapticsEnabled;

    _preHydrationCompletedLevels.clear();
    _preHydrationBestTimes.clear();
    _preHydrationBestHints.clear();
    _preHydrationCurrentLevelOverride = null;
    _preHydrationHighestUnlocked = 1;
    _preHydrationInProgressOverride = null;
    _preHydrationInProgressTouched = false;
    _preHydrationSoundOverride = null;
    _preHydrationHapticsOverride = null;
    _hasHydrated = true;

    _progress = LevelProgress(
      currentLevel: mergedCurrent,
      highestUnlockedLevel: mergedHighestUnlocked,
      completedLevels: mergedCompleted,
      bestTimesSeconds: mergedBestTimes,
      bestHintsUsed: mergedBestHints,
      inProgress: mergedInProgress,
      soundEnabled: mergedSound,
      hapticsEnabled: mergedHaptics,
    );

    // If the player has not started interacting yet and no explicit initial
    // level override was passed, restore the persisted level & mid-level path.
    if (!_isDisposed &&
        !_hasUserInteracted &&
        _explicitInitialLevelNumber == null) {
      final targetLevelNum = _progress.currentLevel.clamp(
        1,
        highestUnlockedLevel,
      );
      final wasPaused = _isTimerPaused;
      _level = _repository.levelByNumber(targetLevelNum);
      _initializeBoardState(
        resetTimer: true,
        emitLoadedEvent: true,
        restoreSnapshot: _progress.inProgress,
      );
      if (wasPaused) {
        _isTimerPaused = true;
        _stopTimer();
      }
    }

    _safeNotifyListeners();

    if (hadPendingMutations) {
      _scheduleSave();
    }
  }

  /// Immediately flushes the latest active level, path, elapsed seconds, and
  /// hint count to persistent storage.
  ///
  /// Returns `true` iff the latest snapshot was persisted cleanly to storage.
  /// Call from `WidgetsBindingObserver.didChangeAppLifecycleState` on
  /// `paused` / `inactive` / `detached` so app kills or phone reboots never
  /// lose mid-puzzle progress.
  Future<bool> persistInProgressNow() {
    if (_isDisposed) {
      return Future<bool>.value(false);
    }
    if (!_isCompleted) {
      _updateInProgressState();
    }
    return _scheduleSaveAndWait();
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

  /// Loads 1-based Saga [levelNumber] (`1..totalLevels`).
  ///
  /// Enforces sequential unlocking unless [allowLocked] is `true`. Returns
  /// `true` if loaded, or `false` if locked or controller is disposed.
  bool loadLevel(int levelNumber, {bool allowLocked = false}) {
    if (_isDisposed) return false;
    if (levelNumber < 1 || levelNumber > totalLevels) {
      throw RangeError.range(levelNumber, 1, totalLevels, 'levelNumber');
    }
    if (!allowLocked && !isLevelUnlocked(levelNumber)) {
      return false;
    }

    _hasUserInteracted = true;
    _level = _repository.levelByNumber(levelNumber);
    _initializeBoardState(resetTimer: true, emitLoadedEvent: true);
    _updateInProgressState();
    _scheduleSave();
    _safeNotifyListeners();
    return true;
  }

  /// Advances to the next sequential Saga level when available and unlocked.
  bool nextLevel() {
    if (_isDisposed || !hasNextLevel) {
      return false;
    }
    return loadLevel(_level.levelNumber + 1);
  }

  /// Restarts the currently loaded level from scratch while preserving unlock
  /// records and resetting any saved mid-level snapshot for this level.
  void replayCurrentLevel() {
    if (_isDisposed) return;
    _hasUserInteracted = true;
    _initializeBoardState(resetTimer: true, emitLoadedEvent: true);
    _updateInProgressState();
    _scheduleSave();
    _safeNotifyListeners();
  }

  void _initializeBoardState({
    required bool resetTimer,
    required bool emitLoadedEvent,
    InProgressSnapshot? restoreSnapshot,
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
    _dragMutatedPath = false;
    _dragLastCoord = null;

    var restoredElapsed = Duration.zero;
    if (restoreSnapshot != null &&
        restoreSnapshot.levelNumber == _level.levelNumber &&
        _isValidRestorableInProgress(restoreSnapshot, _level)) {
      _applyPathSnapshot(restoreSnapshot.path);
      _hintsUsed = restoreSnapshot.hintsUsed;
      restoredElapsed = Duration(seconds: restoreSnapshot.elapsedSeconds);
    }

    if (resetTimer) {
      _stopTimer();
      _accumulatedElapsed = restoredElapsed;
      _isTimerPaused = false;
      if (_autoStartTimer) {
        _startTimer();
      }
    }

    if (emitLoadedEvent) {
      _emitEvent(
        MoveEventType.levelLoaded,
        coord: _path.last,
        checkpointNumber: _highestVisitedCheckpoint,
      );
    }
  }

  bool _isValidRestorableInProgress(
    InProgressSnapshot snapshot,
    PuzzleLevel level,
  ) {
    if (snapshot.path.isEmpty || snapshot.path.length > level.totalCells) {
      return false;
    }
    if (snapshot.path.length == 1 &&
        snapshot.elapsedSeconds == 0 &&
        snapshot.hintsUsed == 0) {
      return false;
    }
    if (!HamiltonianSolver.isValidPrefix(level, snapshot.path)) {
      return false;
    }
    if (HamiltonianSolver.isValidFullSolution(level, snapshot.path)) {
      return false;
    }
    return true;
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
    if (_isDisposed ||
        _isCompleted ||
        _isTimerPaused ||
        _timerStartedAt == null) {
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
  MoveOutcome beginDragAt(GridCoord coord) {
    if (_isDisposed || _isCompleted || !_level.isInBounds(coord)) {
      _finishCurrentStroke();
      return MoveOutcome.blocked;
    }

    _finishCurrentStroke();
    _hasUserInteracted = true;
    _ensureTimerStarted();
    _undoPushedInCurrentDrag = false;
    _dragMutatedPath = false;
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
        _hasUserInteracted = true;
        _ensureTimerStarted();
        return MoveOutcome.noop;
      }
      if (_path.last.isOrthogonallyAdjacentTo(coord) &&
          !_visitedCells.contains(coord)) {
        _dragActive = true;
        _hasUserInteracted = true;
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

  /// Finalizes the current drag stroke and persists mid-level progress.
  void endDrag() {
    if (_isDisposed) return;
    final shouldPersist = _dragMutatedPath && !_isCompleted;
    _finishCurrentStroke(notifyOnCleanup: true);
    if (shouldPersist) {
      _updateInProgressState();
      _scheduleSave();
    }
  }

  /// Handles a single tap on [coord].
  MoveOutcome tapCell(GridCoord coord) {
    if (_isDisposed || _isCompleted || !_level.isInBounds(coord)) {
      return MoveOutcome.blocked;
    }

    _finishCurrentStroke();
    _hasUserInteracted = true;
    _ensureTimerStarted();

    if (coord == _path.last) {
      return MoveOutcome.noop;
    }

    final existingIdx = _path.indexOf(coord);
    if (existingIdx != -1) {
      final out = _rewindToIndex(existingIdx, isDrag: false);
      if (out == MoveOutcome.backtracked) {
        _updateInProgressState();
        _scheduleSave();
      }
      return out;
    }

    if (_reachedEndWithEmptyCells) {
      _emitEvent(MoveEventType.blocked, coord: coord);
      _safeNotifyListeners();
      return MoveOutcome.blocked;
    }

    if (_path.last.isOrthogonallyAdjacentTo(coord)) {
      final out = _attemptSingleForwardStep(coord, isDrag: false);
      if (!_isCompleted && _isLegalForwardOutcome(out)) {
        _updateInProgressState();
        _scheduleSave();
      }
      return out;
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
    _hasUserInteracted = true;
    final previous = _undoStack.removeLast();
    final oldLen = _path.length;
    _applyPathSnapshot(previous);
    _activeHint = null;
    _updateInProgressState();
    _scheduleSave();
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
    _hasUserInteracted = true;
    if (_path.length > 1) {
      _undoStack.add(List<GridCoord>.of(_path));
    }
    final oldLen = _path.length;
    _applyPathSnapshot(<GridCoord>[_level.startCoord]);
    _activeHint = null;
    _updateInProgressState();
    _scheduleSave();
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
  /// Automatically rewinds invalid dead-end tails before illuminating the next
  /// moves and persists updated mid-level state.
  HintSuggestion? requestHint({int maxSteps = 3}) {
    if (_isDisposed || _isCompleted) {
      return null;
    }

    _finishCurrentStroke();
    _hasUserInteracted = true;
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
    _updateInProgressState();
    _scheduleSave();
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
    _dragMutatedPath = false;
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
      _dragMutatedPath = true;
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
        _dragMutatedPath = false;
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

  void _updateInProgressState() {
    final levelNum = _level.levelNumber;
    final currentElapsed = elapsedSeconds;
    final hasProgressToSave =
        _path.length > 1 || currentElapsed > 0 || _hintsUsed > 0;
    final InProgressSnapshot? snapshot = hasProgressToSave
        ? InProgressSnapshot(
            levelNumber: levelNum,
            path: _path,
            elapsedSeconds: currentElapsed,
            hintsUsed: _hintsUsed,
          )
        : null;

    if (!_hasHydrated) {
      _preHydrationCurrentLevelOverride = levelNum;
      _preHydrationInProgressOverride = snapshot;
      _preHydrationInProgressTouched = true;
    }

    _progress = _progress.copyWith(
      currentLevel: levelNum,
      inProgress: snapshot,
      clearInProgress: snapshot == null,
    );
  }

  void _recordWinProgress() {
    final levelNum = _level.levelNumber;
    final recordedSeconds = elapsedSeconds;
    final recordedHints = _hintsUsed;

    final completed = Set<int>.of(_progress.completedLevels)..add(levelNum);
    final times = Map<int, int>.of(_progress.bestTimesSeconds);
    final existingBestTime = times[levelNum];
    if (existingBestTime == null || recordedSeconds < existingBestTime) {
      times[levelNum] = recordedSeconds;
    }

    final hints = Map<int, int>.of(_progress.bestHintsUsed);
    final existingBestHints = hints[levelNum];
    if (existingBestHints == null || recordedHints < existingBestHints) {
      hints[levelNum] = recordedHints;
    }

    final nextLevelNum = math.min(totalLevels, levelNum + 1);
    final nextHighestUnlocked = math.max(
      _progress.effectiveHighestUnlocked(totalLevels: totalLevels),
      nextLevelNum,
    );

    if (!_hasHydrated) {
      _preHydrationCompletedLevels.add(levelNum);
      final pendingBestTime = _preHydrationBestTimes[levelNum];
      if (pendingBestTime == null || recordedSeconds < pendingBestTime) {
        _preHydrationBestTimes[levelNum] = recordedSeconds;
      }
      final pendingBestHints = _preHydrationBestHints[levelNum];
      if (pendingBestHints == null || recordedHints < pendingBestHints) {
        _preHydrationBestHints[levelNum] = recordedHints;
      }
      _preHydrationHighestUnlocked = math.max(
        _preHydrationHighestUnlocked,
        nextHighestUnlocked,
      );
      _preHydrationCurrentLevelOverride = nextLevelNum;
      _preHydrationInProgressOverride = null;
      _preHydrationInProgressTouched = true;
    }

    // Advance persisted currentLevel to the newly unlocked next level (and
    // clear inProgress) so closing the app on the Victory overlay resumes
    // cleanly on the next level on relaunch.
    _progress = _progress.copyWith(
      currentLevel: nextLevelNum,
      highestUnlockedLevel: nextHighestUnlocked,
      completedLevels: completed,
      bestTimesSeconds: times,
      bestHintsUsed: hints,
      clearInProgress: true,
    );
    _scheduleSave();
  }

  void _scheduleSave() {
    _isDirty = true;
    _saveRequested = true;
    _saveIdleCompleter ??= Completer<bool>();
    if (!_isSaving) {
      unawaited(_drainSaveQueue());
    }
  }

  Future<bool> _scheduleSaveAndWait() {
    _scheduleSave();
    return _saveIdleCompleter?.future ?? Future<bool>.value(false);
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
          _lastSaveSucceeded = false;
          break;
        }
        _saveRequested = false;
        final snapshot = _progress;
        try {
          await _storage.saveProgress(snapshot);
          _lastSaveSucceeded = true;
          if (!_saveRequested) {
            _isDirty = false;
          }
        } catch (_) {
          // Preserve dirty state so a subsequent persist/mutation retries cleanly,
          // and report false to callers awaiting persistence confirmation.
          _isDirty = true;
          _lastSaveSucceeded = false;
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
          completer.complete(_lastSaveSucceeded && !_isDirty);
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
