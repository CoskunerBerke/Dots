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
class SharedPreferencesStorageService implements StorageService {
  SharedPreferencesStorageService({SharedPreferences? preferences})
      : _injectedPreferences = preferences;

  // v2 keys (full 1..500 Saga + mid-level resume snapshot)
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
  Future<void> _writeTail = Future<void>.value();

  Future<SharedPreferences> _getPrefs() async {
    return _injectedPreferences ?? SharedPreferences.getInstance();
  }

  Future<void> _enqueueWrite(Future<void> Function() action) {
    final next = _writeTail.then((_) => action(), onError: (_) => action());
    _writeTail = next.catchError((Object _) {});
    return next;
  }

  /// Reads legacy v1 progress safely with per-key isolation.
  /// Returns `null` if no legacy keys are present or prefs cannot be opened.
  static Future<LegacyV1Progress?> readLegacyV1FromPrefs({
    SharedPreferences? preferences,
  }) async {
    final SharedPreferences prefs;
    try {
      prefs = preferences ?? await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }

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
  Future<LevelProgress> loadProgress() async {
    final SharedPreferences prefs;
    try {
      prefs = await _getPrefs();
    } catch (_) {
      return LevelProgress();
    }

    final hasV2 = prefs.containsKey(_keyV2CurrentLevel) ||
        prefs.containsKey(_keyV2HighestUnlocked) ||
        prefs.containsKey(_keyV2CompletedLevels) ||
        prefs.containsKey(_keyV2BestTimes) ||
        prefs.containsKey(_keyV2BestHints) ||
        prefs.containsKey(_keyV2InProgress) ||
        prefs.containsKey(_keyV2SoundEnabled) ||
        prefs.containsKey(_keyV2HapticsEnabled);

    if (!hasV2) {
      final legacy = await readLegacyV1FromPrefs(preferences: prefs);
      if (legacy != null) {
        return _fromLegacy(legacy);
      }
      return LevelProgress();
    }

    final completed = _readPositiveIntSet(prefs, _keyV2CompletedLevels);
    final bestTimes = _readIntMap(prefs, _keyV2BestTimes);
    final bestHints = _readIntMap(prefs, _keyV2BestHints);
    final rawCurrent = _readPositiveInt(prefs, _keyV2CurrentLevel, fallback: 1);
    final rawHighest =
        _readPositiveInt(prefs, _keyV2HighestUnlocked, fallback: 1);
    final inProgress = _readInProgress(prefs);
    final sound = _readBool(prefs, _keyV2SoundEnabled, defaultValue: true);
    final haptics = _readBool(prefs, _keyV2HapticsEnabled, defaultValue: true);

    return LevelProgress(
      currentLevel: rawCurrent,
      highestUnlockedLevel: rawHighest,
      completedLevels: completed,
      bestTimesSeconds: bestTimes,
      bestHintsUsed: bestHints,
      inProgress: inProgress,
      soundEnabled: sound,
      hapticsEnabled: haptics,
    );
  }

  static LevelProgress _fromLegacy(LegacyV1Progress legacy) {
    var highestUnlocked = 1;
    for (final levelNum in legacy.completedLevels) {
      if (levelNum >= 1 && levelNum <= LevelProgress.defaultTotalLevels) {
        highestUnlocked = math.max(
          highestUnlocked,
          math.min(LevelProgress.defaultTotalLevels, levelNum + 1),
        );
      }
    }
    return LevelProgress(
      currentLevel: highestUnlocked,
      highestUnlockedLevel: highestUnlocked,
      completedLevels: legacy.completedLevels,
      bestTimesSeconds: legacy.bestTimesSeconds,
      soundEnabled: legacy.soundEnabled,
      hapticsEnabled: legacy.hapticsEnabled,
    );
  }

  static Set<int> _readPositiveIntSet(SharedPreferences prefs, String key) {
    final result = <int>{};
    try {
      final raw = prefs.get(key);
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
    } catch (_) {
      // Ignore corrupt key without affecting other persisted fields.
    }
    return result;
  }

  static Map<int, int> _readIntMap(SharedPreferences prefs, String key) {
    final result = <int, int>{};
    try {
      final raw = prefs.get(key);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<Object?, Object?>) {
          for (final entry in decoded.entries) {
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
      }
    } catch (_) {
      // Ignore malformed JSON without wiping valid fields.
    }
    return result;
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
    return _enqueueWrite(() async {
      final prefs = await _getPrefs();

      await prefs.setInt(_keyV2CurrentLevel, progress.currentLevel);
      await prefs.setInt(_keyV2HighestUnlocked, progress.highestUnlockedLevel);

      final completedList = progress.completedLevels
          .where((e) => e > 0)
          .toList()
        ..sort();
      await prefs.setStringList(
        _keyV2CompletedLevels,
        completedList.map((e) => e.toString()).toList(growable: false),
      );

      final encodedTimes = <String, int>{
        for (final entry in progress.bestTimesSeconds.entries)
          if (entry.key > 0 && entry.value >= 0)
            entry.key.toString(): entry.value,
      };
      await prefs.setString(_keyV2BestTimes, jsonEncode(encodedTimes));

      final encodedHints = <String, int>{
        for (final entry in progress.bestHintsUsed.entries)
          if (entry.key > 0 && entry.value >= 0)
            entry.key.toString(): entry.value,
      };
      await prefs.setString(_keyV2BestHints, jsonEncode(encodedHints));

      final snap = progress.inProgress;
      if (snap != null) {
        await prefs.setString(_keyV2InProgress, jsonEncode(snap.toJson()));
      } else {
        await prefs.remove(_keyV2InProgress);
      }

      await prefs.setBool(_keyV2SoundEnabled, progress.soundEnabled);
      await prefs.setBool(_keyV2HapticsEnabled, progress.hapticsEnabled);
    });
  }

  @override
  Future<void> clear() {
    return _enqueueWrite(() async {
      final prefs = await _getPrefs();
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
