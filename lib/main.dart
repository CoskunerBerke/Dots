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
  final StorageService storage = createDefaultStorageService();
  final LevelProgress initialProgress = await storage.loadProgress();

  runApp(
    DotsApp(
      repository: repository,
      storage: storage,
      initialProgress: initialProgress,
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
