# Dots — UX, Cognitive Psychology & Mobile Game Feel Design Specification

> **Purpose:** Implementation-ready design research, Flutter design tokens, animation physics, psychoacoustic/haptic choreography, and Turkish micro-copy for **Dots** (iOS, Android & Web).
> **Target Benchmark:** Tactile polish & zero-friction fluidity of **Dream Games** (*Royal Match*, *Royal Kingdom*) fused with the restorative calm of **Two Dots**, **Monument Valley**, and **LinkedIn Zip**.
> **Visual Anchor:** Sunlit warm-cream parchment aesthetic from the user's reference mockup (soft ambient clouds, centered uppercase level header, docked top-left timer pill, softly beveled sand grid, rounded 3D-extruded matte numbered tiles, continuous rainbow gradient ribbon, pastel cell tint fills, tactile 3D bottom action buttons).

---

## 1. Visual Ergonomics, Cognitive Psychology & Industry Research Foundations

### 1.1 Warm Paper Canvas vs. Pure White Glare (Visual Fatigue Reduction)
- **Physiological Mechanism:** Pure digital white (`#FFFFFF`) emits broad-spectrum maximum luminance, acting as a direct light source that saturates retinal cone photoreceptors and holds the *sphincter pupillae* muscle in sustained contraction, accelerating asthenopia (eye fatigue) and Computer Vision Syndrome (Sheedy et al.; ergonomic e-paper literature). Conversely, pairing pure `#000000` ink on `#FFFFFF` maximizes acute legibility at the cost of edge *halation* and long-session visual strain.
- **Design Rule:** Replace `#FFFFFF` with a warm sunlit cream parchment canvas (`#FCF6E6`, luminance ≈ 92% sRGB with warm yellow-red spectral bias) and replace `#000000` with warm deep espresso-charcoal (`#4A3F35`). This preserves a **9.48:1 WCAG AAA** contrast ratio while lowering photoreceptor glare and mimicking low-reflectance ivory paper (the same optical principle behind warm-lit e-readers).

### 1.2 Emotional Color Science — Valdez & Mehrabian (1994) PAD Model
- **Citation:** Valdez, P., & Mehrabian, A. (1994). *Effects of Color on Emotions.* Journal of Experimental Psychology: General, 123(4), 394–409.
- **Empirical Findings (Standardized Regressions on Munsell Brightness $B$ and Saturation $S$):**
  - $\text{Pleasure} = 0.69B + 0.22S$
  - $\text{Arousal} = -0.31B + 0.60S$
  - $\text{Dominance} = -0.76B + 0.32S$
- **Design Rule for "Restorative Focus" (High Pleasure + Low-to-Moderate Arousal):**
  1. Keep global surfaces **high-brightness, low-chroma** (`#FCF6E6` canvas, `#F3EBD8` recessed board, `#F5EEDD` cells) to maximize *Pleasure* while suppressing sympathetic nervous system *Arousal*.
  2. Cap checkpoint tile chroma in the warm matte band (OKLCH $C \in [0.11, 0.19]$, avoiding harsh neon $C > 0.24$) so tiles feel joyfully tactile like painted wooden blocks rather than overstimulating arcade LEDs.
  3. Fill visited cells with **22% translucent pastel tints** blended into the warm sand surface — delivering immediate spatial delight without visual noise.

### 1.3 Perceptual Uniformity (OKLCH) & Colorblind-Safe Dual Encoding (Okabe-Ito / Paul Tol)
- **Citations:** Ottosson, B. (2020), *OKLab / OKLCH Perceptual Color Space*; Okabe, M., & Ito, K. (2008), *Color Universal Design*; Tol, P. (2021), *Colour Schemes (SRON)*; W3C **WCAG 2.1** (SC 1.4.1 & 1.4.3).
- **Design Rule:**
  1. Every checkpoint tile face sits in a tightly balanced OKLCH lightness corridor ($L \in [0.55, 0.65]$ for tiles `1–9`, deepening intentionally to $L = 0.48$ on capstone tile `10` as a grounding start-vs-finish anchor), preventing yellow/green from glowing blindingly bright while blue/violet look heavy.
  2. Every tile's **3D bottom extrusion lip** is darkened by a perceptually uniform $\Delta L \approx 0.10$ in OKLCH so physical lighting depth looks identical across all 10 hues.
  3. **WCAG 1.4.1 Dual-Channel Encoding:** Color is NEVER the sole carrier of game state. Every checkpoint displays an unmistakable large ExtraBold white numeral (`1..10`) passing **WCAG 2.1 AA Large/Bold ($\ge 3.0:1$, ranging from $3.25:1$ to $6.60:1$)**, and the next expected checkpoint subtly pulses with a soft breathing ring.

### 1.4 Neuroaesthetics of Curvature — Bar & Neta (2006)
- **Citation:** Bar, M., & Neta, M. (2006). *Humans Prefer Curved Visual Objects.* Psychological Science, 17(8), 645–648.
- **Empirical Finding:** Sharp angular contours trigger rapid subcortical amygdala activation associated with evolutionary threat avoidance; curved contours reduce cognitive friction and evoke immediate affective safety.
- **Design Rule:** Zero harsh `0px` corners anywhere in the interface. Use generous rounded radii on board frames (`20px`), tiles (`22%` of tile width), pill badges (`999px`), circular ribbon caps & `StrokeJoin.round` 90° bends, soft ambient clouds, and rounded geometric typography (`Fredoka` + `Nunito`).

### 1.5 Cognitive Psychology of Flow & Closure
- **Csikszentmihalyi's Flow Channel (1990):** Flow occurs when perceived challenge rises in lockstep with player mastery while interface friction approaches zero. Our 10-level campaign steps cleanly from `3×3 (1–5)` → `4×4 (1–8)` → `5×5 (1–10)` → `Endless Mode`. Fast **corner-cutting drag assist** and zero-lag path tracking ensure the screen behaves as a physical extension of the finger.
- **Zeigarnik Effect & Micro-Closure (Zeigarnik, 1927):** Incomplete visual structures create gentle motivational tension. Unfilled sand cells contrast subtly against pastel-tinted visited cells, creating a calm, unmistakable visual pull to fill every square. Every reached checkpoint (`1 → 2 → … → N`) delivers a synchronized *micro-closure* triad (spring pop + pentatonic harmonic chime + light haptic pulse).

### 1.6 Industry Benchmarks — Dream Games (*Royal Match*) & Zen Puzzles (*Two Dots*, *Monument Valley*)
| Benchmark Principle | Studio Reference | Concrete Implementation in **Dots** |
|---|---|---|
| **Interruptible Zero-Lag Input** | Dream Games (*Royal Match*) | Never lock board input during tile pops, hint glows, or backtrack retractions; physics springs inherit live gesture state cleanly. |
| **Playful Non-Punitive Feedback** | Dream Games / *Two Dots* | Wrong checkpoint order (`wrongOrder`) triggers a soft horizontal rubbery spring bump (`±5px`) + gentle low wood thud (`bump.wav`) + soft pulse on the expected checkpoint — never red error flashes or buzzers. |
| **Auditory-Tactile Cross-Wiring** | Dream Games (*Royal Match*) | Distinct layered haptic vocabulary: `selectionClick` (drag cell), `lightImpact` (checkpoint hit), `mediumImpact` (hint/milestone), 3-beat cascading cadence (level win). |
| **Generative Pentatonic Soundscape** | *Monument Valley* / *Two Dots* | Semitone-free C-major pentatonic scale guarantees that rapid swiping and backtracking ALWAYS sound musical and tension-free. |
| **Zero-Wall-of-Text Onboarding** | Dream Games / *LinkedIn Zip* | No multi-page tutorial modals. Level 1 opens directly onto a 3×3 board with a soft pulsing ring on `1` and a 1-line calm prompt (`1'den başla, tüm kareleri sırayla birleştir`). |

---

## 2. Exact Flutter Design Tokens

### 2.1 Canvas, Ambient Environment, Board & Ink Tokens
All surface/ink pairs are mathematically verified against W3C WCAG 2.1 relative luminance formulas.

| Token Name | Hex (`0xFF...`) | Usage | Verified Contrast |
|---|---|---|---|
| `canvasWarm` | `#FCF6E6` | Full-screen warm sunlit cream background | Base canvas |
| `canvasCloudSoft` | `#F4EBD6` | Subtle soft ambient clouds (upper corners & bottom horizon) | Low-contrast ambient |
| `canvasCloudLight` | `#FFFDF6` | Soft sunlit inner cloud highlight & tiny bottom star speckles | Subtle depth accent |
| `boardFrame` | `#E7DCC6` | Outer rounded square board bezel (matches reference mockup) | Warm frame separation |
| `boardFrameLip` | `#D7C7AA` | 4px 3D bottom extrusion shadow beneath board frame | Tactile board weight |
| `boardSurface` | `#F3EBD8` | Recessed board interior backdrop | Soft recessed tray |
| `cellEmpty` | `#F5EEDD` | Unvisited empty grid cell fill | Base cell surface |
| `cellEmptyPulse` | `#EFE3C7` | Gentle warm highlight pulse on unfilled cells when `reachedEndWithEmptyCells` | Calm open-loop cue |
| `gridLine` | `#E2D6BE` | 1.2px crisp, quiet grid cell divider lines | Non-competing grid |
| `pillSurface` | `#FBF5E6` | Docked top-left timer pill & modal chips | Elevated parchment |
| `pillBorder` | `#E5D9C2` | 1.5px warm sand border around timer pill & cards | Crisp quiet edge |
| `actionBtnFace` | `#F3EAD5` | Bottom Hint (`İpucu`) & Undo (`Geri Al`) 3D button face | Matches mockup |
| `actionBtnLip` | `#DDD0B3` | 4px 3D bottom extrusion lip on bottom action buttons | Physical keycap feel |
| `actionBtnDisabled` | `#EFE8D8` | Disabled state when undo stack is empty | Soft recessed muted |
| `inkPrimary` | `#4A3F35` | `SEVİYE 1` header, timer digits, action icons, modal titles | **9.48:1** on `canvasWarm` (AAA) |
| `inkSecondary` | `#6C5F51` | Subtitles, calm helper text, level grid labels | **5.74:1** on `canvasWarm` / **5.21:1** on `boardSurface` (AA) |
| `inkMuted` | `#8A7B6A` | Secondary captions, locked level numbers, subtle hints | **3.80:1** on `canvasWarm` (AA Large) |
| `hintGlow` | `#D89B28` | Soft warm golden halo & dashed/dotted shimmer for active hint steps | High visibility on sand |
| `tileHighlight` | `#FFFFFF` (26% alpha) | 1.5px inner top specular rim on 3D checkpoint blocks | Clay/wood sheen |
| `tileDropShadow` | `#4A3F35` (14% alpha) | Soft ambient shadow beneath 3D tiles (`offset(0, 3)`, `blur 6`) | Warm grounded depth |

### 2.2 Perceptually Balanced 10-Checkpoint Palette (`1..10`)
- Faithfully preserves the reference mockup's sunlit warm rainbow order for `1..7` (Coral Red → Terracotta → Honey Amber → Meadow Green → Mint Emerald → Cerulean Sky → Soft Amethyst) and extends gracefully through `8..10` (Orchid Plum → Warm Rose Berry → Royal Sapphire Finale).
- **Mathematically Verified:**
  - White (`#FFFFFF`) bold numerals achieve **$\ge 3.25:1$** on EVERY tile (strictly passing WCAG 2.1 AA Large/Bold $\ge 3.0:1$; tiles `7–10` exceed `4.77:1–6.60:1` WCAG AA Normal).
  - Add a subtle warm numeral drop shadow (`Color(0x33000000)`, offset `(0, 1)`, blur `1.5`) for razor-sharp outdoor legibility.
  - Every `lip` is tuned to $\Delta L \approx 0.10$ darker in OKLCH for uniform 3D bevel depth.
  - Every `cellTint` is the exact `22%` alpha blend of `face` over `cellEmpty (#F5EEDD)` (or render dynamically via `face.withOpacity(0.22)` over `cellEmpty`).

| # | Turkish Name | Tile Face | 3D Bottom Lip | Cell Tint (22%) | OKLCH `(L, C, H°)` | White / Face | Face / Cell |
|---:|---|---|---|---|---|---:|---:|
| **1** | Mercan Kırmızı | `#D94145` | `#AF2A2E` | `#EFC8BC` | `(0.60, 0.19, 23.6°)` | **4.38:1** | 3.79:1 |
| **2** | Tarçın Turuncu | `#D86624` | `#AE4C14` | `#EFD0B4` | `(0.64, 0.16, 46.3°)` | **3.59:1** | 3.11:1 |
| **3** | Bal Kehribar | `#C18210` | `#986307` | `#EAD6B0` | `(0.65, 0.14, 74.0°)` | **3.25:1** | 2.81:1 |
| **4** | Fıstık Yaprak | `#4F9431` | `#387020` | `#D0DAB7` | `(0.60, 0.15, 137.6°)` | **3.74:1** | 3.23:1 |
| **5** | Zeytin Zümrüt | `#1B926E` | `#116E52` | `#C5DAC5` | `(0.59, 0.11, 166.7°)` | **3.90:1** | 3.37:1 |
| **6** | Ege Gök Mavisi | `#2185C2` | `#156699` | `#C6D7D7` | `(0.59, 0.13, 241.7°)` | **4.04:1** | 3.49:1 |
| **7** | Lavanta Mor | `#785BC4` | `#593EA1` | `#DACED8` | `(0.55, 0.16, 293.3°)` | **5.13:1** | 4.44:1 |
| **8** | Orkide Erik | `#A64D94` | `#803571` | `#E4CBCD` | `(0.56, 0.15, 335.7°)` | **5.11:1** | 4.42:1 |
| **9** | Gül Böğürtlen | `#C2466F` | `#992F53` | `#EAC9C5` | `(0.57, 0.16, 3.3°)` | **4.77:1** | 4.13:1 |
| **10** | Gece Safir | `#3B59A8` | `#274082` | `#CCCDD1` | `(0.48, 0.13, 266.0°)` | **6.60:1** | 5.71:1 |

**Continuous Rainbow Ribbon Interpolation Rule:**
- For any path segment between checkpoint `k` (at path index $i_k$) and checkpoint `k+1` (at path index $i_{k+1}$), compute local interpolation $t \in [0, 1]$ along the path distance and smoothly `Color.lerp(color(k), color(k+1), t)` for both the **ribbon stroke** and each **visited cell's 22% pastel tint fill**.
- Before reaching checkpoint `k+1` (while actively dragging out of checkpoint `k`), gently tint the active leading tip `18%` toward `color(k+1)` so the ribbon subtly previews the approaching color harmony!
- Verified midpoint cleanliness: every adjacent transition (`1→2` `#D85434`, `2→3` `#CC741A`, `4→5` `#359350`, `5→6` `#1E8C98`, `6→7` `#4C70C3`, `7→8` `#8F54AC`, `8→9` `#B44A82`, `9→10` `#7E508C`) stays chromatic and clean without muddy gray drop-outs.

### 2.3 Copy-Paste Flutter Palette Token Class (`lib/theme/dots_tokens.dart`)
```dart
import 'package:flutter/material.dart';

@immutable
class CheckpointColorSet {
  const CheckpointColorSet({
    required this.face,
    required this.lip,
    required this.cellTint,
  });

  final Color face;
  final Color lip;
  final Color cellTint;
}

abstract final class DotsColors {
  // Canvas & ambient clouds
  static const Color canvasWarm = Color(0xFFFCF6E6);
  static const Color canvasCloudSoft = Color(0xFFF4EBD6);
  static const Color canvasCloudLight = Color(0xFFFFFDF6);

  // Board & grid
  static const Color boardFrame = Color(0xFFE7DCC6);
  static const Color boardFrameLip = Color(0xFFD7C7AA);
  static const Color boardSurface = Color(0xFFF3EBD8);
  static const Color cellEmpty = Color(0xFFF5EEDD);
  static const Color cellEmptyPulse = Color(0xFFEFE3C7);
  static const Color gridLine = Color(0xFFE2D6BE);

  // Pills & 3D action buttons
  static const Color pillSurface = Color(0xFFFBF5E6);
  static const Color pillBorder = Color(0xFFE5D9C2);
  static const Color actionBtnFace = Color(0xFFF3EAD5);
  static const Color actionBtnLip = Color(0xFFDDD0B3);
  static const Color actionBtnDisabled = Color(0xFFEFE8D8);

  // Warm inks (never pure #000000)
  static const Color inkPrimary = Color(0xFF4A3F35);
  static const Color inkSecondary = Color(0xFF6C5F51);
  static const Color inkMuted = Color(0xFF8A7B6A);
  static const Color hintGlow = Color(0xFFD89B28);

  // 1-indexed lookup helper: DotsColors.checkpoint(number)
  static const List<CheckpointColorSet> checkpoints = [
    CheckpointColorSet(face: Color(0xFFD94145), lip: Color(0xFFAF2A2E), cellTint: Color(0xFFEFC8BC)), // 1
    CheckpointColorSet(face: Color(0xFFD86624), lip: Color(0xFFAE4C14), cellTint: Color(0xFFEFD0B4)), // 2
    CheckpointColorSet(face: Color(0xFFC18210), lip: Color(0xFF986307), cellTint: Color(0xFFEAD6B0)), // 3
    CheckpointColorSet(face: Color(0xFF4F9431), lip: Color(0xFF387020), cellTint: Color(0xFFD0DAB7)), // 4
    CheckpointColorSet(face: Color(0xFF1B926E), lip: Color(0xFF116E52), cellTint: Color(0xFFC5DAC5)), // 5
    CheckpointColorSet(face: Color(0xFF2185C2), lip: Color(0xFF156699), cellTint: Color(0xFFC6D7D7)), // 6
    CheckpointColorSet(face: Color(0xFF785BC4), lip: Color(0xFF593EA1), cellTint: Color(0xFFDACED8)), // 7
    CheckpointColorSet(face: Color(0xFFA64D94), lip: Color(0xFF803571), cellTint: Color(0xFFE4CBCD)), // 8
    CheckpointColorSet(face: Color(0xFFC2466F), lip: Color(0xFF992F53), cellTint: Color(0xFFEAC9C5)), // 9
    CheckpointColorSet(face: Color(0xFF3B59A8), lip: Color(0xFF274082), cellTint: Color(0xFFCCCDD1)), // 10
  ];

  static CheckpointColorSet checkpoint(int number) {
    final index = (number - 1).clamp(0, checkpoints.length - 1);
    return checkpoints[index];
  }
}
```

---

## 3. Typography Specification

### 3.1 Font Pairing & Turkish Latin-Extended Guarantee
- **Display & Tile Numerals:** `GoogleFonts.fredoka` *(IMPORTANT: Use modern `fredoka`, NEVER legacy `fredokaOne`, because `fredoka` includes full Latin-Extended Turkish diacritics `ğ, Ğ, ü, Ü, ş, Ş, ı, İ, ö, Ö, ç, Ç`!)*. Soft circular terminals match Bar & Neta's curvature preference and give tiles warm, toy-like clarity.
- **UI Labels, Timer HUD & Body Copy:** `GoogleFonts.nunito` — rounded humanist-geometric sans-serif with tall x-height, wide open counters (preventing `3/8` and `6/9` blur on compact screens), full Turkish glyph coverage, and crisp `FontFeature.tabularFigures()` support.
- **Fallback Stack:** Always supply `fontFamilyFallback: const ['SF Pro Rounded', 'Roboto', 'sans-serif']` for offline/test resilience.

### 3.2 Exact Type Scale & Flutter Token Specs
| Role | Font Family | Weight | Size (sp) | Tracking | Special Features |
|---|---|---|---:|---:|---|
| **App Title / Win Headline** | `Fredoka` | `w600` (SemiBold) | `32` | `-0.3` | Warm espresso `inkPrimary` |
| **Top Level Header (`SEVİYE 1`)** | `Nunito` | `w800` (ExtraBold) | `15` | `+1.8` | Uppercase, `inkSecondary` |
| **Timer Pill (`00:06`)** | `Nunito` | `w800` (ExtraBold) | `15` | `+0.6` | **`FontFeature.tabularFigures()`** (zero horizontal jitter!) |
| **Tile Numeral (3×3 grid)** | `Fredoka` | `w600` (SemiBold) | `0.46 * cellSize` (~34–40) | `0` | `#FFFFFF` + subtle `0x33000000` `(0,1)` shadow |
| **Tile Numeral (4×4 grid)** | `Fredoka` | `w600` (SemiBold) | `0.44 * cellSize` (~26–32) | `0` | `#FFFFFF` + subtle `0x33000000` `(0,1)` shadow |
| **Tile Numeral (5×5 grid)** | `Fredoka` | `w600` (SemiBold) | `0.42 * cellSize` (~21–25) | `-0.4` | Tighter tracking for 2-digit `"10"` |
| **Primary CTA Button** | `Nunito` | `w800` (ExtraBold) | `16` | `+0.3` | Warm cream/white on solid accent |
| **Calm Micro-Copy / Toast** | `Nunito` | `w700` (Bold) | `14` | `+0.1` | `inkSecondary`, max 1 line |
| **Action Caption / Metadata** | `Nunito` | `w700` (Bold) | `12` | `+0.2` | `inkMuted` |

---

## 4. Component Geometry & Spatial Anatomy (Reference Mockup Fidelity)

1. **Ambient Background Layer:** Full-bleed `canvasWarm` (`#FCF6E6`) with softly painted minimalist clouds (`canvasCloudSoft` / `canvasCloudLight`) drifting glacially slow (`30–45s` subtle horizontal breath, `±6px`) at the top-left, top-right, and bottom edge, plus 4–6 tiny warm four-point sparkles near the bottom horizon.
2. **Header Row:** Compact top navigation (`Geri / Seviyeler` subtle icon left, centered `SEVİYE N` or `SONSUZ MOD`, sound/settings icon right) — zero visual clutter, ample warm breathing room above the board.
3. **Docked Timer Pill:** Positioned directly above the board's top-left corner (inset `0px` from board left edge, `8px` gap above board frame, height `34px`, horizontal padding `14px`, top corners `14px`, bottom corners `10px`, fill `pillSurface`, border `1.5px pillBorder`). Displays tabular `MM:SS` (plus subtle progress pill `14/25` or unobtrusive cell fill counter on the right if desired).
4. **Board Frame & Grid:**
   - Responsive square: `min(screenWidth - 36, availableHeight * 0.56, 420.0)` so 3×3, 4×4, and 5×5 all stay centered in thumb reach on phones and sleek on Web.
   - Outer frame padding `10px`, corner radius `22px`, face `boardFrame`, `4px` 3D bottom lip `boardFrameLip`.
   - Inner grid tray corner radius `14px`, fill `boardSurface`, crisp `1.2px` `gridLine` dividers.
5. **Rendering Layer Order (Painter Stack — Bottom to Top):**
   - Layer 1: Empty cell fills (`cellEmpty`) + subtle warm pulse on unfilled cells when `reachedEndWithEmptyCells`.
   - Layer 2: Soft translucent **22% pastel cell tint fills** for every cell in `path` (fade-in `160ms` on entry!).
   - Layer 3: Subtle grid lines (`gridLine`, drawn softly at `0.55` alpha over tinted cells so cell boundaries remain legible).
   - Layer 4: Active Hint dashed/glowing breadcrumb trail (`hintGlow`, soft breathing pulse).
   - Layer 5: **Continuous Rainbow Gradient Ribbon**: stroke width `0.30 * cellSize`, `StrokeCap.round`, `StrokeJoin.round`, subtle `2px` darker warm under-shadow (`0.12` alpha) for physical elevation over the tinted cells. Draw a subtle glowing leading head halo (`0.42 * cellSize` soft radial glow) at `path.last` while dragging.
   - Layer 6: **3D-Extruded Checkpoint Tiles (`1..N`)**: tile size `0.78 * cellSize` (centered in cell), corner radius `0.24 * tileSize`, bottom 3D extrusion lip `max(3.5, 0.09 * tileSize)` in `lip`, main body in `face`, inner `1.5px` top highlight rim (`tileHighlight`), crisp `Fredoka` white numeral centered vertically on the face (NOT the lip).
6. **Bottom Tactile Action Bar:** Centered horizontal row (`gap: 16px`, `24px` below board) of two rounded-square 3D-extruded buttons (`56 × 52px`, radius `16px`, `4px` `actionBtnLip`, face `actionBtnFace`):
   - Left: Lightbulb icon (`İpucu`) with tiny remaining/used indicator or subtle golden glow when ready.
   - Right: Curved counter-clockwise arrow (`Geri Al`), plus an optional compact `Sıfırla` (Reset) icon button when `path.length > 1`.

---

## 5. Animation & Spring Physics Specification (WWDC Fluid Interfaces)

All spring constants use the exact second-order harmonic oscillator relationship $c = 2\zeta\sqrt{mk}$ (`SpringDescription`) so animations feel physically weighted, interruptible, and calm rather than robotic Bézier timers.

### 5.1 Copy-Paste Flutter Physics & Duration Tokens (`lib/theme/dots_motion.dart`)
```dart
import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

abstract final class DotsMotion {
  // Harmonic oscillator springs (c = 2 * zeta * sqrt(m * k))
  /// Playful crisp tactile pop on checkpoint hit (zeta=0.62, ~8.4% overshoot, ~315ms settle)
  static const SpringDescription tilePop = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 25.41,
  );

  /// Smooth liquid ribbon extension & retract (zeta=0.78, ~2.0% overshoot, ~278ms settle)
  static const SpringDescription pathElastic = SpringDescription(
    mass: 1.0,
    stiffness: 340.0,
    damping: 28.76,
  );

  /// Lush joyful ripple wave on level victory (zeta=0.58, ~10.7% overshoot, ~428ms settle)
  static const SpringDescription celebrationWave = SpringDescription(
    mass: 1.0,
    stiffness: 260.0,
    damping: 18.70,
  );

  /// Playful rubbery horizontal snap-back on wrong order / blocked move (zeta=0.50, ~16.3% overshoot)
  static const SpringDescription gentleBump = SpringDescription(
    mass: 1.0,
    stiffness: 520.0,
    damping: 22.80,
  );

  /// Crisp 3D keycap depression & rebound (zeta=0.82, ~1.1% overshoot, ~223ms settle)
  static const SpringDescription buttonPress = SpringDescription(
    mass: 1.0,
    stiffness: 480.0,
    damping: 35.93,
  );

  /// Calm critically-leaning modal / win card glide (zeta=0.88, ~0.3% overshoot, ~272ms settle)
  static const SpringDescription sheetModal = SpringDescription(
    mass: 1.0,
    stiffness: 280.0,
    damping: 29.45,
  );

  // Durations & staggers
  static const Duration cellTintFade = Duration(milliseconds: 160);
  static const Duration ribbonStepLerp = Duration(milliseconds: 95);
  static const Duration tilePopDuration = Duration(milliseconds: 320);
  static const Duration gentleBumpDuration = Duration(milliseconds: 300);
  static const Duration winWaveStagger = Duration(milliseconds: 42);
  static const Duration winModalDelay = Duration(milliseconds: 520);
  static const Duration activeHaloBreath = Duration(milliseconds: 1800);
  static const Duration ambientCloudDrift = Duration(seconds: 34);

  // Standard fallback curves for implicit widgets
  static const Curve calmOut = Curves.easeOutCubic;
  static const Curve gentleInOut = Curves.easeInOutSine;
  static const Curve softPop = Curves.easeOutBack;
}
```

### 5.2 Micro-Interaction Choreography
| Trigger (`MoveEvent`) | Visual Animation | Parameters |
|---|---|---|
| `stepForward` | Ribbon smoothly extends from previous center to new cell center (`95ms`, `pathElastic`); cell pastel tint blooms from `0 → 1` (`160ms`, `calmOut`). | Interruptible mid-drag; never queues lag. |
| `stepBack` | Ribbon retracts elastically (`95ms`); previous cell tint softly fades out (`140ms`). | Instant response on backtrack. |
| `checkpointHit(n)` | Checkpoint `n` compresses briefly (`0.94`) then pops (`1.12 → 1.00`) via `tilePop`; soft concentric ring expands from tile (`0.8× → 1.55×`, alpha `0.38 → 0.0`, `360ms`); 4–6 tiny warm matte sparkle dots burst gently outward (`24px` radius). | Gives rich *micro-closure* without obstructing adjacent cells. |
| `wrongOrder(expected)` | Attempted tile executes a soft horizontal damped oscillation (`±5px`, `gentleBump`, `300ms`); **simultaneously**, the `expected` tile emits a friendly 2-pulse warm golden halo so the player immediately spots where to go next. | Zero red flash, zero punishment. |
| `blocked` | Leading ribbon tip rubber-bands `3.5px` toward blocked edge and settles back (`gentleBump`, `240ms`). | Physical tactile boundary feel. |
| `reachedEndWithEmptyCells` | All remaining unfilled empty cells gently breathe (`cellEmpty → cellEmptyPulse → cellEmpty`, `2 cycles`, `700ms`) + calm non-blocking pill toast (`"Tüm kareleri doldur"`). | Leverages Zeigarnik visual cue directly on the gaps. |
| `hintApplied` | If rewind needed, wrong tail retracts smoothly (`140ms`); suggested cells illuminate sequentially (`60ms` stagger) with warm golden dotted trail & breathing arrow ring (`hintGlow`). | Respects player flow; clears automatically once followed. |
| **3D Button Tap** | Button face translates down `3.5px` on `pointerDown` (visually flattening `actionBtnLip` like a real wooden keycap) and rebounds via `buttonPress` on release. | Dream Games tactile craftsmanship. |
| `levelWon` | **Phase 1 (0–450ms):** Sequential celebration wave travels along the completed path `1 → N` (`42ms` per cell stagger, scale `1.0 → 1.08 → 1.0` via `celebrationWave`, subtle brightness sheen). **Phase 2 (120–900ms):** Soft warm paper confetti petals (using the level's own checkpoint colors, gravity-gentle flutter, zero loud casino flash). **Phase 3 (520ms):** Calm frosted parchment victory sheet glides in (`sheetModal`) showing level time, best time badge, and a single crisp primary `Sonraki Seviye` button. | Unforgettable calm dopamine climax. |

---

## 6. Psychoacoustic & Haptic Choreography

Aligned directly with `assets/audio/*.wav` and `lib/audio/sound_engine.dart`.

### 6.1 Psychoacoustic Synthesis Principles
- **Why C Major Pentatonic (C–D–E–G–A)?** Zero semitones (no minor seconds / tritones) eliminates tonal dissonance and cortisol-inducing harmonic tension; consecutive steps along any drag path form an inherently consonant, soothing melodic gesture (same psychoacoustic architecture as *Monument Valley* and *Two Dots*).
- **Timbre & Mixing Rules:** Warm wooden marimba / kalimba / soft glass-celesta envelopes (smooth `2–5ms` soft-mallet attack, natural exponential decay, fundamental + gentle 2nd/3rd harmonics only). **Strictly forbid** harsh square/sawtooth waves, metallic casino coin clinks, or shrill buzzers. Peak normalized at `~0.65` (`16-bit 44.1 kHz` mono PCM) so rapid dragging never clips or fatigues the ear.

### 6.2 Exact Pitch, Audio Asset & Haptic Choreography Map
| Game Action / Event | Audio Asset | Exact Pitch / Musical Structure | Duration | Flutter Haptic (`HapticFeedback`) | Notes |
|---|---|---|---:|---|---|
| **Path Step (`stepForward`)** | `step_0.wav` … `step_7.wav` | C5 Pentatonic ascending cycle (`pathLength % 8`): **C5** (`523.25 Hz`), **D5** (`587.33 Hz`), **E5** (`659.25 Hz`), **G5** (`783.99 Hz`), **A5** (`880.00 Hz`), **C6** (`1046.50 Hz`), **D6** (`1174.66 Hz`), **E6** (`1318.51 Hz`) | `~110 ms` | `selectionClick()` | Rotating audio pool; throttle rapid haptics at `>= 35ms` interval so fast swipes feel silky. |
| **Checkpoint Hit (`1..10`)** | `node_hit_1.wav` … `node_hit_10.wav` | Lush glass-marimba chime with soft fifth/octave bloom ascending 2 octaves of C-major pentatonic: `1` **C5** (`523.25`), `2` **D5** (`587.33`), `3` **E5** (`659.25`), `4` **G5** (`783.99`), `5` **A5** (`880.00`), `6` **C6** (`1046.50`), `7` **D6** (`1174.66`), `8` **E6** (`1318.51`), `9` **G6** (`1567.98`), `10` **A6** (`1760.00`) | `~280 ms` | `lightImpact()` (`mediumImpact()` on final `N`) | Clear melodic landmark rewarding each numbered milestone. |
| **Backtrack / Undo (`stepBack`)** | `undo.wav` | Soft descending wooden double-tick: **G4** (`392.00 Hz`) → **E4** (`329.63 Hz`) | `~130 ms` | `selectionClick()` | Gentle downward interval signals retraction without failure. |
| **Invalid Order / Blocked (`wrongOrder`, `blocked`)** | `bump.wav` | Ultra-soft muffled low wood thud (`~150 Hz` damped sine) | `~90 ms` | `lightImpact()` (debounced `180ms`) | Physical wooden tap — calm, never an angry buzz. |
| **Hint Activated (`hintApplied`)** | `hint.wav` | Shimmering celesta/harp perfect fifth bloom: **E5** (`659.25 Hz`) → **B5** (`987.77 Hz`) | `~420 ms` | `mediumImpact()` | Inviting, warm illumination cue. |
| **Level Completed (`levelWon`)** | `win.wav` | Restorative **Cmaj9** arpeggio shimmer: **C5** (`523.25`) → **E5** (`659.25`) → **G5** (`783.99`) → **B5** (`987.77`) → **D6** (`1174.66`) → **G6** (`1567.98`) | `~1400 ms` | Cascading 3-beat rhythm: `lightImpact` (`0ms`) → `lightImpact` (`90ms`) → `mediumImpact` (`200ms`) | Warm major-9th resolution maximizes serenity & reward without loud fanfare. |
| **UI Button Tap** | `step_0.wav` (at 0.45 vol) | Soft **C5** muted tap | `~90 ms` | `selectionClick()` | Unifies UI buttons with the tactile board world. |

---

## 7. Turkish Micro-Copy & Calm Tone-of-Voice Guide

**Tone Principles:** Natural, concise, warm Turkish. No translated corporate jargon, no exclamation-mark spam, no shaming error copy, and full Turkish orthography (`İ`, `ı`, `ğ`, `ş`, `ü`, `ö`, `ç`).

| Context / UI Slot | Turkish Copy | Design / UX Notes |
|---|---|---|
| **App Title** | `Dots` | Minimalist wordmark; subtitle: `Sakin Sayı Bulmacası` |
| **Home Primary CTA** | `Devam Et` / `Oyna` | `Devam Et` if campaign started, `Oyna` on first launch |
| **Home Secondary Modes** | `Seviyeler` · `Sonsuz Mod` | Clean 2-pill or card navigation |
| **Top Level Header (Campaign)** | `SEVİYE {n}` | Uppercase with `+1.8` tracking (e.g. `SEVİYE 1`) |
| **Top Level Header (Endless)** | `SONSUZ #{n}` | Shows endless puzzle index cleanly |
| **Grid Size Pill (Endless)** | `3×3 Rahat` · `4×4 Dengeli` · `5×5 Usta` | Lets player pick their Flow Channel comfort tier |
| **Action Buttons (Tooltip / Semantics)** | `İpucu` · `Geri Al` · `Sıfırla` | Accessible `Semantics` labels matching icons |
| **Level 1 Contextual Prompt** | `1'den başla, tüm kareleri sırayla doldur` | Single quiet line under board on Level 1; fades out automatically after reaching `2` |
| **Wrong Order Toast (`wrongOrder`)** | `Sıradaki sayı: {expected}` | Calm directional nudge, `1.6s` subtle floating pill |
| **End Reached, Empty Cells Left** | `Tüm kareleri doldur` | Accompanies gentle empty-cell pulse |
| **Hint Applied (Normal)** | `Sonraki adımlar işaretlendi` | Subtle non-blocking confirmation |
| **Hint Applied (Rewind Needed)** | `Yol düzeltildi, buradan devam et` | Explains automatic rewind kindly |
| **Win Card Stat Labels** | `Süre` · `En İyi` · `İpucu` | Tabular figures for `00:24` |
| **New Record Badge** | `Yeni En İyi Süre` | Subtle warm gold pill (no flashy trophy clutter) |
| **Win Card Primary / Secondary CTA** | `Sonraki Seviye` · `Tekrar Oyna` | On Level 10 finale: `Sonsuz Moda Geç` |
| **Campaign Finale Subtext (Lv. 10)** | `Tüm seviyeleri tamamladın. Sonsuz Mod seni bekliyor.` | Warm closure celebrating completion |
| **Settings Sheet Labels** | `Ses Efektleri` · `Titreşim` · `Nasıl Oynanır` | Clean toggle rows with rounded switches |
| **How to Play (3 ultra-short rules)** | 1. `Sayıları 1'den başlayarak sırayla birleştir.`<br>2. `Çizgi kendi üzerinden geçemez; geri çekerek düzeltebilirsin.`<br>3. `Son sayıya ulaştığında boş kare kalmamalı.` | Concise visual-first sheet (only opened on demand) |

### Rotating Calm Victory Headlines (Prevents Robotic Repetition)
Rotate deterministically by `(levelIndex + completedCount) % messages.length`:
1. `Harika bir akış`
2. `Kusursuz denge`
3. `Çok temiz çözdün`
4. `Güzel odaklandın`
5. `Zihnin açıldı`
6. `Tam isabet`
7. `Sakin ve net`
8. `Bütün kareler tamam`

---

## 8. Implementation Checklist for `ui_craft` & `audio_craft`
- [ ] **Colors:** Import exact `DotsColors` constants — never use `#FFFFFF` as the page background or `#000000` for inks.
- [ ] **Fonts:** Load `GoogleFonts.fredoka` (NOT `fredokaOne`) for numerals/titles and `GoogleFonts.nunito` with `FontFeature.tabularFigures()` for the timer pill; verify Turkish glyphs (`İ, ı, ş, ğ, ü, ö, ç`).
- [ ] **Board Fidelity:** Dock the timer pill at the board's top-left edge, render 3D extruded bottom lips (`lip` color) on checkpoint tiles and bottom action buttons, render 22% pastel cell tints beneath the continuous rainbow gradient ribbon.
- [ ] **Motion:** Use `SpringSimulation` with `DotsMotion` springs (or `Curves.easeOutCubic` / `Curves.easeOutBack` equivalents where implicit) and keep all gestures 100% interruptible.
- [ ] **Audio + Haptics:** Map every `MoveEvent` in `GameController` to the exact table in §6.2, respecting `soundEnabled` and `hapticsEnabled` toggles safely across iOS, Android, and Web.
