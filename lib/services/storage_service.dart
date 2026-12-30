import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../models/puzzle_models.dart';

/// Snapshot of legacy v1 `SharedPreferences` progress used for one-time
/// migration into Nokto v2 SQLite (`nokto.db`) and Web v2 storage.
class LegacyV1Progress {
  const LegacyV1Progress({
    required this.completedLevels,
    required this.bestTimesSeconds,
    required this.soundEnabled,
    required this.hapticsEnabled,
  });

  final Set<int> completedLevels;
  final Map<int, int> bestTimesSeconds;
  final bool soundEnabled;
  final bool hapticsEnabled;

  bool get hasAnyData =>
      completedLevels.isNotEmpty ||
      bestTimesSeconds.isNotEmpty ||
      !soundEnabled ||
      !hapticsEnabled;
}

/// Persistence contract for Nokto Saga progress, mid-level resume state,
/// and audio/haptics preferences.
abstract class StorageService {
  Future<LevelProgress> loadProgress();

  Future<void> saveProgress(LevelProgress progress);

  Future<void> clear();

  Future<void> close() async {}
}

/// Persistent implementation backed by [SharedPreferences].
///
/// Used directly on Web (`kIsWeb`) and provides fault-tolerant legacy v1
/// preference reading for one-time SQLite migration on native platforms.
///
/// Serializes all reads, writes, and clears on a single FIFO queue and stores
/// v2 progress atomically in one JSON key (`nokto_progress_v2`), while keeping
/// seamless read fallback for earlier split `nokto_v2_*` and legacy v1 keys.
class SharedPreferencesStorageService implements StorageService {
  SharedPreferencesStorageService({SharedPreferences? preferences})
      : _injectedPreferences = preferences;

  // Atomic v2 JSON payload key.
  static const String _keyV2Atomic = 'nokto_progress_v2';

  // Earlier split v2 keys (supported on read/clear for seamless migration).
  static const String _keyV2CurrentLevel = 'nokto_v2_current_level';
  static const String _keyV2HighestUnlocked = 'nokto_v2_highest_unlocked';
  static const String _keyV2CompletedLevels = 'nokto_v2_completed_levels';
  static const String _keyV2BestTimes = 'nokto_v2_best_times';
  static const String _keyV2BestHints = 'nokto_v2_best_hints';
  static const String _keyV2InProgress = 'nokto_v2_in_progress';
  static const String _keyV2SoundEnabled = 'nokto_v2_sound_enabled';
  static const String _keyV2HapticsEnabled = 'nokto_v2_haptics_enabled';

  // Legacy v1 keys (Dots/Nokto 1.0.0)
  static const String legacyKeyCompletedCampaign =
      'dots_completed_campaign_levels';
  static const String legacyKeyBestTimes = 'dots_best_times_seconds';
  static const String legacyKeySoundEnabled = 'dots_sound_enabled';
  static const String legacyKeyHapticsEnabled = 'dots_haptics_enabled';

  final SharedPreferences? _injectedPreferences;
  Future<void> _opTail = Future<void>.value();

  Future<SharedPreferences> _getPrefs() async {
    return _injectedPreferences ?? SharedPreferences.getInstance();
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _opTail = _opTail.then((_) async {
      try {
        final result = await action();
        if (!completer.isCompleted) {
          completer.complete(result);
        }
      } catch (error, stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      }
    });
    return completer.future;
  }

  /// Reads legacy v1 progress safely with per-key parsing isolation.
  ///
  /// Returns `null` when no legacy keys exist. Propagates platform errors from
  /// opening [SharedPreferences] so callers (such as [SqliteStorageService]
  /// one-time migration) can distinguish "absent" from "transient read error".
  static Future<LegacyV1Progress?> readLegacyV1FromPrefs({
    SharedPreferences? preferences,
  }) async {
    final prefs = preferences ?? await SharedPreferences.getInstance();

    final hasLegacyKey = prefs.containsKey(legacyKeyCompletedCampaign) ||
        prefs.containsKey(legacyKeyBestTimes) ||
        prefs.containsKey(legacyKeySoundEnabled) ||
        prefs.containsKey(legacyKeyHapticsEnabled);
    if (!hasLegacyKey) {
      return null;
    }

    final completed = _readPositiveIntSet(prefs, legacyKeyCompletedCampaign);
    final bestTimes = _readIntMap(prefs, legacyKeyBestTimes);
    final sound = _readBool(prefs, legacyKeySoundEnabled, defaultValue: true);
    final haptics =
        _readBool(prefs, legacyKeyHapticsEnabled, defaultValue: true);

    return LegacyV1Progress(
      completedLevels: completed,
      bestTimesSeconds: bestTimes,
      soundEnabled: sound,
      hapticsEnabled: haptics,
    );
  }

  @override
  Future<LevelProgress> loadProgress() {
    return _enqueue<LevelProgress>(() async {
      final SharedPreferences prefs;
      try {
        prefs = await _getPrefs();
      } catch (_) {
        return LevelProgress();
      }

      // 1. Primary path: single atomic v2 JSON payload.
      final atomic = _readAtomicV2(prefs);
      if (atomic != null) {
        return atomic;
      }

      // 2. Fallback: read any split v2 keys AND legacy v1 keys, merging so a
      //    partial v2 write can never discard prior v1 progress.
      final hasSplitV2 = prefs.containsKey(_keyV2CurrentLevel) ||
          prefs.containsKey(_keyV2HighestUnlocked) ||
          prefs.containsKey(_keyV2CompletedLevels) ||
          prefs.containsKey(_keyV2BestTimes) ||
          prefs.containsKey(_keyV2BestHints) ||
          prefs.containsKey(_keyV2InProgress) ||
          prefs.containsKey(_keyV2SoundEnabled) ||
          prefs.containsKey(_keyV2HapticsEnabled);

      LegacyV1Progress? legacy;
      try {
        legacy = await readLegacyV1FromPrefs(preferences: prefs);
      } catch (_) {
        legacy = null;
      }

      if (!hasSplitV2) {
        if (legacy != null) {
          return _fromLegacy(legacy);
        }
        return LevelProgress();
      }

      final completed = _readPositiveIntSet(prefs, _keyV2CompletedLevels);
      final bestTimes = _readIntMap(prefs, _keyV2BestTimes);
      final bestHints = _readIntMap(prefs, _keyV2BestHints);
      var currentLevel =
          _readPositiveInt(prefs, _keyV2CurrentLevel, fallback: 1);
      var highestUnlocked =
          _readPositiveInt(prefs, _keyV2HighestUnlocked, fallback: 1);
      final inProgress = _readInProgress(prefs);
      var sound = _readBool(
        prefs,
        _keyV2SoundEnabled,
        defaultValue: legacy?.soundEnabled ?? true,
      );
      var haptics = _readBool(
        prefs,
        _keyV2HapticsEnabled,
        defaultValue: legacy?.hapticsEnabled ?? true,
      );

      if (legacy != null) {
        completed.addAll(legacy.completedLevels);
        for (final entry in legacy.bestTimesSeconds.entries) {
          final existing = bestTimes[entry.key];
          if (existing == null || entry.value < existing) {
            bestTimes[entry.key] = entry.value;
          }
        }
        final legacyUnlocked = _computeHighestUnlocked(legacy.completedLevels);
        if (legacyUnlocked > highestUnlocked) {
          highestUnlocked = legacyUnlocked;
        }
        if (!prefs.containsKey(_keyV2CurrentLevel) &&
            legacyUnlocked > currentLevel) {
          currentLevel = legacyUnlocked;
        }
        if (!prefs.containsKey(_keyV2SoundEnabled)) {
          sound = legacy.soundEnabled;
        }
        if (!prefs.containsKey(_keyV2HapticsEnabled)) {
          haptics = legacy.hapticsEnabled;
        }
      }

      return LevelProgress(
        currentLevel: currentLevel,
        highestUnlockedLevel: highestUnlocked,
        completedLevels: completed,
        bestTimesSeconds: bestTimes,
        bestHintsUsed: bestHints,
        inProgress: inProgress,
        soundEnabled: sound,
        hapticsEnabled: haptics,
      );
    });
  }

  static LevelProgress? _readAtomicV2(SharedPreferences prefs) {
    try {
      final raw = prefs.get(_keyV2Atomic);
      if (raw is! String || raw.isEmpty) {
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<Object?, Object?>) {
        return null;
      }

      final rawCurrent = decoded['currentLevel'];
      final currentLevel =
          rawCurrent is int && rawCurrent >= 1 ? rawCurrent : 1;

      final rawHighest = decoded['highestUnlockedLevel'];
      final highestUnlocked =
          rawHighest is int && rawHighest >= 1 ? rawHighest : 1;

      final completed = _parsePositiveIntSet(decoded['completedLevels']);
      final bestTimes = _parseIntMap(decoded['bestTimesSeconds']);
      final bestHints = _parseIntMap(decoded['bestHintsUsed']);
      final inProgress = InProgressSnapshot.tryFromJson(decoded['inProgress']);

      final rawSound = decoded['soundEnabled'];
      final soundEnabled = rawSound is bool ? rawSound : true;
      final rawHaptics = decoded['hapticsEnabled'];
      final hapticsEnabled = rawHaptics is bool ? rawHaptics : true;

      return LevelProgress(
        currentLevel: currentLevel,
        highestUnlockedLevel: highestUnlocked,
        completedLevels: completed,
        bestTimesSeconds: bestTimes,
        bestHintsUsed: bestHints,
        inProgress: inProgress,
        soundEnabled: soundEnabled,
        hapticsEnabled: hapticsEnabled,
      );
    } catch (_) {
      return null;
    }
  }

  static int _computeHighestUnlocked(Set<int> completedLevels) {
    var highestUnlocked = 1;
    for (final levelNum in completedLevels) {
      if (levelNum >= 1 && levelNum <= LevelProgress.defaultTotalLevels) {
        highestUnlocked = math.max(
          highestUnlocked,
          math.min(LevelProgress.defaultTotalLevels, levelNum + 1),
        );
      }
    }
    return highestUnlocked;
  }

  static LevelProgress _fromLegacy(LegacyV1Progress legacy) {
    final highestUnlocked = _computeHighestUnlocked(legacy.completedLevels);
    return LevelProgress(
      currentLevel: highestUnlocked,
      highestUnlockedLevel: highestUnlocked,
      completedLevels: legacy.completedLevels,
      bestTimesSeconds: legacy.bestTimesSeconds,
      soundEnabled: legacy.soundEnabled,
      hapticsEnabled: legacy.hapticsEnabled,
    );
  }

  static Set<int> _parsePositiveIntSet(Object? raw) {
    final result = <int>{};
    if (raw is List<Object?>) {
      for (final item in raw) {
        final parsed = item is int
            ? item
            : item is String
                ? int.tryParse(item)
                : null;
        if (parsed != null && parsed > 0) {
          result.add(parsed);
        }
      }
    }
    return result;
  }

  static Map<int, int> _parseIntMap(Object? raw) {
    final result = <int, int>{};
    if (raw is Map<Object?, Object?>) {
      for (final entry in raw.entries) {
        final k = entry.key;
        final v = entry.value;
        final levelNum = k is int
            ? k
            : k is String
                ? int.tryParse(k)
                : null;
        if (levelNum != null && levelNum > 0 && v is int && v >= 0) {
          result[levelNum] = v;
        }
      }
    }
    return result;
  }

  static Set<int> _readPositiveIntSet(SharedPreferences prefs, String key) {
    try {
      return _parsePositiveIntSet(prefs.get(key));
    } catch (_) {
      return <int>{};
    }
  }

  static Map<int, int> _readIntMap(SharedPreferences prefs, String key) {
    try {
      final raw = prefs.get(key);
      if (raw is String && raw.isNotEmpty) {
        return _parseIntMap(jsonDecode(raw));
      }
    } catch (_) {}
    return <int, int>{};
  }

  static int _readPositiveInt(
    SharedPreferences prefs,
    String key, {
    required int fallback,
  }) {
    try {
      final raw = prefs.get(key);
      if (raw is int && raw >= 1) {
        return raw;
      }
    } catch (_) {}
    return fallback;
  }

  static bool _readBool(
    SharedPreferences prefs,
    String key, {
    required bool defaultValue,
  }) {
    try {
      final raw = prefs.get(key);
      if (raw is bool) {
        return raw;
      }
    } catch (_) {}
    return defaultValue;
  }

  static InProgressSnapshot? _readInProgress(SharedPreferences prefs) {
    try {
      final raw = prefs.get(_keyV2InProgress);
      if (raw is String && raw.isNotEmpty) {
        return InProgressSnapshot.tryFromJson(raw);
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<void> saveProgress(LevelProgress progress) {
    return _enqueue<void>(() async {
      final prefs = await _getPrefs();

      final completedList = progress.completedLevels
          .where((e) => e > 0)
          .toList()
        ..sort();

      final encodedTimes = <String, int>{
        for (final entry in progress.bestTimesSeconds.entries)
          if (entry.key > 0 && entry.value >= 0)
            entry.key.toString(): entry.value,
      };

      final encodedHints = <String, int>{
        for (final entry in progress.bestHintsUsed.entries)
          if (entry.key > 0 && entry.value >= 0)
            entry.key.toString(): entry.value,
      };

      final payload = <String, Object?>{
        'v': 2,
        'currentLevel': progress.currentLevel,
        'highestUnlockedLevel': progress.highestUnlockedLevel,
        'completedLevels': completedList,
        'bestTimesSeconds': encodedTimes,
        'bestHintsUsed': encodedHints,
        'inProgress': progress.inProgress?.toJson(),
        'soundEnabled': progress.soundEnabled,
        'hapticsEnabled': progress.hapticsEnabled,
      };

      await prefs.setString(_keyV2Atomic, jsonEncode(payload));
    });
  }

  @override
  Future<void> clear() {
    return _enqueue<void>(() async {
      final prefs = await _getPrefs();
      await prefs.remove(_keyV2Atomic);
      await prefs.remove(_keyV2CurrentLevel);
      await prefs.remove(_keyV2HighestUnlocked);
      await prefs.remove(_keyV2CompletedLevels);
      await prefs.remove(_keyV2BestTimes);
      await prefs.remove(_keyV2BestHints);
      await prefs.remove(_keyV2InProgress);
      await prefs.remove(_keyV2SoundEnabled);
      await prefs.remove(_keyV2HapticsEnabled);
      await prefs.remove(legacyKeyCompletedCampaign);
      await prefs.remove(legacyKeyBestTimes);
      await prefs.remove(legacyKeySoundEnabled);
      await prefs.remove(legacyKeyHapticsEnabled);
    });
  }

  @override
  Future<void> close() async {}
}

/// Fast, deterministic in-memory storage for unit & widget tests.
class InMemoryStorageService implements StorageService {
  InMemoryStorageService([LevelProgress? initial])
      : _progress = initial ?? LevelProgress();

  LevelProgress _progress;

  @override
  Future<LevelProgress> loadProgress() async => _progress;

  @override
  Future<void> saveProgress(LevelProgress progress) async {
    _progress = progress;
  }

  @override
  Future<void> clear() async {
    _progress = LevelProgress();
  }

  @override
  Future<void> close() async {}
}
