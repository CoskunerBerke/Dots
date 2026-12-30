import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'audio/sound_engine.dart';
import 'engine/game_controller.dart';
import 'levels/saga_level_repository.dart';
import 'models/puzzle_models.dart';
import 'screens/game_screen.dart';
import 'services/storage_factory.dart';
import 'services/storage_service.dart';
import 'theme/dots_theme.dart';

/// Result of safely bootstrapping persisted progress before [runApp].
@immutable
class StartupStorageBootstrap {
  const StartupStorageBootstrap({
    required this.storage,
    required this.initialProgress,
    required this.usedFallbackStorage,
  });

  final StorageService storage;
  final LevelProgress initialProgress;
  final bool usedFallbackStorage;
}

/// Safely hydrates persisted progress during app startup with a bounded
/// timeout. If the underlying database/storage throws or hangs, closes the
/// failing handle and returns an isolated [InMemoryStorageService] so the app
/// always boots cleanly WITHOUT overwriting unreadable user data on disk.
Future<StartupStorageBootstrap> bootstrapStartupStorage(
  StorageService primaryStorage, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  try {
    final LevelProgress loaded =
        await primaryStorage.loadProgress().timeout(timeout);
    return StartupStorageBootstrap(
      storage: primaryStorage,
      initialProgress: loaded,
      usedFallbackStorage: false,
    );
  } on TimeoutException {
    // Never block startup awaiting close() behind a hung I/O queue.
    unawaited(primaryStorage.close().catchError((Object _) {}));
    return StartupStorageBootstrap(
      storage: InMemoryStorageService(),
      initialProgress: LevelProgress(),
      usedFallbackStorage: true,
    );
  } catch (_) {
    try {
      await primaryStorage.close().timeout(const Duration(seconds: 1));
    } catch (_) {
      // Ignore secondary cleanup errors on a failing storage handle.
    }
    return StartupStorageBootstrap(
      storage: InMemoryStorageService(),
      initialProgress: LevelProgress(),
      usedFallbackStorage: true,
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  // Pre-load the 500-level dataset and persisted SQLite/Web progress BEFORE
  // runApp so reopening Nokto after force-close or device reboot starts
  // directly on the player's saved level & mid-level cell with zero flash.
  final SagaLevelRepository repository =
      await SagaLevelRepository.loadFromAssets();
  final StartupStorageBootstrap bootstrap =
      await bootstrapStartupStorage(createDefaultStorageService());

  runApp(
    DotsApp(
      repository: repository,
      storage: bootstrap.storage,
      initialProgress: bootstrap.initialProgress,
    ),
  );
}

/// Root Flutter application for Nokto by Connect Games — opens with a brief,
/// sunlit animated Connect Games studio splash straight onto the playable
/// 1 → 500 Saga board.
class DotsApp extends StatelessWidget {
  const DotsApp({
    super.key,
    this.repository,
    this.controller,
    this.storage,
    this.initialProgress,
    this.soundEngine,
    this.initialLevelNumber,
    this.autoStartTimer = true,
    this.enableAmbientAnimations = true,
    this.showStudioSplash = true,
  }) : assert(
          controller != null || repository != null,
          'Either controller or repository must be provided to DotsApp',
        );

  final SagaLevelRepository? repository;
  final GameController? controller;
  final StorageService? storage;
  final LevelProgress? initialProgress;
  final SoundEngine? soundEngine;
  final int? initialLevelNumber;
  final bool autoStartTimer;
  final bool enableAmbientAnimations;
  final bool showStudioSplash;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: DotsCopy.appTitle,
      debugShowCheckedModeBanner: false,
      theme: DotsTheme.light(),
      home: GameScreen(
        repository: repository,
        controller: controller,
        storage: storage,
        initialProgress: initialProgress,
        soundEngine: soundEngine,
        initialLevelNumber: initialLevelNumber,
        autoStartTimer: autoStartTimer,
        enableAmbientAnimations: enableAmbientAnimations,
        showStudioSplash: showStudioSplash,
      ),
    );
  }
}
