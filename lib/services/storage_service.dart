import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/puzzle_models.dart';

/// Persistence contract for campaign completion, best times, endless count,
/// and audio/haptics preferences.
abstract class StorageService {
  Future<LevelProgress> loadProgress();

  Future<void> saveProgress(LevelProgress progress);

  Future<void> clear();
}

/// Persistent implementation backed by [SharedPreferences].
///
/// Reads each field with isolated type validation so a single corrupt key never
/// wipes valid progress, and serializes writes so concurrent calls cannot
/// interleave or persist stale snapshots out of order.
class SharedPreferencesStorageService implements StorageService {
  SharedPreferencesStorageService({SharedPreferences? preferences})
      : _injectedPreferences = preferences;

  static const String _keyCompletedCampaign = 'dots_completed_campaign_levels';
  static const String _keyBestTimes = 'dots_best_times_seconds';
  static const String _keyEndlessCompleted = 'dots_endless_completed_count';
  static const String _keySoundEnabled = 'dots_sound_enabled';
  static const String _keyHapticsEnabled = 'dots_haptics_enabled';

  final SharedPreferences? _injectedPreferences;
  Future<void> _writeTail = Future<void>.value();

  Future<SharedPreferences> _getPrefs() async {
    return _injectedPreferences ?? SharedPreferences.getInstance();
  }

  Future<void> _enqueueWrite(Future<void> Function() action) {
    final next = _writeTail.then((_) => action(), onError: (_) => action());
    // Ensure _writeTail never stays stuck in an error state for future writes.
    _writeTail = next.catchError((Object _) {});
    return next;
  }

  @override
  Future<LevelProgress> loadProgress() async {
    final SharedPreferences prefs;
    try {
      prefs = await _getPrefs();
    } catch (_) {
      return LevelProgress();
    }

    final completed = _readCompletedCampaignLevels(prefs);
    final bestTimes = _readBestTimes(prefs);
    final endlessCount = _readNonNegativeInt(prefs, _keyEndlessCompleted);
    final soundEnabled = _readBool(prefs, _keySoundEnabled, defaultValue: true);
    final hapticsEnabled =
        _readBool(prefs, _keyHapticsEnabled, defaultValue: true);

    return LevelProgress(
      completedCampaignLevels: completed,
      bestTimesSeconds: bestTimes,
      endlessCompletedCount: endlessCount,
      soundEnabled: soundEnabled,
      hapticsEnabled: hapticsEnabled,
    );
  }

  Set<int> _readCompletedCampaignLevels(SharedPreferences prefs) {
    final completed = <int>{};
    try {
      final raw = prefs.get(_keyCompletedCampaign);
      if (raw is List<Object?>) {
        for (final item in raw) {
          final parsed = item is int
              ? item
              : item is String
                  ? int.tryParse(item)
                  : null;
          if (parsed != null && parsed > 0) {
            completed.add(parsed);
          }
        }
      }
    } catch (_) {
      // Ignore corrupt key without affecting other persisted fields.
    }
    return completed;
  }

  Map<int, int> _readBestTimes(SharedPreferences prefs) {
    final bestTimes = <int, int>{};
    try {
      final raw = prefs.get(_keyBestTimes);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<Object?, Object?>) {
          for (final entry in decoded.entries) {
            final key = entry.key;
            final value = entry.value;
            final levelNum = key is int
                ? key
                : key is String
                    ? int.tryParse(key)
                    : null;
            if (levelNum != null &&
                levelNum > 0 &&
                value is int &&
                value >= 0) {
              bestTimes[levelNum] = value;
            }
          }
        }
      }
    } catch (_) {
      // Ignore malformed JSON without wiping valid fields.
    }
    return bestTimes;
  }

  int _readNonNegativeInt(SharedPreferences prefs, String key) {
    try {
      final raw = prefs.get(key);
      if (raw is int && raw >= 0) {
        return raw;
      }
    } catch (_) {
      // Ignore wrong-typed key.
    }
    return 0;
  }

  bool _readBool(
    SharedPreferences prefs,
    String key, {
    required bool defaultValue,
  }) {
    try {
      final raw = prefs.get(key);
      if (raw is bool) {
        return raw;
      }
    } catch (_) {
      // Ignore wrong-typed key.
    }
    return defaultValue;
  }

  @override
  Future<void> saveProgress(LevelProgress progress) {
    return _enqueueWrite(() async {
      final prefs = await _getPrefs();

      final completedList = progress.completedCampaignLevels
          .where((e) => e > 0)
          .toList()
        ..sort();
      await prefs.setStringList(
        _keyCompletedCampaign,
        completedList.map((e) => e.toString()).toList(growable: false),
      );

      final encodedTimes = <String, int>{
        for (final entry in progress.bestTimesSeconds.entries)
          if (entry.key > 0 && entry.value >= 0)
            entry.key.toString(): entry.value,
      };
      await prefs.setString(_keyBestTimes, jsonEncode(encodedTimes));
      await prefs.setInt(
        _keyEndlessCompleted,
        progress.endlessCompletedCount < 0 ? 0 : progress.endlessCompletedCount,
      );
      await prefs.setBool(_keySoundEnabled, progress.soundEnabled);
      await prefs.setBool(_keyHapticsEnabled, progress.hapticsEnabled);
    });
  }

  @override
  Future<void> clear() {
    return _enqueueWrite(() async {
      final prefs = await _getPrefs();
      await prefs.remove(_keyCompletedCampaign);
      await prefs.remove(_keyBestTimes);
      await prefs.remove(_keyEndlessCompleted);
      await prefs.remove(_keySoundEnabled);
      await prefs.remove(_keyHapticsEnabled);
    });
  }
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
}
