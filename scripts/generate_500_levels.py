#!/usr/bin/env python3
"""
Nokto (Connect Games) — Mathematical 500-Level Hamiltonian Path (Zip) Generator & Verifier.

Generates, mathematically verifies, deduplicates, and smoothly difficulty-orders
500 distinct, 100% uniquely solvable Hamiltonian Path puzzles (Levels 1..500)
into compact JSON (`assets/levels/levels_500.json`) using ONLY Python stdlib.

Tier Progression (500 levels total):
  Tier 1 (L1..8,     8 levels): 2x2 — 3 dots (L1..4) -> 2 dots (L5..8)
  Tier 2 (L9..40,   32 levels): 3x3 — 6 -> 5 -> 4 dots
         (Mathematical proof: on 3x3, every valid (start, end) pair has exactly 2
          Hamiltonian paths; a 3-dot puzzle fixes only start, end, and one interior
          vertex which EVERY Hamiltonian path visits, so solutions == 2 always.
          4 dots is the mathematical minimum for uniqueness on 3x3.)
  Tier 3 (L41..125, 85 levels): 4x4 — 8 -> 7 -> 6 -> 5 -> 4 dots
  Tier 4 (L126..275,150 levels): 5x5 — 11 -> 10 -> 9 -> 8 -> 7 -> 6 dots
  Tier 5 (L276..420,145 levels): 6x6 — 14 -> 13 -> 12 -> 11 -> 10 -> 9 -> 8 dots
  Tier 6 (L421..500, 80 levels): 7x7 — 16 -> 15 -> 14 -> 13 -> 12 -> 11 -> 10 dots

Usage:
  python scripts/generate_500_levels.py                  # Generate + verify
  python scripts/generate_500_levels.py --verify         # Verify existing JSON only
  python scripts/generate_500_levels.py --output path.json
"""

from __future__ import annotations

import argparse
import itertools
import json
import math
import os
import random
import statistics
import sys
import time
from collections import deque
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Set, Tuple

MASTER_SEED = 20261230  # Deterministic reproducible build
DEFAULT_OUTPUT = Path("assets/levels/levels_500.json")


class BitboardGrid:
    """Fast bitboard-accelerated exact solver & backbite path sampler for square grids <= 7x7."""

    def __init__(self, rows: int, cols: int) -> None:
        assert rows == cols and 2 <= rows <= 7
        self.rows = rows
        self.cols = cols
        self.n = rows * cols
        self.all_mask = (1 << self.n) - 1
        self.not_col0 = 0
        self.not_col_last = 0
        self.adj: List[List[int]] = [[] for _ in range(self.n)]
        self.adj_mask: List[int] = [0] * self.n
        self.coords: List[Tuple[int, int]] = [divmod(i, cols) for i in range(self.n)]
        self.dist: List[List[int]] = [[0] * self.n for _ in range(self.n)]
        self.corners: Set[int] = {0, cols - 1, (rows - 1) * cols, rows * cols - 1}

        # Precompute D4 dihedral symmetry lookup tables (8 transformations)
        self.d4_maps: List[List[int]] = []
        for flip in (False, True):
            for rot in range(4):
                mapping = [0] * self.n
                for idx in range(self.n):
                    r, c = divmod(idx, cols)
                    if flip:
                        c = cols - 1 - c
                    for _ in range(rot):
                        r, c = c, rows - 1 - r
                    mapping[idx] = r * cols + c
                self.d4_maps.append(mapping)

        for i in range(self.n):
            r, c = self.coords[i]
            if c > 0:
                self.not_col0 |= 1 << i
            if c < cols - 1:
                self.not_col_last |= 1 << i
            # Deterministic neighbor order matching Dart GridCoord.orthogonalNeighbors:
            # up, right, down, left
            for dr, dc in ((-1, 0), (0, 1), (1, 0), (0, -1)):
                nr, nc = r + dr, c + dc
                if 0 <= nr < rows and 0 <= nc < cols:
                    j = nr * cols + nc
                    self.adj[i].append(j)
                    self.adj_mask[i] |= 1 << j
            for j in range(self.n):
                r2, c2 = self.coords[j]
                self.dist[i][j] = abs(r - r2) + abs(c - c2)

    def dihedral_canonical_path(self, path: Sequence[int]) -> Tuple[int, ...]:
        """Canonical representative of path under all 8 D4 square symmetries."""
        best: Optional[Tuple[int, ...]] = None
        for m in self.d4_maps:
            cand = tuple(m[cell] for cell in path)
            if best is None or cand < best:
                best = cand
        assert best is not None
        return best

    def dihedral_canonical_cp(self, cp_list: Sequence[Tuple[int, int]]) -> Tuple[Tuple[int, int], ...]:
        """Canonical representative of checkpoint layout under all 8 D4 square symmetries."""
        best: Optional[Tuple[Tuple[int, int], ...]] = None
        for m in self.d4_maps:
            cand = tuple((m[cell], num) for cell, num in cp_list)
            if best is None or cand < best:
                best = cand
        assert best is not None
        return best

    def count_turns(self, path: Sequence[int]) -> int:
        cols = self.cols
        turns = 0
        prev_dr = (path[1] // cols) - (path[0] // cols)
        prev_dc = (path[1] % cols) - (path[0] % cols)
        for i in range(2, len(path)):
            dr = (path[i] // cols) - (path[i - 1] // cols)
            dc = (path[i] % cols) - (path[i - 1] % cols)
            if dr != prev_dr or dc != prev_dc:
                turns += 1
                prev_dr, prev_dc = dr, dc
        return turns

    def bend_indices(self, path: Sequence[int]) -> Set[int]:
        cols = self.cols
        bends: Set[int] = set()
        for i in range(1, len(path) - 1):
            dr1 = (path[i] // cols) - (path[i - 1] // cols)
            dc1 = (path[i] % cols) - (path[i - 1] % cols)
            dr2 = (path[i + 1] // cols) - (path[i] // cols)
            dc2 = (path[i + 1] % cols) - (path[i] % cols)
            if dr1 != dr2 or dc1 != dc2:
                bends.add(i)
        return bends

    def max_straight_run(self, path: Sequence[int]) -> int:
        cols = self.cols
        best = 1
        curr = 1
        prev_dr = (path[1] // cols) - (path[0] // cols)
        prev_dc = (path[1] % cols) - (path[0] % cols)
        for i in range(2, len(path)):
            dr = (path[i] // cols) - (path[i - 1] // cols)
            dc = (path[i] % cols) - (path[i - 1] % cols)
            if dr == prev_dr and dc == prev_dc:
                curr += 1
                if curr > best:
                    best = curr
            else:
                curr = 1
                prev_dr, prev_dc = dr, dc
        return best

    def snake_path(self) -> List[int]:
        path: List[int] = []
        for r in range(self.rows):
            if r % 2 == 0:
                for c in range(self.cols):
                    path.append(r * self.cols + c)
            else:
                for c in range(self.cols - 1, -1, -1):
                    path.append(r * self.cols + c)
        return path

    def spiral_path(self) -> List[int]:
        """Inward clockwise spiral starting at (0, 0)."""
        top, bottom, left, right = 0, self.rows - 1, 0, self.cols - 1
        path: List[int] = []
        while top <= bottom and left <= right:
            for c in range(left, right + 1):
                path.append(top * self.cols + c)
            top += 1
            for r in range(top, bottom + 1):
                path.append(r * self.cols + right)
            right -= 1
            if top <= bottom:
                for c in range(right, left - 1, -1):
                    path.append(bottom * self.cols + c)
                bottom -= 1
            if left <= right:
                for r in range(bottom, top - 1, -1):
                    path.append(r * self.cols + left)
                left += 1
        return path

    def backbite_path(self, rng: random.Random, steps: int = 900, seed_spiral: bool = False) -> List[int]:
        """Ergodic Hamiltonian path sampler via random backbite Markov chain mutations."""
        base = self.spiral_path() if seed_spiral else self.snake_path()
        # Apply random D4 symmetry to the initial seed
        sym = rng.choice(self.d4_maps)
        path = [sym[cell] for cell in base]
        if rng.random() < 0.5:
            path.reverse()

        adj = self.adj
        for _ in range(steps):
            if rng.random() < 0.5:
                end = path[-1]
                nb = rng.choice(adj[end])
                if nb == path[-2]:
                    continue
                idx = path.index(nb)
                path[idx + 1 :] = reversed(path[idx + 1 :])
            else:
                start = path[0]
                nb = rng.choice(adj[start])
                if nb == path[1]:
                    continue
                idx = path.index(nb)
                path[:idx] = reversed(path[:idx])
        return path

    def enumerate_all_paths(self) -> List[Tuple[int, ...]]:
        """Exhaustively enumerate all directed Hamiltonian paths (fast for 2x2..4x4)."""
        n = self.n
        adj = self.adj
        paths: List[Tuple[int, ...]] = []
        vis = [False] * n
        buf: List[int] = []

        def dfs(u: int) -> None:
            if len(buf) == n:
                paths.append(tuple(buf))
                return
            for v in adj[u]:
                if not vis[v]:
                    vis[v] = True
                    buf.append(v)
                    dfs(v)
                    buf.pop()
                    vis[v] = False

        for start in range(n):
            # Parity skip for odd-sized grids
            if (n & 1) and ((self.coords[start][0] + self.coords[start][1]) & 1) != 0:
                continue
            vis[start] = True
            buf.append(start)
            dfs(start)
            buf.pop()
            vis[start] = False
        return paths

    def count_solutions(
        self,
        cp_list: Sequence[Tuple[int, int]],
        limit: int = 2,
        max_nodes: int = 60000,
        use_manhattan_bound: bool = True,
    ) -> Tuple[int, int, bool, List[List[int]]]:
        """
        Exact backtracking Hamiltonian path solver with zero-false-negative pruning:
          1. Checkerboard parity check at root.
          2. Optional O(1) Manhattan suffix lower bound (disabled when benchmarking
             exact Dart HamiltonianSolver parity).
          3. O(1) bit-parallel degree-0 and forced-degree-1 dead-end pruning.
          4. Bitboard single-component unvisited BFS connectivity pruning.
          5. Warnsdorff + Manhattan-to-next-checkpoint move ordering (identical to Dart).

        Returns: (solution_count, nodes_visited, hit_budget, found_solutions)
        """
        n = self.n
        cols = self.cols
        all_mask = self.all_mask
        not_col0 = self.not_col0
        not_col_last = self.not_col_last
        adj = self.adj
        adj_mask = self.adj_mask
        dist = self.dist

        max_num = len(cp_list)
        if max_num < 2:
            return 0, 0, False, []

        cp_at = [0] * n
        cp_cell = [0] * (max_num + 1)
        for cell, num in cp_list:
            cp_at[cell] = num
            cp_cell[num] = cell

        start_cell = cp_cell[1]
        end_cell = cp_cell[max_num]
        end_bit = 1 << end_cell

        # Root checkerboard parity check
        sr, sc = self.coords[start_cell]
        er, ec = self.coords[end_cell]
        start_p = (sr + sc) & 1
        end_p = (er + ec) & 1
        if ((start_p + (n - 1)) & 1) != end_p:
            return 0, 0, False, []
        if (n & 1) and start_p != 0:
            return 0, 0, False, []

        suffix_dist = [0] * (max_num + 2)
        if use_manhattan_bound:
            for k in range(max_num - 1, 0, -1):
                suffix_dist[k] = suffix_dist[k + 1] + dist[cp_cell[k]][cp_cell[k + 1]]

        nodes = 0
        hit_budget = False
        solutions: List[List[int]] = []
        path = [0] * n
        path[0] = start_cell

        def dfs(curr: int, depth: int, next_exp: int, unvisited: int) -> None:
            nonlocal nodes, hit_budget
            if len(solutions) >= limit or hit_budget:
                return
            nodes += 1
            if nodes > max_nodes:
                hit_budget = True
                return

            remaining = n - depth
            if remaining == 1:
                if (adj_mask[curr] & end_bit) and (unvisited == end_bit) and next_exp == max_num:
                    path[depth] = end_cell
                    solutions.append(path.copy())
                return

            if use_manhattan_bound:
                target = cp_cell[next_exp]
                if dist[curr][target] + suffix_dist[next_exp] > remaining:
                    return

            # Bitboard degree-0 / forced-degree-1 check across all cells simultaneously
            a = (unvisited & not_col0) >> 1
            b = (unvisited & not_col_last) << 1
            c = unvisited >> cols
            d = (unvisited << cols) & all_mask

            s1 = a | b
            c1 = a & b
            s2 = c | d
            c2 = c & d
            ge1 = s1 | s2
            ge2 = c1 | c2 | (s1 & s2)

            if end_bit & ~ge1:
                return
            non_end = unvisited & ~end_bit
            if non_end & ~ge1:
                return

            deg1 = non_end & ge1 & ~ge2
            forced = -1
            if deg1:
                if deg1 & ~adj_mask[curr]:
                    return
                if deg1 & (deg1 - 1):
                    return
                forced = deg1.bit_length() - 1

            # Bitboard single-component connectivity BFS over unvisited cells
            seed_bits = adj_mask[curr] & unvisited
            if not seed_bits:
                return
            seed = seed_bits & -seed_bits
            reached = seed
            frontier = seed
            while frontier:
                nxt = (
                    ((frontier & not_col0) >> 1)
                    | ((frontier & not_col_last) << 1)
                    | (frontier >> cols)
                    | ((frontier << cols) & all_mask)
                ) & unvisited & ~reached
                reached |= nxt
                frontier = nxt
            if reached != unvisited:
                return

            if forced != -1:
                cp = cp_at[forced]
                if cp != 0 and cp != next_exp:
                    return
                next_e = next_exp + 1 if cp == next_exp else next_exp
                path[depth] = forced
                dfs(forced, depth + 1, next_e, unvisited ^ (1 << forced))
                return

            target = cp_cell[next_exp]
            dist_t = dist[target]
            cands: List[Tuple[int, int, int]] = []
            for nb in adj[curr]:
                nb_bit = 1 << nb
                if not (unvisited & nb_bit):
                    continue
                cp = cp_at[nb]
                if cp != 0:
                    if cp != next_exp or cp == max_num:
                        continue
                deg = (adj_mask[nb] & unvisited).bit_count()
                cands.append(((deg << 8) + dist_t[nb], nb, cp))

            if len(cands) > 1:
                cands.sort()

            for _, nb, cp in cands:
                next_e = next_exp + 1 if cp == next_exp else next_exp
                path[depth] = nb
                dfs(nb, depth + 1, next_e, unvisited ^ (1 << nb))
                if len(solutions) >= limit or hit_budget:
                    return

        dfs(start_cell, 1, 2, all_mask ^ (1 << start_cell))
        return len(solutions), nodes, hit_budget, solutions


@dataclass
class LevelCandidate:
    rows: int
    cols: int
    dots: int
    cp: List[Tuple[int, int]]
    sol: List[int]
    turns: int
    dart_nodes: int
    max_gap: int
    gap_std: float
    interior_endpoints: int
    composite_score: float


def compute_gap_metrics(cp_indices: Sequence[int]) -> Tuple[int, float]:
    gaps = [cp_indices[i + 1] - cp_indices[i] for i in range(len(cp_indices) - 1)]
    max_gap = max(gaps) if gaps else 0
    if len(gaps) <= 1:
        return max_gap, 0.0
    return max_gap, statistics.pstdev(gaps)


def make_candidate(
    grid: BitboardGrid,
    sol: Sequence[int],
    cp_indices: Sequence[int],
    dart_nodes: int,
) -> LevelCandidate:
    s_idx = sorted(cp_indices)
    cp = [(sol[i], k + 1) for k, i in enumerate(s_idx)]
    turns = grid.count_turns(sol)
    max_gap, gap_std = compute_gap_metrics(s_idx)
    interior_endpoints = (0 if sol[0] in grid.corners else 1) + (
        0 if sol[-1] in grid.corners else 1
    )
    # Composite difficulty within a fixed (grid_size, dots) bucket:
    # Higher Dart solver nodes (log-scaled), more turns, longer unguided runs,
    # and interior start/end positions increase player cognitive load smoothly.
    composite = (
        math.log1p(dart_nodes) * 3.2
        + turns * 0.65
        + max_gap * 0.35
        + interior_endpoints * 0.45
    )
    return LevelCandidate(
        rows=grid.rows,
        cols=grid.cols,
        dots=len(cp),
        cp=cp,
        sol=list(sol),
        turns=turns,
        dart_nodes=dart_nodes,
        max_gap=max_gap,
        gap_std=gap_std,
        interior_endpoints=interior_endpoints,
        composite_score=composite,
    )


def cegar_find_unique_puzzle(
    grid: BitboardGrid,
    path: Sequence[int],
    target_dots: int,
    rng: random.Random,
    fast_max_nodes: int = 30000,
    dart_max_nodes: int = 35000,
) -> Optional[LevelCandidate]:
    """
    Counterexample-Guided Checkpoint Refinement (CEGAR) + spacing-aware thinning.

    1. Seeds checkpoints near evenly spaced bends along `path`.
    2. Iteratively runs the exact solver (limit=2); whenever a second solution `alt`
       is found, adds checkpoint(s) that mathematically eliminate `alt`.
    3. Greedily thins checkpoints back down to `target_dots`, prioritizing removal
       of tightly clumped dots so the final layout is cleanly spread and every dot
       meaningfully constrains the solution space.
    4. Final verification under exact Dart solver rules (`use_manhattan_bound=False`)
       guaranteeing `solutions == 1` and `hit_budget == False`.
    """
    n = grid.n
    path_list = list(path)
    pos_in_path = [0] * n
    for idx, cell in enumerate(path_list):
        pos_in_path[cell] = idx
    bends = grid.bend_indices(path_list)

    indices: Set[int] = {0, n - 1}
    if target_dots > 2:
        step = (n - 1) / (target_dots - 1)
        for k in range(1, target_dots - 1):
            ideal = round(k * step)
            # Small jitter for variety while preferring path bends
            jitter = rng.choice((-1, 0, 0, 1))
            aim = max(1, min(n - 2, ideal + jitter))
            best = min(
                (i for i in range(1, n - 1) if i not in indices),
                key=lambda i: (abs(i - aim) - (0.65 if i in bends else 0.0), abs(i - aim)),
            )
            indices.add(best)

    def make_cp(idxs: Set[int]) -> List[Tuple[int, int]]:
        s = sorted(idxs)
        return [(path_list[i], k + 1) for k, i in enumerate(s)]

    max_expand = min(n - 2, max(target_dots + 9, 22))
    # Phase 1: CEGAR expand until proven unique
    for _ in range(28):
        cp = make_cp(indices)
        cnt, _, hit, sols = grid.count_solutions(
            cp, limit=2, max_nodes=fast_max_nodes, use_manhattan_bound=True
        )
        if cnt == 1 and not hit:
            break
        if hit:
            s = sorted(indices)
            best_gap = max(range(len(s) - 1), key=lambda j: s[j + 1] - s[j])
            mid = (s[best_gap] + s[best_gap + 1]) // 2
            if mid not in indices and 0 < mid < n - 1:
                indices.add(mid)
            else:
                return None
        elif cnt >= 2:
            alt = sols[0] if sols[0] != path_list else sols[1]
            pos_alt = [0] * n
            for i, cell in enumerate(alt):
                pos_alt[cell] = i
            s = sorted(indices)
            cp_alt_pos = [pos_alt[path_list[i]] for i in s]
            single_killers: List[int] = []
            for seg in range(len(s) - 1):
                lo_p, hi_p = s[seg], s[seg + 1]
                lo_a, hi_a = cp_alt_pos[seg], cp_alt_pos[seg + 1]
                for i in range(lo_p + 1, hi_p):
                    pa = pos_alt[path_list[i]]
                    if not (lo_a < pa < hi_a):
                        single_killers.append(i)
            if single_killers:
                # Prefer a bend killer that splits a wide gap
                pick = rng.choice(single_killers)
                indices.add(pick)
            else:
                first_diff = next(i for i in range(n) if path_list[i] != alt[i])
                idx2 = pos_in_path[alt[first_diff]]
                indices.add(first_diff)
                indices.add(idx2)
        else:
            return None

        if len(indices) > max_expand:
            return None
    else:
        return None

    # Phase 2: Spacing-aware greedy thinning down to target_dots
    while len(indices) > target_dots:
        s = sorted(indices)
        pos_in_s = {val: k for k, val in enumerate(s)}
        removable = [i for i in s if i != 0 and i != n - 1]
        rng.shuffle(removable)
        # Try removing tightest-clumped checkpoints first so surviving dots stay well-spaced
        removable.sort(
            key=lambda i: (
                min(i - s[pos_in_s[i] - 1], s[pos_in_s[i] + 1] - i),
                (s[pos_in_s[i] + 1] - s[pos_in_s[i] - 1]),
                1 if i in bends else 0,
            )
        )
        removed = False
        for cand in removable:
            trial = indices - {cand}
            cnt, _, hit, _ = grid.count_solutions(
                make_cp(trial), limit=2, max_nodes=fast_max_nodes, use_manhattan_bound=True
            )
            if cnt == 1 and not hit:
                indices = trial
                removed = True
                break
        if not removed:
            return None

    if len(indices) != target_dots:
        return None

    # Final strict Dart-equivalent verification (no Manhattan shortcut)
    cp = make_cp(indices)
    cnt_dart, nodes_dart, hit_dart, sols_dart = grid.count_solutions(
        cp, limit=2, max_nodes=dart_max_nodes, use_manhattan_bound=False
    )
    if cnt_dart != 1 or hit_dart or sols_dart[0] != path_list:
        return None

    return make_candidate(grid, path_list, sorted(indices), nodes_dart)


def generate_tier1_2x2() -> List[LevelCandidate]:
    """
    Tier 1: Levels 1..8 (8 levels) — 2x2 (4 cells).
    Uses ALL 8 distinct directed Hamiltonian paths on 2x2:
      - L1..L4: 3 dots (1..3), 4 distinct start corners & orientations
      - L5..L8: 2 dots (1..2), 4 distinct start corners & orientations
    Every level has strictly 1 unique solution and distinct canonical path.
    """
    g = BitboardGrid(2, 2)
    specs = [
        # L1..L4 (3 dots) — alternating CW/CCW from all 4 corners
        ([0, 1, 3, 2], [0, 1, 3]),  # L1: start TL CW, cp at 0->1->2
        ([1, 0, 2, 3], [0, 2, 3]),  # L2: start TR CCW, cp at 1->2->3
        ([3, 2, 0, 1], [0, 1, 3]),  # L3: start BR CW, cp at 3->2->1
        ([2, 3, 1, 0], [0, 2, 3]),  # L4: start BL CCW, cp at 2->1->0
        # L5..L8 (2 dots) — remaining 4 Hamiltonian paths (teaches wrapping all 4 cells!)
        ([0, 2, 3, 1], [0, 3]),     # L5: start TL CCW, end TR
        ([1, 3, 2, 0], [0, 3]),     # L6: start TR CW, end TL
        ([3, 1, 0, 2], [0, 3]),     # L7: start BR CCW, end BL
        ([2, 0, 1, 3], [0, 3]),     # L8: start BL CW, end BR
    ]
    out: List[LevelCandidate] = []
    for sol, cp_idxs in specs:
        cp = [(sol[i], k + 1) for k, i in enumerate(cp_idxs)]
        cnt, nodes, hit, sols = g.count_solutions(
            cp, limit=2, max_nodes=1000, use_manhattan_bound=False
        )
        assert cnt == 1 and not hit and sols[0] == sol, f"2x2 invalid: {sol} {cp}"
        out.append(make_candidate(g, sol, cp_idxs, nodes))
    return out


def generate_tier2_3x3(rng: random.Random) -> List[LevelCandidate]:
    """
    Tier 2: Levels 9..40 (32 levels) — 3x3 (9 cells).
    Tapers smoothly 6 dots (10) -> 5 dots (11) -> 4 dots (11) across 32 distinct
    canonical solutions (out of all 40 3x3 Hamiltonian paths), all strictly unique.
    """
    g = BitboardGrid(3, 3)
    all_paths = g.enumerate_all_paths()
    assert len(all_paths) == 40

    # Categorize all 40 3x3 paths cleanly by endpoint geometry:
    # - 8 opposite-corner snakes (Manhattan distance 4 between start and end)
    # - 16 spirals / reverse spirals (start or end at center cell 4)
    # - 16 adjacent-corner U-weaves (Manhattan distance 2 between start and end)
    spirals = [p for p in all_paths if (p[0] == 4 or p[-1] == 4)]
    snakes = [
        p for p in all_paths if p[0] != 4 and p[-1] != 4 and g.dist[p[0]][p[-1]] == 4
    ]
    weaves = [
        p for p in all_paths if p[0] != 4 and p[-1] != 4 and g.dist[p[0]][p[-1]] == 2
    ]
    assert len(snakes) == 8 and len(spirals) == 16 and len(weaves) == 16

    rng.shuffle(snakes)
    rng.shuffle(spirals)
    rng.shuffle(weaves)

    # Select 32 paths (minimizing repetitive snakes, keeping rich spirals & weaves):
    # Bucket 6 dots (10): 4 snakes + 4 spirals + 2 weaves (welcoming transition from 2x2)
    # Bucket 5 dots (11): 6 spirals + 5 weaves
    # Bucket 4 dots (11): 6 spirals + 5 weaves (Wait: weaves have 16 total, spirals 16 total ->
    #   using 4 snakes + 14 spirals + 14 weaves = 32 distinct paths!)
    # Even better: 4 snakes + 14 spirals + 14 weaves = 32!
    b6_paths = snakes[:4] + spirals[:4] + weaves[:2]
    b5_paths = spirals[4:9] + weaves[2:8]
    b4_paths = spirals[9:14] + weaves[8:14]
    assert len(b6_paths) == 10 and len(b5_paths) == 11 and len(b4_paths) == 11

    used_cp: Set[Tuple[Tuple[int, int], ...]] = set()
    used_sol: Set[Tuple[int, ...]] = set()

    def best_placement_for_path(path: Tuple[int, ...], dots: int) -> LevelCandidate:
        bends = g.bend_indices(path)
        valid_options: List[Tuple[float, LevelCandidate]] = []
        for mid in itertools.combinations(range(1, 8), dots - 2):
            idxs = (0,) + mid + (8,)
            cp = [(path[i], k + 1) for k, i in enumerate(idxs)]
            cp_key = tuple(cp)
            if cp_key in used_cp:
                continue
            cnt, nodes, hit, sols = g.count_solutions(
                cp, limit=2, max_nodes=5000, use_manhattan_bound=False
            )
            if cnt == 1 and not hit and sols[0] == list(path):
                cand = make_candidate(g, path, idxs, nodes)
                bend_hits = sum(1 for i in mid if i in bends)
                # Prefer clean even spacing (low gap_std), checkpoint bends, and rich deduction
                aesthetic = -cand.gap_std * 2.5 + bend_hits * 0.4 + math.log1p(nodes) * 0.5
                valid_options.append((aesthetic, cand))
        assert valid_options, f"No unique {dots}-dot placement for 3x3 path {path}"
        valid_options.sort(key=lambda x: x[0], reverse=True)
        # Slight randomized choice among top 2 for visual variety
        top_k = valid_options[: min(2, len(valid_options))]
        chosen = rng.choice(top_k)[1]
        used_cp.add(tuple(chosen.cp))
        used_sol.add(tuple(chosen.sol))
        return chosen

    result: List[LevelCandidate] = []
    for dots, bucket_paths in ((6, b6_paths), (5, b5_paths), (4, b4_paths)):
        cands = [best_placement_for_path(p, dots) for p in bucket_paths]
        cands.sort(key=lambda c: (c.composite_score, c.turns, c.dart_nodes))
        result.extend(cands)
    return result


def generate_tier3_4x4(rng: random.Random) -> List[LevelCandidate]:
    """
    Tier 3: Levels 41..125 (85 levels) — 4x4 (16 cells).
    Tapers smoothly 8 (15) -> 7 (17) -> 6 (18) -> 5 (18) -> 4 (17) dots.
    Uses only winding paths (turns >= 7, never boring 6-turn lawnmowers!),
    maximizes D4 dihedral orbit diversity, and verifies 85/85 strictly unique.
    """
    g = BitboardGrid(4, 4)
    all_paths = g.enumerate_all_paths()
    winding = [p for p in all_paths if g.count_turns(p) >= 7]

    # Group by dihedral orbit so we maximize distinct topologies before ever repeating an orbit
    orbits: Dict[Tuple[int, ...], List[Tuple[int, ...]]] = {}
    for p in winding:
        canon = g.dihedral_canonical_path(p)
        orbits.setdefault(canon, []).append(p)

    # Sort orbits by max turn count and shuffle within turn bands
    orbit_keys = list(orbits.keys())
    rng.shuffle(orbit_keys)
    for k in orbit_keys:
        rng.shuffle(orbits[k])

    # Pre-check which orbits support unique 4-dot puzzles (for the 17-level 4-dot finale)
    def best_4dot(path: Tuple[int, ...], used_cp: Set[Tuple[Tuple[int, int], ...]]) -> Optional[LevelCandidate]:
        bends = g.bend_indices(path)
        best_opt: Optional[Tuple[float, LevelCandidate]] = None
        for a, b in itertools.combinations(range(1, 15), 2):
            idxs = (0, a, b, 15)
            cp = [(path[i], k + 1) for k, i in enumerate(idxs)]
            if tuple(cp) in used_cp:
                continue
            cnt, nodes, hit, sols = g.count_solutions(
                cp, limit=2, max_nodes=8000, use_manhattan_bound=False
            )
            if cnt == 1 and not hit and sols[0] == list(path):
                cand = make_candidate(g, path, idxs, nodes)
                bend_hits = (1 if a in bends else 0) + (1 if b in bends else 0)
                score = -cand.gap_std * 1.8 + bend_hits * 0.4 + math.log1p(nodes) * 0.6
                if best_opt is None or score > best_opt[0]:
                    best_opt = (score, cand)
        return best_opt[1] if best_opt is not None else None

    used_sol: Set[Tuple[int, ...]] = set()
    used_cp: Set[Tuple[Tuple[int, int], ...]] = set()
    used_d4_cp: Set[Tuple[Tuple[int, int], ...]] = set()
    orbit_use_count: Dict[Tuple[int, ...], int] = {k: 0 for k in orbit_keys}

    def pick_next_path(min_turns: int, prefer_unused_orbit: bool = True) -> List[Tuple[Tuple[int, ...], Tuple[int, ...]]]:
        """Returns candidate (orbit_key, path) pairs ordered by lowest orbit reuse first."""
        items: List[Tuple[int, Tuple[int, ...], Tuple[int, ...]]] = []
        for ok in orbit_keys:
            use_c = orbit_use_count[ok]
            for p in orbits[ok]:
                if p not in used_sol and g.count_turns(p) >= min_turns:
                    items.append((use_c if prefer_unused_orbit else 0, ok, p))
                    break
        items.sort(key=lambda x: x[0])
        return [(ok, p) for _, ok, p in items]

    # Allocate hardest 4-dot bucket FIRST so we pick the strongest distinct-orbit 4-dot puzzles
    bucket_specs = [
        (4, 17, 8),
        (5, 18, 8),
        (6, 18, 8),
        (7, 17, 7),
        (8, 15, 7),
    ]
    buckets: Dict[int, List[LevelCandidate]] = {}

    for dots, count, min_turns in bucket_specs:
        chosen: List[LevelCandidate] = []
        for allow_d4_cp_reuse in (False, True):
            if len(chosen) >= count:
                break
            for ok, path in pick_next_path(min_turns):
                if len(chosen) >= count:
                    break
                if path in used_sol:
                    continue
                if dots == 4:
                    cand = best_4dot(path, used_cp)
                else:
                    cand = cegar_find_unique_puzzle(
                        g, path, dots, rng, fast_max_nodes=8000, dart_max_nodes=8000
                    )
                if cand is None:
                    continue
                cp_key = tuple(cand.cp)
                d4_cp_key = g.dihedral_canonical_cp(cand.cp)
                if cp_key in used_cp:
                    continue
                if not allow_d4_cp_reuse and d4_cp_key in used_d4_cp:
                    continue
                used_sol.add(path)
                used_cp.add(cp_key)
                used_d4_cp.add(d4_cp_key)
                orbit_use_count[ok] += 1
                chosen.append(cand)
        assert len(chosen) == count, f"4x4 dots={dots}: got {len(chosen)}/{count}"
        chosen.sort(key=lambda c: (c.composite_score, c.dart_nodes, c.turns))
        buckets[dots] = chosen

    # Emit in smooth tapering order: 8 -> 7 -> 6 -> 5 -> 4
    result: List[LevelCandidate] = []
    for dots in (8, 7, 6, 5, 4):
        result.extend(buckets[dots])
    return result


def generate_backbite_tier(
    size: int,
    dot_plan: Sequence[Tuple[int, int, int]],
    rng: random.Random,
    backbite_steps: int,
    fast_max_nodes: int,
    dart_max_nodes: int,
    oversample_last: int = 0,
) -> List[LevelCandidate]:
    """
    Generates a full tier (5x5, 6x6, or 7x7) with:
      - 100% D4 dihedral-canonical path uniqueness (zero rotations/reflections!)
      - 100% strictly proven unique solutions under Dart solver (`solutions == 1`)
      - High turn counts (winding weaves & spirals, zero boring lawnmowers)
      - Smooth ascending difficulty ordering within every dot sub-tier.

    `dot_plan`: list of `(dots, count, min_turns)` in tapering order (highest dots first).
    """
    g = BitboardGrid(size, size)
    used_d4_paths: Set[Tuple[int, ...]] = set()
    used_cp: Set[Tuple[Tuple[int, int], ...]] = set()

    result: List[LevelCandidate] = []
    for idx, (dots, count, min_turns) in enumerate(dot_plan):
        is_last = idx == len(dot_plan) - 1
        target_pool = count + (oversample_last if is_last else 0)
        pool: List[LevelCandidate] = []
        attempts = 0
        max_attempts = max(400, target_pool * 60)

        while len(pool) < target_pool and attempts < max_attempts:
            attempts += 1
            # Mix snake-seeded and spiral-seeded backbite chains for rich topology variety
            seed_spiral = (attempts % 3 == 0)
            path = g.backbite_path(rng, steps=backbite_steps, seed_spiral=seed_spiral)
            if g.count_turns(path) < min_turns:
                continue
            d4_key = g.dihedral_canonical_path(path)
            if d4_key in used_d4_paths:
                continue

            cand = cegar_find_unique_puzzle(
                g,
                path,
                target_dots=dots,
                rng=rng,
                fast_max_nodes=fast_max_nodes,
                dart_max_nodes=dart_max_nodes,
            )
            if cand is None:
                continue

            cp_key = tuple(cand.cp)
            if cp_key in used_cp:
                continue

            used_d4_paths.add(d4_key)
            used_cp.add(cp_key)
            pool.append(cand)

        assert len(pool) >= count, (
            f"{size}x{size} dots={dots}: only generated {len(pool)}/{count} "
            f"after {attempts} attempts"
        )

        # If oversampled (e.g., 7x7 finale), pick the best `count` candidates ensuring
        # an iconic, high-turn, deeply deductive Level 500 finale!
        if len(pool) > count:
            pool.sort(key=lambda c: (c.composite_score, c.turns, c.dart_nodes))
            # Keep the upper-middle + very top so finale has maximum polish and depth
            pool = pool[-count:]
        else:
            pool.sort(key=lambda c: (c.composite_score, c.dart_nodes, c.turns))

        result.extend(pool)
        print(
            f"  [{size}x{size}] {dots:2d} dots: {len(pool):3d} unique levels "
            f"(attempts={attempts}, turns={min(c.turns for c in pool)}..{max(c.turns for c in pool)}, "
            f"dart_nodes={min(c.dart_nodes for c in pool)}..{max(c.dart_nodes for c in pool)})",
            flush=True,
        )
    return result


def assign_monotonic_difficulty(
    tiers: Sequence[Tuple[List[LevelCandidate], int, int]],
) -> List[Dict[str, object]]:
    """
    Assigns level numbers 1..500 and smoothly, monotonically increasing integer
    difficulty scores `d` in 1..100 across all 6 tiers.
    """
    levels_json: List[Dict[str, object]] = []
    level_num = 1
    prev_d = 1

    for tier_cands, d_min, d_max in tiers:
        m = len(tier_cands)
        for k, cand in enumerate(tier_cands):
            if m == 1:
                d = d_min
            else:
                frac = k / (m - 1)
                d = int(round(d_min + (d_max - d_min) * frac))
            d = max(prev_d, min(d_max, d))
            prev_d = d

            levels_json.append(
                {
                    "n": level_num,
                    "r": cand.rows,
                    "c": cand.cols,
                    "d": d,
                    "cp": [[cell, num] for cell, num in cand.cp],
                    "sol": list(cand.sol),
                }
            )
            level_num += 1

    assert len(levels_json) == 500
    assert levels_json[0]["d"] == 1
    assert levels_json[-1]["d"] == 100
    return levels_json


def generate_all_500(output_path: Path) -> None:
    t0 = time.time()
    rng = random.Random(MASTER_SEED)

    print("Generating Nokto 500-level Hamiltonian Path Saga...", flush=True)

    print("Tier 1: 2x2 (L1..8, 8 levels)", flush=True)
    tier1 = generate_tier1_2x2()

    print("Tier 2: 3x3 (L9..40, 32 levels)", flush=True)
    tier2 = generate_tier2_3x3(rng)

    print("Tier 3: 4x4 (L41..125, 85 levels)", flush=True)
    tier3 = generate_tier3_4x4(rng)

    print("Tier 4: 5x5 (L126..275, 150 levels)", flush=True)
    tier4 = generate_backbite_tier(
        size=5,
        dot_plan=[
            (11, 20, 13),
            (10, 25, 13),
            (9, 27, 13),
            (8, 28, 14),
            (7, 27, 14),
            (6, 23, 14),
        ],
        rng=rng,
        backbite_steps=650,
        fast_max_nodes=20000,
        dart_max_nodes=20000,
    )

    print("Tier 5: 6x6 (L276..420, 145 levels)", flush=True)
    tier5 = generate_backbite_tier(
        size=6,
        dot_plan=[
            (14, 18, 20),
            (13, 20, 20),
            (12, 22, 21),
            (11, 23, 21),
            (10, 23, 22),
            (9, 21, 22),
            (8, 18, 22),
        ],
        rng=rng,
        backbite_steps=950,
        fast_max_nodes=30000,
        dart_max_nodes=30000,
    )

    print("Tier 6: 7x7 (L421..500, 80 levels)", flush=True)
    tier6 = generate_backbite_tier(
        size=7,
        dot_plan=[
            (16, 10, 28),
            (15, 11, 28),
            (14, 12, 29),
            (13, 12, 29),
            (12, 12, 30),
            (11, 12, 30),
            (10, 11, 31),
        ],
        rng=rng,
        backbite_steps=1400,
        fast_max_nodes=35000,
        dart_max_nodes=40000,
        oversample_last=6,
    )

    levels_json = assign_monotonic_difficulty(
        [
            (tier1, 1, 4),
            (tier2, 5, 14),
            (tier3, 15, 32),
            (tier4, 33, 58),
            (tier5, 59, 84),
            (tier6, 85, 100),
        ]
    )

    payload = {
        "version": 1,
        "count": len(levels_json),
        "levels": levels_json,
    }

    output_path.parent.mkdir(parents=True, exist_ok=True)
    compact_text = json.dumps(payload, separators=(",", ":"))
    output_path.write_text(compact_text, encoding="utf-8")

    elapsed = time.time() - t0
    size_bytes = output_path.stat().st_size
    print(
        f"\nWrote {output_path} ({size_bytes:,} bytes = {size_bytes / 1024:.1f} KB) in {elapsed:.2f}s.",
        flush=True,
    )


# ---------------------------------------------------------------------------
# Completely Independent Verifier (`--verify`)
# ---------------------------------------------------------------------------


def independent_validate_hamiltonian(level: Dict[str, object]) -> Tuple[bool, str, int]:
    """
    Independent structural + Hamiltonian path validator (does not rely on generator helpers).
    Returns: (is_valid, error_message, turn_count)
    """
    r = level["r"]
    c = level["c"]
    cp_raw = level["cp"]
    sol = level["sol"]

    if not (isinstance(r, int) and isinstance(c, int) and r == c and 2 <= r <= 7):
        return False, f"Invalid dimensions {r}x{c}", 0

    total = r * c
    if not isinstance(cp_raw, list) or len(cp_raw) < 2 or len(cp_raw) > 16:
        return False, f"Invalid checkpoint count {len(cp_raw) if isinstance(cp_raw, list) else cp_raw}", 0

    cp_map: Dict[int, int] = {}
    for expected_num, pair in enumerate(cp_raw, start=1):
        if not (isinstance(pair, list) and len(pair) == 2):
            return False, f"Malformed checkpoint pair {pair}", 0
        cell, num = pair
        if not (isinstance(cell, int) and isinstance(num, int)):
            return False, f"Non-int checkpoint {pair}", 0
        if num != expected_num:
            return False, f"Checkpoint number out of order: got {num}, expected {expected_num}", 0
        if not (0 <= cell < total):
            return False, f"Checkpoint cell out of bounds: {cell}", 0
        if cell in cp_map:
            return False, f"Duplicate checkpoint cell: {cell}", 0
        cp_map[cell] = num

    max_num = len(cp_raw)
    if not isinstance(sol, list) or len(sol) != total:
        return False, f"Solution length {len(sol) if isinstance(sol, list) else 'bad'} != {total}", 0

    seen: Set[int] = set()
    next_cp = 1
    turns = 0
    prev_dir: Optional[Tuple[int, int]] = None

    for idx, cell in enumerate(sol):
        if not isinstance(cell, int) or not (0 <= cell < total):
            return False, f"Solution cell out of bounds at step {idx}: {cell}", 0
        if cell in seen:
            return False, f"Duplicate solution cell at step {idx}: {cell}", 0
        seen.add(cell)

        if idx > 0:
            prev_cell = sol[idx - 1]
            pr, pc = divmod(prev_cell, c)
            cr, cc = divmod(cell, c)
            dr, dc = cr - pr, cc - pc
            if abs(dr) + abs(dc) != 1:
                return False, f"Non-adjacent step {prev_cell}->{cell} at step {idx}", 0
            cur_dir = (dr, dc)
            if prev_dir is not None and cur_dir != prev_dir:
                turns += 1
            prev_dir = cur_dir

        if cell in cp_map:
            if cp_map[cell] != next_cp:
                return False, f"Hit checkpoint {cp_map[cell]} when expecting {next_cp}", 0
            if cp_map[cell] == max_num and idx != total - 1:
                return False, f"Hit final checkpoint {max_num} early at step {idx}", 0
            next_cp += 1

    if sol[0] != cp_raw[0][0]:
        return False, f"Solution does not start at cp 1 ({sol[0]} != {cp_raw[0][0]})", 0
    if sol[-1] != cp_raw[-1][0]:
        return False, f"Solution does not end at cp {max_num} ({sol[-1]} != {cp_raw[-1][0]})", 0
    if next_cp != max_num + 1:
        return False, f"Missed checkpoints: ended expecting {next_cp} (max {max_num})", 0

    return True, "", turns


def verify_file(json_path: Path) -> bool:
    t0 = time.time()
    print(f"\n=== Independent Verification of {json_path} ===", flush=True)
    if not json_path.exists():
        print(f"FAIL: File does not exist: {json_path}")
        return False

    size_bytes = json_path.stat().st_size
    data = json.loads(json_path.read_text(encoding="utf-8"))

    errors: List[str] = []
    if data.get("version") != 1:
        errors.append(f"Expected version == 1, got {data.get('version')}")
    if data.get("count") != 500:
        errors.append(f"Expected count == 500, got {data.get('count')}")

    levels = data.get("levels")
    if not isinstance(levels, list) or len(levels) != 500:
        errors.append(f"Expected 500 levels, got {len(levels) if isinstance(levels, list) else type(levels)}")
        for e in errors:
            print(f"FAIL: {e}")
        return False

    if size_bytes >= 250 * 1024:
        errors.append(f"File size {size_bytes} bytes exceeds 250 KB target")

    expected_tiers = [
        (1, 8, 2),
        (9, 40, 3),
        (41, 125, 4),
        (126, 275, 5),
        (276, 420, 6),
        (421, 500, 7),
    ]

    def expected_size_for_level(n: int) -> int:
        for lo, hi, sz in expected_tiers:
            if lo <= n <= hi:
                return sz
        return -1

    grids = {sz: BitboardGrid(sz, sz) for sz in range(2, 8)}

    fp_seen: Set[Tuple[int, int, Tuple[Tuple[int, int], ...]]] = set()
    sol_seen: Set[Tuple[int, int, Tuple[int, ...]]] = set()
    d4_sol_seen_567: Set[Tuple[int, Tuple[int, ...]]] = set()

    dup_fp = 0
    dup_sol = 0
    dup_d4_567 = 0
    prev_d = 0

    tier_stats: Dict[int, Dict[str, object]] = {
        sz: {
            "count": 0,
            "unique": 0,
            "hit_budget": 0,
            "turns": [],
            "nodes": [],
            "dots": {},
            "d_min": 999,
            "d_max": -1,
        }
        for sz in range(2, 8)
    }

    for i, lvl in enumerate(levels):
        expected_n = i + 1
        n = lvl.get("n")
        r = lvl.get("r")
        c = lvl.get("c")
        d = lvl.get("d")

        if n != expected_n:
            errors.append(f"Index {i}: expected n={expected_n}, got {n}")
            continue

        exp_sz = expected_size_for_level(n)
        if r != exp_sz or c != exp_sz:
            errors.append(f"Level {n}: expected {exp_sz}x{exp_sz}, got {r}x{c}")
            continue

        if not isinstance(d, int) or not (1 <= d <= 100):
            errors.append(f"Level {n}: invalid difficulty d={d}")
        elif d < prev_d:
            errors.append(f"Level {n}: difficulty decreased from {prev_d} to {d}")
        else:
            prev_d = d

        if n <= 4 and len(lvl["cp"]) != 3:
            errors.append(f"Level {n}: expected 3 dots on L1..L4, got {len(lvl['cp'])}")
        if 5 <= n <= 8 and len(lvl["cp"]) != 2:
            errors.append(f"Level {n}: expected 2 dots on L5..L8, got {len(lvl['cp'])}")

        ok, msg, turns = independent_validate_hamiltonian(lvl)
        if not ok:
            errors.append(f"Level {n}: {msg}")
            continue

        cp_tuples = tuple((int(cell), int(num)) for cell, num in lvl["cp"])
        sol_tuple = tuple(int(x) for x in lvl["sol"])

        fp = (r, c, cp_tuples)
        if fp in fp_seen:
            dup_fp += 1
            errors.append(f"Level {n}: duplicate (r, c, cp) fingerprint")
        fp_seen.add(fp)

        sol_fp = (r, c, sol_tuple)
        if sol_fp in sol_seen:
            dup_sol += 1
            errors.append(f"Level {n}: duplicate canonical solution")
        sol_seen.add(sol_fp)

        g = grids[r]
        if r >= 5:
            d4_key = (r, g.dihedral_canonical_path(sol_tuple))
            if d4_key in d4_sol_seen_567:
                dup_d4_567 += 1
                errors.append(f"Level {n}: duplicate D4 symmetry path in {r}x{r}")
            d4_sol_seen_567.add(d4_key)

        # Exact Dart-equivalent uniqueness verification
        cnt, nodes, hit, sols = g.count_solutions(
            cp_tuples, limit=2, max_nodes=80000, use_manhattan_bound=False
        )
        if cnt == 0:
            errors.append(f"Level {n}: UNSOLVABLE by exact solver!")
        elif cnt != 1 or hit:
            errors.append(
                f"Level {n}: non-unique or budget hit (cnt={cnt}, nodes={nodes}, hit={hit})"
            )
        elif sols[0] != list(sol_tuple):
            errors.append(f"Level {n}: unique solver solution differs from stored sol!")

        st = tier_stats[r]
        st["count"] = int(st["count"]) + 1
        if cnt == 1 and not hit:
            st["unique"] = int(st["unique"]) + 1
        if hit:
            st["hit_budget"] = int(st["hit_budget"]) + 1
        st["turns"].append(turns)
        st["nodes"].append(nodes)
        dot_map = st["dots"]
        dot_cnt = len(cp_tuples)
        dot_map[dot_cnt] = dot_map.get(dot_cnt, 0) + 1
        st["d_min"] = min(int(st["d_min"]), d)
        st["d_max"] = max(int(st["d_max"]), d)

    if levels[0]["d"] != 1 or levels[-1]["d"] != 100:
        errors.append(f"Expected d(1)==1 and d(500)==100, got d(1)={levels[0]['d']}, d(500)={levels[-1]['d']}")

    elapsed = time.time() - t0
    print(f"File size       : {size_bytes:,} bytes ({size_bytes / 1024:.2f} KB) [target < 250 KB]")
    print(f"Total levels    : {len(levels)}")
    print(f"Duplicate CP    : {dup_fp}")
    print(f"Duplicate Sol   : {dup_sol}")
    print(f"Duplicate D4 5-7: {dup_d4_567}")
    print(f"Verify runtime  : {elapsed:.2f}s")
    print("\nPer-Tier Summary:")
    print(
        f"{'Grid':<5} {'Count':>5} {'Unique':>7} {'d-Range':>8} "
        f"{'Turns (min/avg/max)':>21} {'DartNodes (min/avg/max)':>25}  Dot Distribution"
    )
    total_unique = 0
    for sz in range(2, 8):
        st = tier_stats[sz]
        cnt = int(st["count"])
        uniq = int(st["unique"])
        total_unique += uniq
        turns_l: List[int] = st["turns"]
        nodes_l: List[int] = st["nodes"]
        dot_map: Dict[int, int] = st["dots"]
        dots_str = ", ".join(f"{k}d:{dot_map[k]}" for k in sorted(dot_map.keys(), reverse=True))
        t_str = f"{min(turns_l):2d} / {statistics.mean(turns_l):4.1f} / {max(turns_l):2d}"
        n_str = f"{min(nodes_l):5d} / {statistics.mean(nodes_l):7.1f} / {max(nodes_l):5d}"
        print(
            f"{sz}x{sz:<3} {cnt:5d} {uniq:4d}/{cnt:<2d} {st['d_min']:3d}..{st['d_max']:<3d} "
            f"{t_str:>21} {n_str:>25}  {dots_str}"
        )

    print(f"\nTotal Strictly Unique (solutions == 1, 0 budget hits): {total_unique} / 500")
    if errors:
        print(f"\nVERIFICATION FAILED with {len(errors)} error(s):")
        for e in errors[:20]:
            print(f"  - {e}")
        return False

    print("\nVERIFICATION PASSED: 500/500 levels 100% mathematically verified, unique, and zero duplicates!")
    return True


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="Generate and mathematically verify 500 Nokto Hamiltonian Path puzzles."
    )
    parser.add_argument(
        "--output",
        "-o",
        type=Path,
        default=DEFAULT_OUTPUT,
        help=f"Output/input JSON path (default: {DEFAULT_OUTPUT})",
    )
    parser.add_argument(
        "--verify",
        action="store_true",
        help="Run independent verification only against existing JSON file.",
    )
    args = parser.parse_args(argv)

    if not args.verify:
        generate_all_500(args.output)

    ok = verify_file(args.output)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
