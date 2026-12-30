import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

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

/// Immutable definition of a Nokto Hamiltonian Path puzzle level.
@immutable
class PuzzleLevel {
  PuzzleLevel({
    required this.id,
    required this.levelNumber,
    required this.rows,
    required this.cols,
    required Map<GridCoord, int> checkpoints,
    required List<GridCoord> canonicalSolution,
    this.difficulty = 1,
    this.title,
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

  /// Parses a compact JSON level entry from `assets/levels/levels_500.json`:
  /// `{"n": 1, "r": 2, "c": 2, "d": 1, "cp": [[0, 1], [1, 2], [3, 3]], "sol": [0, 1, 3, 2]}`
  factory PuzzleLevel.fromCompactJson(Map<String, dynamic> json) {
    final levelNumber = json['n'];
    final rows = json['r'];
    final cols = json['c'];
    final difficulty = json['d'];
    final rawCheckpoints = json['cp'];
    final rawSolution = json['sol'];

    if (levelNumber is! int ||
        levelNumber < 1 ||
        rows is! int ||
        rows < 2 ||
        cols is! int ||
        cols < 2 ||
        difficulty is! int ||
        rawCheckpoints is! List<Object?> ||
        rawSolution is! List<Object?>) {
      throw FormatException('Invalid compact PuzzleLevel entry: $json');
    }

    final totalCells = rows * cols;
    final checkpoints = <GridCoord, int>{};
    for (final entry in rawCheckpoints) {
      if (entry is! List<Object?> || entry.length != 2) {
        throw FormatException('Invalid checkpoint entry in level $levelNumber');
      }
      final cellIdx = entry[0];
      final cpNum = entry[1];
      if (cellIdx is! int ||
          cpNum is! int ||
          cellIdx < 0 ||
          cellIdx >= totalCells ||
          cpNum < 1) {
        throw FormatException(
          'Out-of-range checkpoint in level $levelNumber: $entry',
        );
      }
      final coord = GridCoord.fromIndex(cellIdx, cols);
      if (checkpoints.containsKey(coord)) {
        throw FormatException('Duplicate checkpoint coord in level $levelNumber');
      }
      checkpoints[coord] = cpNum;
    }

    final solution = <GridCoord>[];
    for (final cellIdx in rawSolution) {
      if (cellIdx is! int || cellIdx < 0 || cellIdx >= totalCells) {
        throw FormatException(
          'Invalid solution cell index in level $levelNumber: $cellIdx',
        );
      }
      solution.add(GridCoord.fromIndex(cellIdx, cols));
    }

    return PuzzleLevel(
      id: 'saga_$levelNumber',
      levelNumber: levelNumber,
      rows: rows,
      cols: cols,
      difficulty: difficulty,
      checkpoints: checkpoints,
      canonicalSolution: solution,
    );
  }

  final String id;
  final int levelNumber;
  final String? title;
  final int rows;
  final int cols;
  final int difficulty;
  final Map<GridCoord, int> checkpoints;
  final List<GridCoord> canonicalSolution;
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
      if (coord == null || !isInBounds(coord) || checkpoints[coord] != n) {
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
          difficulty == other.difficulty &&
          mapEquals(checkpoints, other.checkpoints) &&
          listEquals(canonicalSolution, other.canonicalSolution);

  @override
  int get hashCode => Object.hash(
        id,
        levelNumber,
        title,
        rows,
        cols,
        difficulty,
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

/// Immutable mid-level state snapshot persisted so players resume on the exact
/// cell, timer, and hint count after app kill or phone reboot.
@immutable
class InProgressSnapshot {
  InProgressSnapshot({
    required this.levelNumber,
    required List<GridCoord> path,
    required this.elapsedSeconds,
    required this.hintsUsed,
  }) : path = List<GridCoord>.unmodifiable(path);

  final int levelNumber;
  final List<GridCoord> path;
  final int elapsedSeconds;
  final int hintsUsed;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'levelNumber': levelNumber,
        'path': path
            .map((coord) => <int>[coord.row, coord.col])
            .toList(growable: false),
        'elapsedSeconds': elapsedSeconds,
        'hintsUsed': hintsUsed,
      };

  String encodePathJson() => jsonEncode(
        path
            .map((coord) => <int>[coord.row, coord.col])
            .toList(growable: false),
      );

  /// Safely decodes a serialized `[[row, col], ...]` JSON array.
  /// Returns `null` if malformed or empty.
  static List<GridCoord>? decodePathJson(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      return _parseCoordList(decoded);
    } catch (_) {
      return null;
    }
  }

  /// Safely decodes an [InProgressSnapshot] from JSON map or JSON string.
  /// Returns `null` on any malformed, negative, or out-of-range value.
  static InProgressSnapshot? tryFromJson(Object? raw) {
    try {
      final Object? decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map<Object?, Object?>) {
        return null;
      }
      final levelNumber = decoded['levelNumber'];
      final elapsedSeconds = decoded['elapsedSeconds'];
      final hintsUsed = decoded['hintsUsed'];
      final path = _parseCoordList(decoded['path']);

      if (levelNumber is! int ||
          levelNumber < 1 ||
          elapsedSeconds is! int ||
          elapsedSeconds < 0 ||
          hintsUsed is! int ||
          hintsUsed < 0 ||
          path == null ||
          path.isEmpty) {
        return null;
      }

      return InProgressSnapshot(
        levelNumber: levelNumber,
        path: path,
        elapsedSeconds: elapsedSeconds,
        hintsUsed: hintsUsed,
      );
    } catch (_) {
      return null;
    }
  }

  static List<GridCoord>? _parseCoordList(Object? raw) {
    if (raw is! List<Object?> || raw.isEmpty) {
      return null;
    }
    final result = <GridCoord>[];
    for (final item in raw) {
      if (item is! List<Object?> || item.length != 2) {
        return null;
      }
      final r = item[0];
      final c = item[1];
      if (r is! int || c is! int || r < 0 || c < 0) {
        return null;
      }
      result.add(GridCoord(r, c));
    }
    return result;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InProgressSnapshot &&
          levelNumber == other.levelNumber &&
          elapsedSeconds == other.elapsedSeconds &&
          hintsUsed == other.hintsUsed &&
          listEquals(path, other.path);

  @override
  int get hashCode => Object.hash(
        levelNumber,
        elapsedSeconds,
        hintsUsed,
        Object.hashAll(path),
      );

  @override
  String toString() =>
      'InProgressSnapshot(level=$levelNumber, len=${path.length}, '
      'elapsed=${elapsedSeconds}s, hints=$hintsUsed)';
}

/// Persisted user saga progress, mid-level resume snapshot, and settings.
@immutable
class LevelProgress {
  static const int defaultTotalLevels = 500;

  LevelProgress({
    int currentLevel = 1,
    int highestUnlockedLevel = 1,
    Set<int> completedLevels = const <int>{},
    Map<int, int> bestTimesSeconds = const <int, int>{},
    Map<int, int> bestHintsUsed = const <int, int>{},
    this.inProgress,
    this.soundEnabled = true,
    this.hapticsEnabled = true,
  })  : currentLevel = currentLevel < 1 ? 1 : currentLevel,
        highestUnlockedLevel =
            highestUnlockedLevel < 1 ? 1 : highestUnlockedLevel,
        completedLevels = UnmodifiableSetView<int>(
          <int>{for (final n in completedLevels) if (n > 0) n},
        ),
        bestTimesSeconds = UnmodifiableMapView<int, int>(
          <int, int>{
            for (final entry in bestTimesSeconds.entries)
              if (entry.key > 0 && entry.value >= 0) entry.key: entry.value,
          },
        ),
        bestHintsUsed = UnmodifiableMapView<int, int>(
          <int, int>{
            for (final entry in bestHintsUsed.entries)
              if (entry.key > 0 && entry.value >= 0) entry.key: entry.value,
          },
        );

  final int currentLevel;
  final int highestUnlockedLevel;
  final Set<int> completedLevels;
  final Map<int, int> bestTimesSeconds;
  final Map<int, int> bestHintsUsed;
  final InProgressSnapshot? inProgress;
  final bool soundEnabled;
  final bool hapticsEnabled;

  int get completedCount => completedLevels.length;

  int completedCountInRange(int totalLevels) {
    if (totalLevels <= 0) return 0;
    var count = 0;
    for (final n in completedLevels) {
      if (n >= 1 && n <= totalLevels) {
        count++;
      }
    }
    return count;
  }

  bool isLevelCompleted(int levelNumber) =>
      completedLevels.contains(levelNumber);

  /// Computes the monotonic highest unlocked level within `1..totalLevels`,
  /// ignoring corrupted out-of-range completed entries.
  int effectiveHighestUnlocked({int totalLevels = defaultTotalLevels}) {
    if (totalLevels <= 0) {
      return 1;
    }
    var highest = highestUnlockedLevel.clamp(1, totalLevels);
    for (final completed in completedLevels) {
      if (completed < 1 || completed > totalLevels) {
        continue;
      }
      final candidate = math.min(totalLevels, completed + 1);
      if (candidate > highest) {
        highest = candidate;
      }
    }
    return highest;
  }

  bool isLevelUnlocked(
    int levelNumber, {
    int totalLevels = defaultTotalLevels,
  }) {
    if (levelNumber < 1 || levelNumber > totalLevels) {
      return false;
    }
    return levelNumber <= effectiveHighestUnlocked(totalLevels: totalLevels);
  }

  int? bestTimeForLevel(int levelNumber) => bestTimesSeconds[levelNumber];

  int? bestHintsForLevel(int levelNumber) => bestHintsUsed[levelNumber];

  LevelProgress copyWith({
    int? currentLevel,
    int? highestUnlockedLevel,
    Set<int>? completedLevels,
    Map<int, int>? bestTimesSeconds,
    Map<int, int>? bestHintsUsed,
    InProgressSnapshot? inProgress,
    bool clearInProgress = false,
    bool? soundEnabled,
    bool? hapticsEnabled,
  }) {
    return LevelProgress(
      currentLevel: currentLevel ?? this.currentLevel,
      highestUnlockedLevel: highestUnlockedLevel ?? this.highestUnlockedLevel,
      completedLevels: completedLevels ?? this.completedLevels,
      bestTimesSeconds: bestTimesSeconds ?? this.bestTimesSeconds,
      bestHintsUsed: bestHintsUsed ?? this.bestHintsUsed,
      inProgress: clearInProgress ? null : (inProgress ?? this.inProgress),
      soundEnabled: soundEnabled ?? this.soundEnabled,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LevelProgress &&
          currentLevel == other.currentLevel &&
          highestUnlockedLevel == other.highestUnlockedLevel &&
          setEquals(completedLevels, other.completedLevels) &&
          mapEquals(bestTimesSeconds, other.bestTimesSeconds) &&
          mapEquals(bestHintsUsed, other.bestHintsUsed) &&
          inProgress == other.inProgress &&
          soundEnabled == other.soundEnabled &&
          hapticsEnabled == other.hapticsEnabled;

  @override
  int get hashCode => Object.hash(
        currentLevel,
        highestUnlockedLevel,
        Object.hashAllUnordered(completedLevels),
        Object.hashAllUnordered(
          bestTimesSeconds.entries.map((e) => Object.hash(e.key, e.value)),
        ),
        Object.hashAllUnordered(
          bestHintsUsed.entries.map((e) => Object.hash(e.key, e.value)),
        ),
        inProgress,
        soundEnabled,
        hapticsEnabled,
      );
}
