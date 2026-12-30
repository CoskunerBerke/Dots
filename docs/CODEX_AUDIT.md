# Dots — Codex Adversarial Audit Report

Audit tool: OpenAI Codex CLI (`codex exec -s read-only`, model `gpt-6.3-astra`, high reasoning) + independent line-by-line verification by `codex_auditor`.

---

## Phase 1: Core Engine, Solver, Hint Engine, Generator & Storage (`7b627e3`)

### Verified Clean / Sound
- **Hamiltonian Solver Pruning (`lib/engine/hamiltonian_solver.dart`)**: Degree-0, forced-degree-1, checkerboard parity, connectivity BFS, checkpoint ordering, and final-cell rules are mathematically sound on structurally valid levels. Differential verification against an exhaustive enumerator found **0 discrepancies** across all **1,376** legal campaign prefixes and **113,392** small-board prefixes. Worst-case DFS visits across all endpoint pairs on 3×3 / 4×4 / 5×5 boards are **17 / 122 / 2,147** (well below both the 6,000 generator budget and 200,000 hint budget).
- **Campaign Levels 1–10 (`lib/levels/campaign_levels.dart`)**: All 10 levels pass structural, adjacency, coverage, checkpoint-order, and parity validation. Exact solution counts: Levels 1–9 have **1** unique solution each; Level 10 has **2** valid solutions. *(Optional polish: Levels 5 and 8 have long forced corridors of 13 and 15 consecutive forced moves.)*
- **Backbite Path Generator (`lib/engine/level_generator.dart`)**: Backbite step logic preserves exact Hamiltonian path validity and `path`/`pos` bijection without rejection loops.
- **Value Models (`lib/models/puzzle_models.dart`)**: Immutability, defensive collection copying, equality, and unordered hash codes are sound.

### Verified Findings (Actionable)

#### HIGH
1. **H1 — `loadProgress()` hydration race overwrites newer progress**
   - **Location:** `lib/engine/game_controller.dart:128–147, 835–862`
   - **Root cause:** `loadProgress()` unconditionally replaces `_progress = loaded` after `await _storage.loadProgress()`. If a player completes a level or toggles sound/haptics before hydration completes, `_progress` (and subsequently disk storage) can lose either the newly earned progress or previously persisted levels.
   - **Fix:** Gate/merge hydration against any local mutations occurred before load completes (union completed levels, min best times, add endless completion deltas, preserve explicitly toggled sound/haptics).

2. **H2 — Unserialized concurrent progress saves can persist stale state**
   - **Location:** `lib/engine/game_controller.dart:135–147, 854–862`, `lib/services/storage_service.dart:80–98`
   - **Root cause:** `setSoundEnabled`, `setHapticsEnabled`, and `_recordWinProgress` each trigger uncoordinated `_safeSaveProgress()` calls across 5 separate awaited `SharedPreferences` writes. Out-of-order completion lets an older snapshot overwrite a newer one.
   - **Fix:** Serialize saves in `GameController` via a single write queue/coalescing loop (never letting one error jam later saves), and consider storing progress atomically as a single versioned JSON payload (with backward-compatible migration if needed).

3. **H3 — Single corrupt SharedPreferences key wipes ALL valid progress**
   - **Location:** `lib/services/storage_service.dart:35–77`, `lib/models/puzzle_models.dart:351–362`
   - **Root cause:** One outer `try/catch` wraps every preference read and `jsonDecode(rawBestTimes)` (line 52). Malformed JSON or a single wrong-typed key throws and discards all other valid fields (`completedCampaignLevels`, `endlessCompletedCount`, `soundEnabled`, `hapticsEnabled`). Additionally, line 57 accepts `levelNum <= 0` in `bestTimes`, and `highestUnlockedCampaignLevel` allows an out-of-range completed level (e.g. `999`) to unlock the whole campaign.
   - **Fix:** Read each key via `prefs.get(key)` with per-field type guards and an isolated `try/catch` around `jsonDecode`; require `levelNum > 0` in `bestTimes`; ignore entries outside `1..totalCampaignLevels` in `highestUnlockedCampaignLevel`.

4. **H4 — Mid-drag `undo()` / `reset()` / `requestHint()` / `tapCell()` corrupts stroke state**
   - **Location:** `lib/engine/game_controller.dart:273–281, 311–330, 411–536`
   - **Root cause:** `undo()`, `reset()`, `requestHint()`, and `tapCell()` mutate `_path` / `_undoStack` without resetting `_dragActive`, `_undoPushedInCurrentDrag`, and `_dragLastCoord`. Continuing a drag after `undo()` makes new moves un-undoable (`canUndo == false`), blocks re-entering the undone cell (stale `_dragLastCoord`), or merges post-reset/hint moves into the old stroke.
   - **Fix:** Add `_finishCurrentStroke()` (removing no-op snapshot + notifying if needed, then resetting `_dragActive = false`, `_undoPushedInCurrentDrag = false`, `_dragLastCoord = null`) and call it before `undo()`, `reset()`, `requestHint()`, and `tapCell()`. Also call `_ensureTimerStarted()` when `dragEnter()` activates an inactive drag (`lines 320–330`).

#### MEDIUM
5. **M1 — `HintEngine` ignores `hitBudget` during solve & binary search**
   - **Location:** `lib/engine/hint_engine.dart:25, 67–89, 94–135`
   - **Root cause:** Under a `maxNodes` budget, solvability is not monotonic (shorter prefixes have larger search trees and time out more easily than longer prefixes). Binary search sets `hiLen = mid - 1` on timeout, discarding solvable longer alternate prefixes (repro: `multiSolLevel` alternate dead-end with `maxNodes: 4`). Also `maxSteps` is added to `currentPath.length` without upper clamping (int overflow risk), and `canonicalMatchLen == 0` with empty `canonical` throws `RangeError` or keeps a wrong start cell.
   - **Fix:** Handle `attempt.hitBudget` distinctly from proven unsolvability; clamp `maxSteps` against remaining cells before slicing; guard empty `canonical` and wrong-start paths safely.

6. **M2 — `LevelGenerator` null-check crash (`bestPath!`) on elongated grids + budget-blind ambiguity scoring**
   - **Location:** `lib/engine/level_generator.dart:23–36, 86–98, 142–165, 302–335`, `lib/engine/hamiltonian_solver.dart:128–138`
   - **Root cause:**
     - `bestTurnScore = -1` leaves `bestPath == null` if all 4 Backbite candidates have negative `_turnQualityScore` (repro: `LevelGenerator.generate(rows: 2, cols: 40, seed: 26)` -> scores `-3, -27, -2, -2` -> null crash at `bestPath!`).
     - `countSolutions` hides `hitBudget`; `_selectBestCheckpoints` scores `solutions == 0` (timeout) as `30` (higher than 4–6 solutions' `14/10/6`) and awards truncated `solutions == 1` the full `120` unique bonus + early exit.
     - No upper grid size bound / `rows * cols` overflow check in `generate()`, and `2x2` defaults to 4/4 checkpoints (trivial).
   - **Fix:** Use `if (bestPath == null || score > bestTurnScore)`; add detailed solution count exposing `hitBudget` so only proven-exhaustive `count == 1 && !hitBudget` receives the unique bonus and timeouts are penalized; enforce safe max grid bounds before `rows * cols`; default `2x2` to 2–3 checkpoints.

7. **M3 — Post-dispose `notifyListeners()` and mutations in `GameController`**
   - **Location:** `lib/engine/game_controller.dart:135–176, 232–255, 273–536`
   - **Root cause:** `pauseTimer()`, `loadCampaignLevel()`, `startEndlessLevel()`, `setSoundEnabled()`, `setHapticsEnabled()`, and gameplay mutators do not check `_isDisposed`, throwing `FlutterError` if triggered during/after disposal (notably `pauseTimer()` from lifecycle observers).
   - **Fix:** Early-return on `_isDisposed` in public mutators and guard `notifyListeners()`.

8. **M4 — Timer undercounts elapsed time across pause/resume**
   - **Location:** `lib/engine/game_controller.dart:232–260, 835–848`
   - **Root cause:** Counting 1s periodic ticks discards sub-second progress on every pause/resume (e.g., 10× 900 ms intervals record `0s`).
   - **Fix:** Track accumulated `Duration` using a monotonic clock that works with `fake_async` (e.g., injectable `DateTime Function()? clock` or `package:clock`'s `clock.now()`), using the periodic timer only to refresh displayed whole seconds.

9. **M5 — Defensive layout checks & solver hardening**
   - **Location:** `lib/engine/hamiltonian_solver.dart:141–170, 322–354`
   - **Root cause:** Malformed `PuzzleLevel` with checkpoint value `0` aliases "no checkpoint" in `Int32List` (solver accepts a path that `isValidFullSolution` rejects), and out-of-bounds checkpoints cause `RangeError`/aliasing. Also BFS seeds all neighbors of `curr` instead of a single unvisited neighbor (weaker pruning, still sound), and `_stampCounter` can theoretically wrap `Int32List` at `0x7FFFFFFF`.
   - **Fix:** Validate layout bounds + distinct `1..maxNumber` checkpoints at solver entry (without requiring `canonicalSolution`); optionally seed BFS from one unvisited neighbor of `curr` and reset `bfsStamp` before `0x7FFFFFFF`.

#### LOW
10. **L1 — `endDrag()` drops no-op undo snapshot without calling `notifyListeners()`** (`lib/engine/game_controller.dart:90, 411–421`): `canUndo` can flip `true -> false` without updating UI listeners.
11. **L2 — `canReset` disagrees with `reset()` when a fresh-board hint is active** (`lib/engine/game_controller.dart:91, 479–498`): align `canReset` to `!_isCompleted && (_path.length > 1 || _activeHint != null)`.
12. **L3 — Straight 2-cell skip emits `blocked` instead of `wrongOrder`** (`lib/engine/game_controller.dart:395–402`): when midpoint is legal and target is an out-of-order checkpoint, emit `wrongOrder` for consistency with diagonal assist.

### Phase 1 Re-Verification (`a31708b` — PASSED)
- Verified every change in commit `a31708b` line-by-line across `game_controller.dart`, `hamiltonian_solver.dart`, `hint_engine.dart`, `level_generator.dart`, `puzzle_models.dart`, `storage_service.dart`, `pubspec.yaml`, and `test/engine/audit_regressions_test.dart`.
- All 10 findings (H1–H4, M1–M5, L1–L3) cleanly resolved with zero regressions.
- `flutter analyze`: **No issues found!**
- `flutter test`: **43/43 passed** (37 engine + 6 widget tests).

---

## Phase 2: Audio, UI, Gestures, Lifecycle & Platform Audit (`d73a685`)

Audit tool: OpenAI Codex CLI (`codex exec -s read-only`, model `gpt-6.3-astra`, high reasoning) + independent verification against `HEAD = d73a685`, `git status`, and installed `audioplayers 6.4.0` / `audioplayers_android 5.2.0` source.

### Verified Clean / Sound
- **WAV Generator & Assets (`scripts/generate_audio.py`, `assets/audio/*.wav`)**: All 22 files regenerated bit-for-bit identical (44.1 kHz, 16-bit mono PCM, zero clipping, exact zero endpoints, 565 KB total).
- **`AssetSource` Prefix (`lib/audio/sound_engine.dart`)**: Confirmed against `audioplayers 6.4.0` (`AudioCache` default prefix `'assets/'`) — `AssetSource('audio/...')` resolves cleanly on Android, iOS, and Web (`assets/assets/audio/...`).
- **Move Event Coverage & Haptic Timers**: All 10 `MoveEventType` values mapped; pending haptic timers cancelled on `dispose()` and re-check `hapticsEnabled`.
- **Single-Pointer Ownership & Post-`d73a685` Fixes**: Second touch cannot steal drag ownership; `LevelPickerSheet` & `HowToPlaySheet` double-pop route safety (`popUntil` + `_hasSelected`) and `ExcludeSemantics` on Victory overlay verified cleanly landed in `d73a685`.

### Verified Actionable Findings

#### CRITICAL
1. **C1 — Audio implementation & WAV assets are untracked in Git (`@audio_craft`)**
   - `git status --short` shows `?? assets/`, `?? lib/audio/`, `?? scripts/` (plus `?? docs/`). A clean checkout of `HEAD` fails to compile because `lib/main.dart`, `lib/screens/game_screen.dart`, `test/widget_test.dart`, and `pubspec.yaml` reference them.

#### HIGH
2. **P2-H1 — Android `SoundPool` voices go silent after pool reuse (`@audio_craft`, `lib/audio/sound_engine.dart:354-366`)**
   - Verified in installed `audioplayers_android-5.2.0/.../WrappedPlayer.kt:211-213`: `play()` only starts when `!playing`, and `SoundPool` has no completion callback. Skipping `stop()` for `PlayerMode.lowLatency` leaves reused voices marked `playing == true` → silence on repeat reuse.
3. **P2-H2 — Concurrent `play()` race on pooled `AudioPlayer` voices (`@audio_craft`, `lib/audio/sound_engine.dart:307-366`)**
   - `_acquirePoolPlayer()` rotates by index without tracking in-flight `play()` operations (`setPlayerMode`/`setVolume`/`setSource`/`_resume`), allowing bursts to overwrite an actively preparing voice.
4. **P2-H3 — Android `FramePositionUpdater` infinite per-frame polling leak (`@audio_craft`, `lib/audio/sound_engine.dart:312-333`)**
   - Verified in `audioplayers-6.4.0/lib/src/audioplayer.dart:168,274`: every `AudioPlayer` attaches a `FramePositionUpdater` by default that polls `getCurrentPosition()` every frame and never stops on `SoundPool`. Fix: set `player.positionUpdater = null;` on all SFX and celebration players.
5. **P2-H4 — Disposing `GameController` during pending `loadProgress()` can wipe saved disk progress (`@architect`, `lib/engine/game_controller.dart:180,1055-1071`)**
   - If a user toggles sound/haptics while `loadProgress()` is awaiting storage and then unmounts `GameScreen`, `_performLoadProgress()` returns early at line 180 (`if (_isDisposed) return;`) without merging `loaded`, after which `_drainSaveQueue()` wakes up and writes the unhydrated empty `_progress` to disk.
6. **P2-H5 — Guaranteed layout overflow in landscape viewports (`@ui_craft`, `lib/screens/game_screen.dart:352-463`)**
   - Single vertical Column requires ≥392.5 px (+ dock labels), overflowing `667×375`, `640×360`, and `568×320` landscape viewports (which iOS `Info.plist`, Android, and resizable Web allow).
7. **P2-H6 — Missing Android `INTERNET` permission for `google_fonts` runtime fetch on release builds (`@architect`, `android/app/src/main/AndroidManifest.xml`)**
   - Debug/profile manifests declare `INTERNET`, but `main/AndroidManifest.xml` does not; without bundled `.ttf` assets, fresh Android release installs throw when `google_fonts` attempts HTTP fetch.

#### MEDIUM / LOW
8. **P2-M1 — Audio init & mute/dispose async races + C5 step pitch off-by-one (`@audio_craft`, `lib/audio/sound_engine.dart:79-84,276-439`)**: cache a shared `_audioContextFuture`, re-check validity/generation after every `await`, stop active players on mute/dispose, and map first move (`pathLength == 2`) to `step_0.wav` (C5).
9. **P2-M2 — Board hit-test vs paint 2.4 px border mismatch & outer-edge deadzone (`@ui_craft`, `lib/widgets/puzzle_board.dart:498-581,810-818`)**: outer `Container` border (`1.2×2`) shrinks painted canvas below `_innerGridDimension`; corner deadzone rejects perimeter swipes along outer edges.
10. **P2-M3 — `TextPainter` cache thrashing on spring animations + reduced-motion hot ticker (`@ui_craft`, `lib/widgets/puzzle_board.dart:83-114,349-388,775-797,1329`, `ambient_sky_background.dart:29-47`)**: key cached numerals on unscaled size and apply `canvas.scale(scale)`; actually `.stop()` repeating `AnimationController`s under `MediaQuery.disableAnimationsOf(context)`; stop effect ticker once stationary pointer settles.
11. **P2-M4 — Hydration interaction guard, late `Yeni Rekor!`, campaign finale accuracy, Endless replay, sheet reentrancy (`@architect` + `@ui_craft`, `game_controller.dart`, `game_screen.dart`, `victory_overlay.dart`, `level_picker_sheet.dart`)**: add `GameController.replayCurrentLevel()` so Endless replay keeps `#N`; guard `_hydrateProgress()` against user level changes/open sheets; refresh `_previousBestTime` when `!isCompleted`; show finale copy only when all campaign levels are completed; guard sheet/victory button reentrancy and only resume timer if appropriate.
12. **P2-M5 — Small-screen/large-text overflow, stuck pressed keycap, duplicate blocked tap, metadata & a11y (`@ui_craft` + `@architect`)**: make `VictoryOverlay` scrollable, adapt `LevelPickerSheet` on narrow/large-text widths + filter valid campaign completed count, reset `_isPressed` in `TactileKeycapButton.didUpdateWidget`, avoid duplicate `tapCell` after `beginDragAt` already emitted an event, increment `_paintVersion++` on controller swap, unmount between loop iterations in `test/widget_test.dart`, expand HUD icon touch targets to ≥44 px, and update `web/index.html`, `web/manifest.json`, and `AndroidManifest.xml` (`Dots`, `#FCF6E6`, `lang="tr"`, Turkish description).

### Phase 2 Re-Verification (`2ab0868`, `b00ed97`, `92cd00e` — PASSED)
- Verified every commit line-by-line across engine, platform manifests, UI, and audio:
  - **`2ab0868` (`@architect`)**: Fixed P2-H4 (dispose during pending `loadProgress()` still merges disk progress; failed load never clobbers disk), added `replayCurrentLevel()` (P2-M4), added Android `INTERNET` permission + `Dots` label (P2-H6), updated `web/index.html` and `web/manifest.json` with `lang="tr"`, `Dots`, `#FCF6E6`, and Turkish metadata.
  - **`b00ed97` (`@ui_craft`)**: Fixed P2-H5 (responsive 2-column landscape layout, zero overflow on `667×375`, `640×360`, `568×320`), P2-M2 (exact `_framePadding + _frameBorderWidth` hit-test inset + interior-only corner deadzone), P2-M3 (base-quantized `TextPainter` + `canvas.scale`, static victory spring, reduced-motion controller stop, stationary-pointer ticker stop), P2-M4 (hydration interaction guard, live `_snapshotPreviousBest`, true all-campaign finale check, `replayCurrentLevel()`, sheet/victory reentrancy guards), P2-M5 (scrollable `VictoryOverlay`, 1-column narrow/large-text `LevelPickerSheet`, `TactileKeycapButton.didUpdateWidget` press reset, duplicate blocked-tap fix, `44×44` HUD targets, clean test unmounting).
  - **`92cd00e` (`@audio_craft`)**: Fixed C1 (committed all 24 audio files: `scripts/generate_audio.py`, 22 WAVs in `assets/audio/`, `lib/audio/sound_engine.dart`), P2-H1 (always `stop()` played voices including Android `SoundPool`), P2-H2 (`_PoolVoice` idle-first selection + per-voice `serialChain` & `generation`), P2-H3 (`player.positionUpdater = null`), P2-M1 (single-flight `_audioContextFuture`, `_playbackGeneration` checks before/after every `await`, immediate mute/dispose stop, C5 start `stepIndexForPathLength(2) == 0`).
- **Git clean-checkout check (`git status --short`)**: All source, asset, test, and platform files committed (only `docs/` remains untracked).
- **`flutter analyze`**: **No issues found!**
- **`flutter test`**: **48/48 passed!**
- **`flutter build web --no-tree-shake-icons`**: Verified clean compilation at `HEAD` (`92cd00e`).

---

## Phase 3: Store Release, Branding, iOS/Android Platform, CI/CD & Studio Splash Audit (`2ae7da6`, `35dea7f`, `e3d59ed`)

Audit tool: OpenAI Codex CLI (`codex exec -s read-only`, model `gpt-6.3-astra`, high reasoning) + independent Gradle/Flutter SDK/Web search verification at `HEAD = e3d59ed`.

### Verified Clean / Sound
- **Xcode Project (`ios/Runner.xcodeproj/project.pbxproj`)**: All 56 objects balanced & valid; `PrivacyInfo.xcprivacy` reference chain complete (`PBXFileReference`, `PBXBuildFile`, Runner group, `PBXResourcesBuildPhase`); `com.connectgames.dots` across all configs; zero `com.dotsgame` remnants.
- **Apple Privacy Manifest (`ios/Runner/PrivacyInfo.xcprivacy`)**: Valid plist with `NSPrivacyTracking = false`, empty data/tracking arrays, `NSPrivacyAccessedAPICategoryUserDefaults` (`CA92.1`). Verified `shared_preferences_foundation`, `audioplayers_darwin`, and `path_provider_foundation` require no extra categories.
- **iOS Icons & Launch Screen**: All 19 `AppIcon.appiconset` slots (15 PNGs) verified opaque `RGB` (zero alpha) at exact pixel dimensions; `LaunchScreen.storyboard` exact sRGB `#FCF6E6`, `LaunchImage` transparent 1×1.
- **Offline Bundled Fonts (`assets/fonts/`, `lib/theme/dots_theme.dart`, `pubspec.yaml`)**: All 8 static `.ttf` weights (`Fredoka` 400–700, `Nunito` 400/600/700/800) verified with exact `OS/2.usWeightClass`, `Nunito` first in `Fredoka` fallback covering all Turkish glyphs (`Ğ/ğ/Ş/ş/İ/ı/Ö/ö/Ü/ü/Ç/ç`); `google_fonts` completely removed.
- **Web DDC Guard & Branding Assets**: `web/index.html` DDC guard from `2ae7da6` intact and Node.js-tested; all Web icons and branding masters (`dots_app_icon_1024.png` 1024×1024 RGB, `connect_games_logo.png` 647×370 RGBA) match `build/web/assets/`.
- **Codemagic YAML Schema**: Passed official Codemagic draft-7 JSON schema validation (0 schema errors) and bash syntax validation across all 9 script blocks.

### Verified Actionable Findings

#### CRITICAL / HIGH
1. **P3-C1 — Android `compileSdk`/`targetSdk = 34` + legacy AGP 7.3.0 / Kotlin 1.7.10 (`@architect`, `android/app/build.gradle`, `android/settings.gradle`, `android/gradle/wrapper/gradle-wrapper.properties`)**
   - `flutter.compileSdkVersion`/`targetSdkVersion` resolve to `34` on Flutter 3.24.0; Google Play requires **API 36** for new apps (effective Aug 31, 2026), `audioplayers_android 5.2.0` requests `compileSdk 35`, and `shared_preferences_android` pulls `androidx.datastore:1.1.3` (Java 11+ / modern Kotlin).
2. **P3-H1 — Missing in-app Privacy Policy viewer (`@ui_craft`, `lib/widgets/how_to_play_sheet.dart`)**
   - Apple Guideline 5.1.1 and Google Play User Data Policy require an accessible in-app privacy policy even for zero-data-collection apps.
3. **P3-H2 — Android release builds silently fall back to debug signing (`@architect`, `android/app/build.gradle:42-58`)**
   - Missing/incomplete `key.properties` silently selects `signingConfigs.debug` on release AAB/APK builds instead of failing explicitly.
4. **P3-H3 — Codemagic CI & release guide traps (`@architect`, `codemagic.yaml`, `docs/STORE_RELEASE_GUIDE.md`, `docs/PRIVACY_POLICY.html`)**
   - `flutter: 3.24.0` + `xcode: latest` mismatches modern Xcode/iOS SDK lifecycle requirements; `APP_STORE_APPLE_ID: 0000000000` parses as integer `0`; `|| echo 0` and `--tracks=internal` can reuse store build numbers; missing docs for Codemagic iOS Code Signing Identities, manual first Play Console upload, `linux_x2` billing, 13-inch iPad screenshots, and OS-managed backups in `PRIVACY_POLICY.html`.

#### MEDIUM / LOW
5. **P3-M1 — Orphaned 850 ms timer in `StudioSplashOverlay` reduced-motion mode (`@ui_craft`, `lib/widgets/studio_splash_overlay.dart:118-125`)**
   - `_enterController.value = 1.0` synchronously invokes `_onEnterStatus(completed)` creating an 850 ms `_holdTimer`, which is overwritten without cancelling by the 450 ms timer.
6. **P3-M2 — Splash/sheet background timer resume, `autoStartTimer: false` stuck paused, & pointer-down hydration race (`@ui_craft` + `@architect`, `game_screen.dart`, `puzzle_board.dart`, `game_controller.dart`)**
   - `_onSplashCompleted()` and sheet dismissal don't check foreground lifecycle state; `pauseTimer()` in `initState()` leaves `_isTimerPaused = true` when `autoStartTimer == false` + `showStudioSplash == true`; delayed `_hydrateProgress()` can swap levels while holding checkpoint 1 or restart timer while backgrounded.
7. **P3-M3 — Android adaptive icon foreground exceeds 66 dp safe circle (`@ui_craft`, `scripts/generate_branding.py`, `android/app/src/main/res/mipmap-*/ic_launcher_foreground.png`)**
   - Measured opaque colored tile corners reach ~36.1 dp radius (>33 dp safe radius); also hardcodes machine-specific JPEG paths.
8. **P3-L1 — Minor platform hygiene (`@architect`)**: remove unused `INTERNET` permission from `android/app/src/main/AndroidManifest.xml`, add `*.p8` to `.gitignore`, remove `en` from `CFBundleLocalizations` in `ios/Runner/Info.plist` until English UI exists, and forward `.amd` on `guardedDefine` in `web/index.html`.

### Phase 3 Re-Verification (`1cf9027`, `e3aeb25`, `1dacc74` — PASSED)
- Verified every commit line-by-line across Gradle/Android, iOS, Codemagic CI, docs, Web DDC guard, splash/lifecycle, and adaptive icons:
  - **`1cf9027` & `e3aeb25` (`@architect`)**: Upgraded Android to `compileSdk = 36`, `targetSdk = 36`, Java 17, AGP `8.9.1`, Kotlin `2.1.10`, Gradle `8.11.1-all.zip`; enforced fail-closed release signing (explicit `-PallowDebugReleaseSigning=true` opt-in locally, never on CI); hardened `codemagic.yaml` (`flutter: stable`, `xcode: 26`, fail-fast Apple ID/keystore/build-number validation, multi-track Android query, `${PROJECT_BUILD_NUMBER:-1}` floor); updated `docs/PRIVACY_POLICY.html` (OS backup disclosure) & `docs/STORE_RELEASE_GUIDE.md` (iOS Code Signing Identities, manual first Play upload, `linux_x2` billing, 13-inch iPad screenshots, TestFlight internal groups); added `GameController.clearTimerPause()`; removed unused Android release `INTERNET` permission; added `*.p8` to `.gitignore`; trimmed `CFBundleLocalizations` to `['tr']`; upgraded `web/index.html` DDC guard with `Proxy` forwarding `.amd`.
  - **`1dacc74` (`@ui_craft`)**: Added offline in-app `PrivacyPolicySheet` accessible from `HowToPlaySheet` (Apple 5.1.1 / Google Play User Data compliance); eliminated `StudioSplashOverlay` reduced-motion orphaned 850 ms timer; tracked `_isAppForeground` & `_wasTimerRunningBeforeBackground` and wired `clearTimerPause()` + `PuzzleBoard.onInteractionStart` so splash/sheet/hydration timer races are eliminated; made `scripts/generate_branding.py` portable (`--icon-src`/`--logo-src`) and padded Android adaptive foreground icons (`content_ratio = 0.66`) — independently verified all 5 densities `mdpi..xxxhdpi` have max colored radius **`31.36–31.82 dp` (`<= 33.00 dp` safe circle)**.
- **`flutter analyze`**: **No issues found!**
- **`flutter test`**: **52/52 passed!** (40 engine + 12 UI/splash/privacy tests)
- **`flutter build web --no-tree-shake-icons`**: Built cleanly (`build/web`).

---

## Phase 4: Nokto v2 — 500-Level Saga, ACID SQLite Persistence, 16-Color 2×2..7×7 UI & Zero-Flash Boot (`e76ad72`)

Audit tool: OpenAI Codex CLI (`codex exec -s read-only`, model `gpt-6.3-astra`, high reasoning) + independent source, SQLite compatibility, Dart VM hint-latency, and plugin-manifest verification at `HEAD = e76ad72`.

### Verified Clean / Sound
- **500-Level Saga Dataset (`assets/levels/levels_500.json`, 91,811 B)**: Independently verified **500/500 mathematically unique (`solutions == 1`)**, contiguous `1..500`, monotonic `d: 1..100`, exact tiers (`2×2` L1–8, `3×3` L9–40, `4×4` L41–125, `5×5` L126–275, `6×6` L276–420, `7×7` L421–500), `maxNumber <= 16`, 0 duplicate fingerprints/solutions, and 0 D4 symmetry duplicates across `5×5..7×7`.
- **Hint Performance (`lib/engine/hint_engine.dart`)**: Aggregate `120k` budget on `>5×5` prevents multi-million-node freezes. Measured worst bundled hint latency on Dart VM: **`0.95 ms`** (`6×6` L396) and **`5.97 ms`** (`7×7` L498); synthetic sparse `7×7` worst case **`47 ms`**.
- **SQLite WAL, iOS Privacy & Web Isolation**: `PRAGMA journal_mode=WAL` runs via `rawQuery()` inside `onConfigure` (outside any transaction — valid on iOS/Android); `sqflite_darwin 2.4.1+1` bundles its own `PrivacyInfo.xcprivacy` (iOS 12.0+); `build/web/main.dart.js` cleanly tree-shakes SQLite via conditional factory; `SoundEngine` clamps checkpoints `11..16` safely to `node_hit_10.wav`.
- **Endless Mode Removal (Code)**: Zero Endless Mode remnants in `lib/` or `test/`.

### Verified Actionable Findings

#### CRITICAL
1. **P4-C1 — SQLite `ON CONFLICT(...) DO UPDATE` breaks Android 5–10 (API 21–29) (`@architect`, `lib/services/sqlite_storage_service.dart:188–208, 372–402`)**
   - `ON CONFLICT(level_number) DO UPDATE SET` requires SQLite ≥ 3.24.0 (Android API 30+ / Android 11+), while `minSdk` is `21` (Android 5–10 ships SQLite 3.8–3.22). Both v1→v2 migration and saving level wins throw a SQL syntax error near `DO` on API 21–29.
   - **Fix:** Replace both UPSERTs with universal SQLite transactional lookup/insert/update (e.g., query row by PK inside the transaction, `txn.insert` if absent, `txn.update` if present — or `INSERT OR IGNORE` + conditional `UPDATE`).
2. **P4-C2 — Uncaught `main()` startup storage/asset exception bricks app on launch screen (`@ui_craft`, `lib/main.dart:28–39`)**
   - `await storage.loadProgress()` (and `loadFromAssets()`) runs unguarded before `runApp()`. Any SQLite open/corruption/migration failure or platform storage error prevents `runApp()` from ever executing, leaving the app frozen on the native splash.
   - **Fix:** Wrap `storage.loadProgress()` in `try/catch` with a bounded timeout (e.g., 10s). On failure, fall back cleanly to an isolated temporary `InMemoryStorageService` (never overwriting the unreadable on-disk DB file!) or present a calm recovery view with Retry so `runApp()` always launches.

#### HIGH
3. **P4-H1 — Transient `SharedPreferences` error permanently disables v1 migration + pre-migration `_db` cache & cross-instance race (`@architect`, `lib/services/sqlite_storage_service.dart:99–100, 136–157, 210–215`, `lib/services/storage_service.dart:83–91`)**
   - `readLegacyV1FromPrefs()` catches read errors and returns `null`; `_runOneTimeLegacyMigrationIfNeeded()` treats `null` as "no legacy data" and permanently commits `migrated_from_prefs = 1`, stranding v1 users. Furthermore, `_db = db` is cached before migration completes and `migrated_from_prefs` is checked outside the transaction.
   - **Fix:** Distinguish "no legacy keys" from read failure (let read errors propagate so `migrated_from_prefs` stays `0` and retries on next open), recheck `migrated_from_prefs` inside the transaction before applying legacy data, and cache `_db = db` only after migration succeeds (closing `db` on failure).
4. **P4-H2 — `GameController` silently reports failed saves/flushes as successful (`@architect`, `lib/engine/game_controller.dart:288–296, 1209–1260`)**
   - `_saveRequested = false` is cleared before `await _storage.saveProgress(snapshot)`, and caught errors complete `_saveIdleCompleter` normally so `persistInProgressNow()` reports success even when the final lifecycle write failed.
   - **Fix:** Track dirty/unsaved state with bounded retry on write failure and have `persistInProgressNow()` return `Future<bool>` (`true` iff persisted).
5. **P4-H3 — Web `SharedPreferencesStorageService` partial-migration data loss & read/write queue race (`@architect`, `lib/services/storage_service.dart:116–161, 271–310`)**
   - Presence of any single `nokto_v2_*` key skips legacy v1 fallback; `saveProgress()` writes 8 non-atomic keys; `loadProgress()` bypasses `_writeTail`, allowing reads to observe mid-write states.
   - **Fix:** Serialize `loadProgress()`, `saveProgress()`, and `clear()` on one queue, and persist v2 atomically in a single JSON key (`nokto_progress_v2`) while keeping backward-compatible read fallback for split v2 keys and legacy v1 keys.
6. **P4-H4 — Level 500 Grandmaster Finale triggers even when earlier levels are incomplete (`@ui_craft`, `lib/widgets/victory_overlay.dart:33–40`)**
   - `isGrandmasterFinale = controller.isFinalLevel` shows `"500/500 Ustalık Tamamlandı!"` even if earlier levels are uncompleted (e.g., after sparse v1 migration).
   - **Fix:** Gate `"500/500 Ustalık Tamamlandı!"` on `controller.isFinalLevel && controller.progress.completedCountInRange(controller.totalLevels) == controller.totalLevels`. If Level 500 is completed with earlier levels remaining, keep the `Bölümler` CTA and display a non-500/500 Level 500 completion headline.

#### MEDIUM
7. **P4-M1 — Negative SQLite metrics stick permanently & unprimed `saveProgress` bumps `play_count` (`@architect`, `lib/services/sqlite_storage_service.dart:372–402`)**
   - `MIN(best_time_seconds, excluded.best_time_seconds)` preserves corrupt negative rows (`MIN(-1, 5) == -1`), and calling `saveProgress()` before `loadProgress()` increments `play_count` for all existing completed levels.
   - **Fix:** When replacing the UPSERT (P4-C1), repair `< 0` values on update (`existing < 0 ? incoming : min(existing, incoming)`) and increment `play_count` only when a row actually transitions or records a genuine new completion (not on repeated snapshot writes or first insert).
8. **P4-M2 — 1-cell mid-level elapsed time & hints lost on reboot (`@architect`, `lib/engine/game_controller.dart:402–415, 1029–1055`)**
   - `_updateInProgressState()` discards `inProgress` whenever `_path.length <= 1`, and `_isValidRestorableInProgress()` rejects 1-cell paths, so 30s + 1 hint spent at cell 1 are lost on force-close/reboot.
   - **Fix:** Persist `inProgress` when `_path.length > 1 || elapsedSeconds > 0 || _hintsUsed > 0` and allow restoring 1-cell snapshots with valid start cell and positive `elapsedSeconds` or `hintsUsed`.
9. **P4-M3 — Post-hydration `loadProgress()` can clobber active gameplay (`@architect`, `lib/engine/game_controller.dart:174–265`)**
   - Calling `loadProgress()` after `_hasHydrated == true` (e.g., when constructed with `initialProgress`) bypasses `_preHydration*` tracking and overwrites newer local mutations.
   - **Fix:** Early-return in `loadProgress()` when `_hasHydrated` is already `true` (unless an explicit merge/force flow waits for pending saves and merges safely).
10. **P4-M4 — `SagaLevelRepository.fromJsonString` lacks structural & palette bounds validation (`@architect`, `lib/levels/saga_level_repository.dart:42–79`)**
    - Validates contiguous `levelNumber` only, without checking `level.isValidStructure`, `rows == cols`, `rows <= 7`, `maxNumber <= 16`, or `difficulty in 1..100`.
    - **Fix:** Assert those invariants during `fromJsonString` parsing so malformed datasets fail fast. *(Optional bonus: verified-unique fast path in `HintEngine` for O(n) bundled hints.)*
11. **P4-M5 — Stale Endless Mode bullets in `PRIVACY_POLICY.html` & Flutter `stable` `withOpacity` CI lint trap (`@architect`, `docs/PRIVACY_POLICY.html:145–150, 179–184`, `codemagic.yaml:53, 130, 77, 155`)**
    - `docs/PRIVACY_POLICY.html` still lists `Sonsuz Mod tamamlanma sayacı` / `Endless Mode completion count` and omits local on-device SQLite (`nokto.db`).
    - `codemagic.yaml` uses `flutter: stable` (Flutter 3.27+ deprecates `Color.withOpacity()` as info lint, which `flutter analyze` fails on by default!), while local SDK is Flutter 3.24.0 (pre-`Color.withValues`). Also `FLOOR_BUILD` defaults to `1` instead of `4` (`1.1.0+4`).
    - **Fix:** Update `docs/PRIVACY_POLICY.html` (remove Endless Mode bullets, add local SQLite `nokto.db` wording); in `codemagic.yaml`, use `flutter analyze --no-fatal-infos` (keeping `withOpacity` compatible with local 3.24.0) and bump fallback floor to `${PROJECT_BUILD_NUMBER:-4}`.
12. **P4-M6 — `LevelPickerSheet` resets active puzzle on current-level tap & missing vertical/dynamic scroll (`@ui_craft`, `lib/widgets/level_picker_sheet.dart:31, 47–123, 409–453`, `lib/screens/game_screen.dart:348–353`)**
    - Tapping the currently active unfinished level calls `_controller.loadLevel(levelNumber)`, wiping the active path and timer instead of resuming.
    - `"Kaldığım Yer"` switches tabs only and never scrolls the 50-level vertical `GridView` to reveal the current tile; chapter tabs use a hardcoded `86.0px` width offset that drifts under `1.5x–2.0x` text scaling.
    - **Fix:** In `game_screen.dart` (or `LevelPickerSheet`), if `levelNumber == _controller.currentLevelNumber && !_controller.isCompleted`, close the sheet and resume without calling `loadLevel()`. Attach a vertical `ScrollController` to the 50-level `GridView` to scroll the current level tile into view on open / `"Kaldığım Yer"`, and use `Scrollable.ensureVisible` (per-tab `GlobalKey`s) for chapter tabs.
13. **P4-M7 — Numeral `fitScale` quadratic double-scaling, checkpoint `10` vs `16` similarity, & narrow 320px HUD (`@ui_craft`, `lib/widgets/puzzle_board.dart:1545–1551`, `lib/theme/dots_tokens.dart:118–153`, `lib/widgets/top_hud.dart:118–140`)**
    - `puzzle_board.dart:1545` computes `maxAllowedWidth = faceRect.width * 0.78` (already multiplied by animated `scale`), making `finalScale = scale * fitScale` scale quadratically during animations when a 2-digit numeral fits tightly. Fix: use `baseTileSize * 0.78`.
    - `dots_tokens.dart` checkpoint `10` (`#3B59A8`) and `16` (`#465BA8`) are nearly identical (CIELAB ΔE = 2.41). Give checkpoint `16` a distinct hue (e.g., deep plum-indigo or warm slate/bronze-navy) so 16-dot `7×7` boards are unmistakable.
    - `top_hud.dart`: auto-stack when available width `< 310px` so `SEVİYE 500` never truncates on 320px phones.

#### LOW (Informational)
14. **P4-L1 — Generator `--verify` reporting guards (`scripts/generate_500_levels.py:1221–1306`)**: Guard missing `cp` key and empty `turns_l`/`nodes_l` before `min()`/`statistics.mean()` in `--verify` output.

### Phase 4 Re-Verification (`59447a7`, `6d09029`, `6aa3851` — PASSED)
- Verified every commit line-by-line across SQLite persistence, Web fallback storage, `GameController`, `SagaLevelRepository`, startup bootstrap, `VictoryOverlay`, `LevelPickerSheet`, `PuzzleBoard`, `DotsTopHud`, palette, privacy policy, and Codemagic CI:
  - **`59447a7` (`@architect`)**: Fixed P4-C1 (replaced SQLite 3.24+ `ON CONFLICT(...) DO UPDATE` with universal SQLite 3.8+ transactional `_upsertLevelRecord` for Android API 21–36 & iOS 12–26; 0 `DO UPDATE` clauses in `lib/`), P4-H1 (propagates prefs errors so transient failures never disable migration, caches `_db` only after migration succeeds, closes `db` on error, rechecks `migrated_from_prefs` inside txn), P4-H2 (`persistInProgressNow()` returns `Future<bool>` with dirty tracking & failure retry), P4-H3 (FIFO queue serializing Web load/save/clear + single atomic `nokto_progress_v2` JSON key with split-v2 + v1 merge fallback), P4-M1 (repairs `< 0` DB metrics before `min()` and avoids spurious unprimed `play_count` bumps), P4-M2/M3 (persists/restores 1-cell `inProgress` with elapsed time or hints; guards post-hydration `loadProgress()`), P4-M4 (`SagaLevelRepository.fromJsonString` enforces `rows == cols`, `2..7`, `maxNumber 2..16`, `difficulty 1..100`, `isValidStructure`), P4-M5 (removed Endless Mode copy from `docs/PRIVACY_POLICY.html`, documented on-device SQLite `nokto.db` + mid-puzzle resume; switched both `codemagic.yaml` workflows to `flutter analyze --no-fatal-infos` and `${PROJECT_BUILD_NUMBER:-4}`).
  - **`6d09029` & `6aa3851` (`@ui_craft`)**: Fixed P4-C2 (`bootstrapStartupStorage` in `lib/main.dart` wraps `storage.loadProgress().timeout(10s)` in `try/catch`, detaches `unawaited(primaryStorage.close())` on `TimeoutException` to avoid deadlocking behind a hung SQLite `_opTail`, bounds non-timeout `close()` to 1s, and falls back to an isolated `InMemoryStorageService` without overwriting unreadable disk data), P4-H4 (Level 500 `"500/500 Ustalık Tamamlandı!"` gated strictly on `completedCountInRange(totalLevels) == totalLevels`, with dedicated incomplete-earlier-levels Level 500 copy + `Bölümler` CTA), P4-M6 (tapping active unfinished level in `LevelPickerSheet` closes & resumes without reset; vertical `ScrollController` scrolls active tile into view on open & `"Kaldığım Yer"`; `Scrollable.ensureVisible` per-tab `GlobalKey`s handle `1.0x–2.0x` text scale; `#65` Turkish grammar `'Önce $unlockLevel. seviyeyi tamamla'`), P4-M7 (`maxAllowedWidth = baseTileSize * 0.78` eliminates quadratic double-scaling; checkpoint `16` updated to distinct `#8C5628` chestnut bronze with 6.04:1 contrast; `DotsTopHud` auto-stacks below `310px` with matching `286px` portrait chrome reserve).
- **`flutter analyze`**: **No issues found!**
- **`flutter test`**: **54/54 passed!** (44 engine + 10 widget/UI regression tests, including hung-storage timeout deadlock, transient migration error retry, negative DB stat repair, active-level picker resume, Level 500 incomplete gate, and `320×568` HUD stacking)
- **`flutter build web --no-tree-shake-icons`**: Built cleanly (`build/web`).

---

## Phase 5: Final Apple App Store Rejection-Risk Audit (`55873a6`, `bc3f8d0` → `d313ddf`, `0725a9d`)

Audit tool: OpenAI Codex CLI (`codex exec -s read-only`, model `gpt-6.3-astra`, high reasoning) + independent UTF-8 byte-count, HTML5 tag-balance, iOS plist/privacy manifest, and Flutter 57-test verification.

### Findings Caught & Resolved
1. **[HIGH — Guideline 2.3] ASO Keywords exceeded Apple's 100 UTF-8 byte limit** (`docs/APP_STORE_SUBMISSION_CHECKLIST.md`)
   - Original 92-char Turkish keyword string weighed **101 UTF-8 bytes** (Turkish `ı/ç/ş` are 2 bytes each).
   - **Fixed (`d313ddf`):** Trimmed `,oyun` → **87 chars / 96 UTF-8 bytes**, 0 spaces after commas, 0 title/subtitle duplicates.
2. **[MEDIUM — Build `1.1.0 (5)` guarantee]** (`pubspec.yaml`, `codemagic.yaml`)
   - **Fixed (`d313ddf`):** Bumped `pubspec.yaml` to `1.1.0+5` and enforced `MIN_BUILD=5` (`max(5, latest+1, PROJECT_BUILD_NUMBER)`) in both `ios-release` and `android-release` workflows.
3. **[MEDIUM — Guideline 5.1.1(i) in-app privacy retention/deletion & hosted URL]** (`lib/theme/dots_theme.dart`, `lib/widgets/privacy_policy_sheet.dart`)
   - **Fixed (`0725a9d`):** Added explicit local SQLite (`nokto.db`) + automatic deletion-by-uninstall copy and displayed the hosted Privacy Policy URL (`https://coskunerberke.github.io/Dots/PRIVACY_POLICY.html`) alongside `coskunerberke3@gmail.com`.
4. **[MEDIUM — Guidelines 2.1 & 4.0 iOS Accessibility Large Dynamic Type overflow]** (`game_screen.dart`, `top_hud.dart`, `level_picker_sheet.dart`, `tactile_button.dart`, `how_to_play_sheet.dart`, `victory_overlay.dart`)
   - **Fixed (`0725a9d`):** Added `FittedBox(fit: BoxFit.scaleDown)` & flexible min-height scaling on action dock, feedback slot, status strip pills, picker header/tiles, and victory stat cards + verified zero overflow at `TextScaler.linear(2.5)` on `320×568` and `375×667`.
5. **[LOW — Guideline 2.3 & Release Guide sync]** (`docs/APP_STORE_SUBMISSION_CHECKLIST.md`, `docs/STORE_RELEASE_GUIDE.md`)
   - **Fixed (`d313ddf`):** Aligned Smart Hint description with unique-solution 500-level puzzles (`1.211 / 4.000` chars), replaced stale `beta_groups: [Internal Testers]` guide wording with App Store Connect automatic internal distribution, and updated remaining `Dots` Google Play refs to `Nokto`.

### Final App Store Pre-Submission Sign-Off (`d313ddf`, `0725a9d` — PASSED)
- **Guideline 1.5 (Support Contact):** `coskunerberke3@gmail.com` across `lib/`, `docs/index.html`, `docs/PRIVACY_POLICY.html`, `docs/APP_STORE_SUBMISSION_CHECKLIST.md`, and `docs/STORE_RELEASE_GUIDE.md`; `0` `connectgames.studio` remnants; valid balanced HTML5 on both web pages.
- **Guideline 2.1 & 4.0 (iPad & Accessibility):** Clean iPad Portrait (`1024×1366`) & Landscape (`1366×1024`) scaling (`maxBoard <= 560`, centered `maxWidth: 560` sheets, centered `VictoryOverlay`) plus zero overflow at `2.5x` Dynamic Type.
- **Guideline 5.1.1 & iOS Config:** `Info.plist` (`Nokto`, `tr`, `ITSAppUsesNonExemptEncryption = false`, 4 iPad orientations, 0 unused permissions), `PrivacyInfo.xcprivacy` (`CA92.1`, `NSPrivacyTracking = false`, empty collected data), 19/19 opaque RGB AppIcon PNGs.
- **`flutter analyze`**: **No issues found!**
- **`flutter test`**: **57/57 passed!** (45 engine incl. full 1→500 sequential SQLite playthrough + 12 widget/iPad/Dynamic Type tests)
- **Deployment Pre-Flight Reminder:** Push local `main` to `origin/main` and enable GitHub Pages (`main /docs`) so both live URLs (`https://coskunerberke.github.io/Dots/` and `https://coskunerberke.github.io/Dots/PRIVACY_POLICY.html`) return HTTP 200 before submitting in App Store Connect.








