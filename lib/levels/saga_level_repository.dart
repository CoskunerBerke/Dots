import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../models/puzzle_models.dart';

/// Read-only O(1) repository for the 500 verified Nokto Saga levels.
class SagaLevelRepository {
  SagaLevelRepository._(List<PuzzleLevel> levels)
      : _levels = List<PuzzleLevel>.unmodifiable(levels),
        _maxCheckpointNumber = levels.fold<int>(
          0,
          (prev, level) => math.max(prev, level.maxNumber),
        );

  static const String defaultAssetPath = 'assets/levels/levels_500.json';
  static const int expectedSagaLevelCount = 500;

  final List<PuzzleLevel> _levels;
  final int _maxCheckpointNumber;

  /// Loads and validates the bundled 500-level JSON dataset once from assets.
  static Future<SagaLevelRepository> loadFromAssets({
    AssetBundle? bundle,
    String assetPath = defaultAssetPath,
    int? expectedCount = expectedSagaLevelCount,
  }) async {
    final assetBundle = bundle ?? rootBundle;
    final raw = await assetBundle.loadString(assetPath);
    return SagaLevelRepository.fromJsonString(
      raw,
      expectedCount: expectedCount,
    );
  }

  /// Parses and validates a Saga level dataset JSON string.
  factory SagaLevelRepository.fromJsonString(
    String rawJson, {
    int? expectedCount,
  }) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Saga level dataset root must be a JSON object');
    }

    final rawLevels = decoded['levels'];
    if (rawLevels is! List<Object?> || rawLevels.isEmpty) {
      throw const FormatException('Saga level dataset missing non-empty "levels" list');
    }

    final declaredCount = decoded['count'];
    if (declaredCount is int && declaredCount != rawLevels.length) {
      throw FormatException(
        'Saga dataset count mismatch: declared $declaredCount vs ${rawLevels.length}',
      );
    }
    if (expectedCount != null && rawLevels.length != expectedCount) {
      throw FormatException(
        'Expected $expectedCount saga levels, found ${rawLevels.length}',
      );
    }

    final parsed = <PuzzleLevel>[];
    for (var i = 0; i < rawLevels.length; i++) {
      final item = rawLevels[i];
      if (item is! Map<String, dynamic>) {
        throw FormatException('Level entry at index $i is not a JSON object');
      }
      final level = PuzzleLevel.fromCompactJson(item);
      if (level.levelNumber != i + 1) {
        throw FormatException(
          'Expected contiguous level number ${i + 1}, got ${level.levelNumber}',
        );
      }
      if (level.rows != level.cols || level.rows < 2 || level.rows > 7) {
        throw FormatException(
          'Level ${level.levelNumber} has unsupported board size ${level.rows}x${level.cols}',
        );
      }
      if (level.maxNumber < 2 || level.maxNumber > 16) {
        throw FormatException(
          'Level ${level.levelNumber} has unsupported checkpoint count ${level.maxNumber}',
        );
      }
      if (level.difficulty < 1 || level.difficulty > 100) {
        throw FormatException(
          'Level ${level.levelNumber} has out-of-range difficulty ${level.difficulty}',
        );
      }
      if (!level.isValidStructure) {
        throw FormatException(
          'Level ${level.levelNumber} failed Hamiltonian structure validation',
        );
      }
      parsed.add(level);
    }

    return SagaLevelRepository._(parsed);
  }

  /// Creates an in-memory repository from an explicit list of levels (ideal for
  /// fast unit and widget tests).
  factory SagaLevelRepository.fromLevels(List<PuzzleLevel> levels) {
    if (levels.isEmpty) {
      throw ArgumentError('levels must not be empty');
    }
    for (var i = 0; i < levels.length; i++) {
      if (levels[i].levelNumber != i + 1) {
        throw ArgumentError(
          'levels must be numbered contiguously 1..${levels.length} '
          '(index $i had levelNumber=${levels[i].levelNumber})',
        );
      }
    }
    return SagaLevelRepository._(levels);
  }

  int get totalLevels => _levels.length;

  int get maxCheckpointNumber => _maxCheckpointNumber;

  List<PuzzleLevel> get levels => _levels;

  /// O(1) lookup by 1-based [levelNumber] (`1..totalLevels`).
  PuzzleLevel levelByNumber(int levelNumber) {
    if (levelNumber < 1 || levelNumber > _levels.length) {
      throw RangeError.range(levelNumber, 1, _levels.length, 'levelNumber');
    }
    return _levels[levelNumber - 1];
  }

  /// Returns an unmodifiable slice for 1-based inclusive `[start, end]`,
  /// safely clamped to `1..totalLevels` (handy for paginated Saga Level Picker).
  List<PuzzleLevel> levelsInRange(int start, int end) {
    if (_levels.isEmpty || end < 1 || start > _levels.length || start > end) {
      return const <PuzzleLevel>[];
    }
    final clampedStart = math.max(1, start);
    final clampedEnd = math.min(_levels.length, end);
    return List<PuzzleLevel>.unmodifiable(
      _levels.sublist(clampedStart - 1, clampedEnd),
    );
  }
}
