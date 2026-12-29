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





