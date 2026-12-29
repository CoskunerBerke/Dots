import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../models/puzzle_models.dart';
import 'hamiltonian_solver.dart';

/// Computes smart, player-respecting hints for Dots.
///
/// Strategy:
/// 1. O(n) fast path when [currentPath] matches a prefix of [PuzzleLevel.canonicalSolution].
/// 2. Solves from [currentPath] via [HamiltonianSolver] so creative alternate routes
///    are respected rather than forced back onto the canonical path.
/// 3. If [currentPath] is a dead-end, binary-searches the longest solvable prefix
///    and returns a rewind suggestion (`requiresRewind: true`) plus the next moves.
class HintEngine {
  const HintEngine._();

  static HintSuggestion computeHint(
    PuzzleLevel level,
    List<GridCoord> currentPath, {
    int maxSteps = 3,
    int maxNodes = HamiltonianSolver.defaultMaxNodes,
  }) {
    final clampedMaxSteps = maxSteps < 1 ? 1 : maxSteps;
    final canonical = level.canonicalSolution;

    // Defensive fallback for an empty path.
    if (currentPath.isEmpty) {
      final count = math.min(clampedMaxSteps, canonical.length);
      return HintSuggestion(
        requiresRewind: false,
        rewindToIndex: 0,
        suggestedNextCells: canonical.sublist(0, count),
        fullSolutionFromPrefix: canonical,
        isFromCanonical: true,
      );
    }

    // Already solved.
    if (HamiltonianSolver.isValidFullSolution(level, currentPath)) {
      return HintSuggestion(
        requiresRewind: false,
        rewindToIndex: currentPath.length - 1,
        suggestedNextCells: const <GridCoord>[],
        fullSolutionFromPrefix: currentPath,
        isFromCanonical: listEquals(currentPath, canonical),
      );
    }

    // 1. O(n) fast path: currentPath is a prefix of canonicalSolution.
    final canonicalMatchLen = _longestCommonPrefixLength(currentPath, canonical);
    if (canonicalMatchLen == currentPath.length) {
      final endIdx = math.min(
        canonical.length,
        currentPath.length + clampedMaxSteps,
      );
      return HintSuggestion(
        requiresRewind: false,
        rewindToIndex: currentPath.length - 1,
        suggestedNextCells: canonical.sublist(currentPath.length, endIdx),
        fullSolutionFromPrefix: canonical,
        isFromCanonical: true,
      );
    }

    // 2. Check if the player's creative alternate route is still solvable.
    if (HamiltonianSolver.isValidPrefix(level, currentPath) &&
        currentPath.last != level.endCoord) {
      final solved = HamiltonianSolver.solveFromPrefix(
        level,
        currentPath,
        maxNodes: maxNodes,
      );
      if (solved.isSolved) {
        final full = solved.solution!;
        final endIdx = math.min(
          full.length,
          currentPath.length + clampedMaxSteps,
        );
        return HintSuggestion(
          requiresRewind: false,
          rewindToIndex: currentPath.length - 1,
          suggestedNextCells: full.sublist(currentPath.length, endIdx),
          fullSolutionFromPrefix: full,
          isFromCanonical: false,
        );
      }
    }

    // 3. Dead-end: find the longest solvable prefix via binary search.
    // Because solvability is monotonic in prefix length, if prefix[0..k) is
    // solvable then all shorter prefixes are also solvable.
    if (canonicalMatchLen == 0) {
      // Path did not even start at startCoord; fall back to canonical from index 0.
      final endIdx = math.min(canonical.length, 1 + clampedMaxSteps);
      return HintSuggestion(
        requiresRewind: true,
        rewindToIndex: 0,
        suggestedNextCells: canonical.sublist(1, endIdx),
        fullSolutionFromPrefix: canonical,
        isFromCanonical: true,
      );
    }

    var loLen = canonicalMatchLen;
    var loSolution = canonical;
    var hiLen = currentPath.length - 1;

    while (loLen < hiLen) {
      final mid = (loLen + hiLen + 1) >> 1;
      final prefix = currentPath.sublist(0, mid);
      final attempt = HamiltonianSolver.solveFromPrefix(
        level,
        prefix,
        maxNodes: maxNodes,
      );
      if (attempt.isSolved) {
        loLen = mid;
        loSolution = attempt.solution!;
      } else {
        hiLen = mid - 1;
      }
    }

    final rewindToIndex = loLen - 1;
    final endIdx = math.min(loSolution.length, loLen + clampedMaxSteps);
    return HintSuggestion(
      requiresRewind: true,
      rewindToIndex: rewindToIndex,
      suggestedNextCells: loSolution.sublist(loLen, endIdx),
      fullSolutionFromPrefix: loSolution,
      isFromCanonical: identical(loSolution, canonical) ||
          listEquals(loSolution, canonical),
    );
  }

  static int _longestCommonPrefixLength(
    List<GridCoord> a,
    List<GridCoord> b,
  ) {
    final limit = math.min(a.length, b.length);
    var i = 0;
    while (i < limit && a[i] == b[i]) {
      i++;
    }
    return i;
  }
}
