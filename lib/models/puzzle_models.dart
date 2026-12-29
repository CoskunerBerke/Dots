import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Play mode for Dots.
enum GameMode {
  campaign,
  endless,
}

/// Immutable zero-indexed board coordinate.
@immutable
class GridCoord {
  const GridCoord(this.row, this.col);

  final int row;
  final int col;

  int manhattanDistanceTo(GridCoord other) =>
      (row - other.row).abs() + (col - other.col).abs();

  bool isOrthogonallyAdjacentTo(GridCoord other) =>
      manhattanDistanceTo(other) == 1;

  bool isDiagonallyAdjacentTo(GridCoord other) =>
      (row - other.row).abs() == 1 && (col - other.col).abs() == 1;

  /// Returns valid orthogonal neighbors within a `[rows] x [cols]` board.
  /// Order is deterministic: up, right, down, left.
  List<GridCoord> orthogonalNeighbors(int rows, int cols) {
    final result = <GridCoord>[];
    if (row > 0) result.add(GridCoord(row - 1, col));
    if (col + 1 < cols) result.add(GridCoord(row, col + 1));
    if (row + 1 < rows) result.add(GridCoord(row + 1, col));
    if (col > 0) result.add(GridCoord(row, col - 1));
    return result;
  }

  int toIndex(int cols) => row * cols + col;

  static GridCoord fromIndex(int index, int cols) =>
      GridCoord(index ~/ cols, index % cols);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GridCoord && row == other.row && col == other.col;

  @override
  int get hashCode => Object.hash(row, col);

  @override
  String toString() => '($row,$col)';
}

/// Immutable definition of a Dots Hamiltonian Path puzzle level.
@immutable
class PuzzleLevel {
  PuzzleLevel({
    required this.id,
    required this.levelNumber,
    required this.rows,
    required this.cols,
    required Map<GridCoord, int> checkpoints,
    required List<GridCoord> canonicalSolution,
    this.title,
    this.seed,
  })  : checkpoints = UnmodifiableMapView<GridCoord, int>(
          Map<GridCoord, int>.of(checkpoints),
        ),
        canonicalSolution = List<GridCoord>.unmodifiable(canonicalSolution),
        _coordByNumber = UnmodifiableMapView<int, GridCoord>({
          for (final entry in checkpoints.entries) entry.value: entry.key,
        }),
        maxNumber = checkpoints.values.isEmpty
            ? 0
            : checkpoints.values.reduce((a, b) => a > b ? a : b);

  final String id;
  final int levelNumber;
  final String? title;
  final int rows;
  final int cols;
  final Map<GridCoord, int> checkpoints;
  final List<GridCoord> canonicalSolution;
  final int? seed;
  final int maxNumber;
  final Map<int, GridCoord> _coordByNumber;

  int get totalCells => rows * cols;

  Map<int, GridCoord> get coordByNumber => _coordByNumber;

  GridCoord get startCoord => coordOf(1);

  GridCoord get endCoord => coordOf(maxNumber);

  GridCoord coordOf(int number) {
    final coord = _coordByNumber[number];
    if (coord == null) {
      throw ArgumentError('Checkpoint $number does not exist in level $id');
    }
    return coord;
  }

  int? checkpointAt(GridCoord coord) => checkpoints[coord];

  bool isInBounds(GridCoord coord) =>
      coord.row >= 0 && coord.row < rows && coord.col >= 0 && coord.col < cols;

  /// Validates grid dimensions, checkpoint numbering `1..maxNumber`, and the
  /// canonical Hamiltonian solution.
  bool get isValidStructure {
    if (rows < 2 || cols < 2 || maxNumber < 2) {
      return false;
    }
    if (checkpoints.length != maxNumber || _coordByNumber.length != maxNumber) {
      return false;
    }
    for (var n = 1; n <= maxNumber; n++) {
      final coord = _coordByNumber[n];
      if (coord == null || !isInBounds(coord)) {
        return false;
      }
    }
    if (canonicalSolution.length != totalCells) {
      return false;
    }
    if (canonicalSolution.first != startCoord ||
        canonicalSolution.last != endCoord) {
      return false;
    }
    final seen = <GridCoord>{};
    var expectedCheckpoint = 1;
    for (var i = 0; i < canonicalSolution.length; i++) {
      final cell = canonicalSolution[i];
      if (!isInBounds(cell) || !seen.add(cell)) {
        return false;
      }
      if (i > 0 && !canonicalSolution[i - 1].isOrthogonallyAdjacentTo(cell)) {
        return false;
      }
      final cp = checkpoints[cell];
      if (cp != null) {
        if (cp != expectedCheckpoint) {
          return false;
        }
        expectedCheckpoint++;
      }
    }
    return expectedCheckpoint == maxNumber + 1;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PuzzleLevel &&
          id == other.id &&
          levelNumber == other.levelNumber &&
          title == other.title &&
          rows == other.rows &&
          cols == other.cols &&
          seed == other.seed &&
          mapEquals(checkpoints, other.checkpoints) &&
          listEquals(canonicalSolution, other.canonicalSolution);

  @override
  int get hashCode => Object.hash(
        id,
        levelNumber,
        title,
        rows,
        cols,
        seed,
        Object.hashAllUnordered(
          checkpoints.entries.map((e) => Object.hash(e.key, e.value)),
        ),
        Object.hashAll(canonicalSolution),
      );
}

/// Result of attempting a player move or gesture.
enum MoveOutcome {
  advanced,
  checkpointReached,
  backtracked,
  reachedEndWithEmptyCells,
  won,
  wrongNumberOrder,
  blocked,
  noop,
}

/// Semantic game event for driving audio, haptics, and visual feedback.
enum MoveEventType {
  stepForward,
  stepBack,
  checkpointHit,
  wrongOrder,
  reachedEndIncomplete,
  blocked,
  hintApplied,
  levelWon,
  reset,
  levelLoaded,
}

/// Immutable event emitted by [GameController] whenever notable state occurs.
@immutable
class MoveEvent {
  const MoveEvent({
    required this.sequence,
    required this.type,
    required this.pathLength,
    this.coord,
    this.checkpointNumber,
    this.expectedCheckpoint,
    this.stepsChanged = 0,
  });

  /// Monotonically increasing identifier so duplicate event types remain distinct.
  final int sequence;
  final MoveEventType type;
  final GridCoord? coord;

  /// Number of the checkpoint hit (for [MoveEventType.checkpointHit]) or
  /// attempted out of order (for [MoveEventType.wrongOrder]).
  final int? checkpointNumber;

  /// Next required checkpoint number when [MoveEventType.wrongOrder] occurs.
  final int? expectedCheckpoint;

  /// Current path length after this event (handy for ascending audio pitch).
  final int pathLength;

  /// Number of cells added or removed during this event.
  final int stepsChanged;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MoveEvent &&
          sequence == other.sequence &&
          type == other.type &&
          coord == other.coord &&
          checkpointNumber == other.checkpointNumber &&
          expectedCheckpoint == other.expectedCheckpoint &&
          pathLength == other.pathLength &&
          stepsChanged == other.stepsChanged;

  @override
  int get hashCode => Object.hash(
        sequence,
        type,
        coord,
        checkpointNumber,
        expectedCheckpoint,
        pathLength,
        stepsChanged,
      );

  @override
  String toString() =>
      'MoveEvent(#$sequence, $type, coord=$coord, cp=$checkpointNumber, '
      'expected=$expectedCheckpoint, pathLen=$pathLength, delta=$stepsChanged)';
}

/// Immutable hint recommendation computed by [HintEngine].
@immutable
class HintSuggestion {
  HintSuggestion({
    required this.requiresRewind,
    required this.rewindToIndex,
    required List<GridCoord> suggestedNextCells,
    required this.isFromCanonical,
    List<GridCoord>? fullSolutionFromPrefix,
  })  : suggestedNextCells = List<GridCoord>.unmodifiable(suggestedNextCells),
        fullSolutionFromPrefix = fullSolutionFromPrefix == null
            ? null
            : List<GridCoord>.unmodifiable(fullSolutionFromPrefix);

  /// True when the player's current tail is a dead-end and must rewind to
  /// [rewindToIndex] before following [suggestedNextCells].
  final bool requiresRewind;

  /// Inclusive index in the player's path to keep (`newLength == rewindToIndex + 1`).
  final int rewindToIndex;

  /// Up to 3 immediate next cells following `path[rewindToIndex]`.
  final List<GridCoord> suggestedNextCells;

  /// Whether this suggestion came directly from [PuzzleLevel.canonicalSolution].
  final bool isFromCanonical;

  /// Full verified completion from the valid prefix, when available.
  final List<GridCoord>? fullSolutionFromPrefix;

  GridCoord? get nextCell =>
      suggestedNextCells.isEmpty ? null : suggestedNextCells.first;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HintSuggestion &&
          requiresRewind == other.requiresRewind &&
          rewindToIndex == other.rewindToIndex &&
          isFromCanonical == other.isFromCanonical &&
          listEquals(suggestedNextCells, other.suggestedNextCells) &&
          listEquals(fullSolutionFromPrefix, other.fullSolutionFromPrefix);

  @override
  int get hashCode => Object.hash(
        requiresRewind,
        rewindToIndex,
        isFromCanonical,
        Object.hashAll(suggestedNextCells),
        fullSolutionFromPrefix == null
            ? null
            : Object.hashAll(fullSolutionFromPrefix!),
      );
}

/// Persisted user progress and settings.
@immutable
class LevelProgress {
  LevelProgress({
    Set<int> completedCampaignLevels = const <int>{},
    Map<int, int> bestTimesSeconds = const <int, int>{},
    this.endlessCompletedCount = 0,
    this.soundEnabled = true,
    this.hapticsEnabled = true,
  })  : completedCampaignLevels = UnmodifiableSetView<int>(
          Set<int>.of(completedCampaignLevels),
        ),
        bestTimesSeconds = UnmodifiableMapView<int, int>(
          Map<int, int>.of(bestTimesSeconds),
        );

  final Set<int> completedCampaignLevels;
  final Map<int, int> bestTimesSeconds;
  final int endlessCompletedCount;
  final bool soundEnabled;
  final bool hapticsEnabled;

  bool isCampaignLevelCompleted(int levelNumber) =>
      completedCampaignLevels.contains(levelNumber);

  int? bestTimeForCampaignLevel(int levelNumber) =>
      bestTimesSeconds[levelNumber];

  int highestUnlockedCampaignLevel(int totalCampaignLevels) {
    if (totalCampaignLevels <= 0) {
      return 1;
    }
    var highest = 1;
    for (final completed in completedCampaignLevels) {
      if (completed < 1 || completed > totalCampaignLevels) {
        continue;
      }
      if (completed + 1 > highest) {
        highest = completed + 1;
      }
    }
    return highest > totalCampaignLevels ? totalCampaignLevels : highest;
  }

  LevelProgress copyWith({
    Set<int>? completedCampaignLevels,
    Map<int, int>? bestTimesSeconds,
    int? endlessCompletedCount,
    bool? soundEnabled,
    bool? hapticsEnabled,
  }) {
    return LevelProgress(
      completedCampaignLevels:
          completedCampaignLevels ?? this.completedCampaignLevels,
      bestTimesSeconds: bestTimesSeconds ?? this.bestTimesSeconds,
      endlessCompletedCount:
          endlessCompletedCount ?? this.endlessCompletedCount,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LevelProgress &&
          setEquals(completedCampaignLevels, other.completedCampaignLevels) &&
          mapEquals(bestTimesSeconds, other.bestTimesSeconds) &&
          endlessCompletedCount == other.endlessCompletedCount &&
          soundEnabled == other.soundEnabled &&
          hapticsEnabled == other.hapticsEnabled;

  @override
  int get hashCode => Object.hash(
        Object.hashAllUnordered(completedCampaignLevels),
        Object.hashAllUnordered(
          bestTimesSeconds.entries.map((e) => Object.hash(e.key, e.value)),
        ),
        endlessCompletedCount,
        soundEnabled,
        hapticsEnabled,
      );
}
