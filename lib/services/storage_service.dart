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
class SharedPreferencesStorageService implements StorageService {
  SharedPreferencesStorageService({SharedPreferences? preferences})
      : _injectedPreferences = preferences;

  static const String _keyCompletedCampaign = 'dots_completed_campaign_levels';
  static const String _keyBestTimes = 'dots_best_times_seconds';
  static const String _keyEndlessCompleted = 'dots_endless_completed_count';
  static const String _keySoundEnabled = 'dots_sound_enabled';
  static const String _keyHapticsEnabled = 'dots_haptics_enabled';

  final SharedPreferences? _injectedPreferences;

  Future<SharedPreferences> _getPrefs() async {
    return _injectedPreferences ?? SharedPreferences.getInstance();
  }

  @override
  Future<LevelProgress> loadProgress() async {
    try {
      final prefs = await _getPrefs();

      final completedStrings =
          prefs.getStringList(_keyCompletedCampaign) ?? const <String>[];
      final completed = <int>{};
      for (final raw in completedStrings) {
        final parsed = int.tryParse(raw);
        if (parsed != null && parsed > 0) {
          completed.add(parsed);
        }
      }

      final bestTimes = <int, int>{};
      final rawBestTimes = prefs.getString(_keyBestTimes);
      if (rawBestTimes != null && rawBestTimes.isNotEmpty) {
        final decoded = jsonDecode(rawBestTimes);
        if (decoded is Map<String, dynamic>) {
          for (final entry in decoded.entries) {
            final levelNum = int.tryParse(entry.key);
            final seconds = entry.value;
            if (levelNum != null && seconds is int && seconds >= 0) {
              bestTimes[levelNum] = seconds;
            }
          }
        }
      }

      final endlessCount = prefs.getInt(_keyEndlessCompleted) ?? 0;
      final soundEnabled = prefs.getBool(_keySoundEnabled) ?? true;
      final hapticsEnabled = prefs.getBool(_keyHapticsEnabled) ?? true;

      return LevelProgress(
        completedCampaignLevels: completed,
        bestTimesSeconds: bestTimes,
        endlessCompletedCount: endlessCount < 0 ? 0 : endlessCount,
        soundEnabled: soundEnabled,
        hapticsEnabled: hapticsEnabled,
      );
    } catch (_) {
      return LevelProgress();
    }
  }

  @override
  Future<void> saveProgress(LevelProgress progress) async {
    final prefs = await _getPrefs();

    final completedList = progress.completedCampaignLevels.toList()..sort();
    await prefs.setStringList(
      _keyCompletedCampaign,
      completedList.map((e) => e.toString()).toList(growable: false),
    );

    final encodedTimes = <String, int>{
      for (final entry in progress.bestTimesSeconds.entries)
        entry.key.toString(): entry.value,
    };
    await prefs.setString(_keyBestTimes, jsonEncode(encodedTimes));
    await prefs.setInt(_keyEndlessCompleted, progress.endlessCompletedCount);
    await prefs.setBool(_keySoundEnabled, progress.soundEnabled);
    await prefs.setBool(_keyHapticsEnabled, progress.hapticsEnabled);
  }

  @override
  Future<void> clear() async {
    final prefs = await _getPrefs();
    await prefs.remove(_keyCompletedCampaign);
    await prefs.remove(_keyBestTimes);
    await prefs.remove(_keyEndlessCompleted);
    await prefs.remove(_keySoundEnabled);
    await prefs.remove(_keyHapticsEnabled);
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
