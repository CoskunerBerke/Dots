import 'package:dots/levels/saga_level_repository.dart';
import 'package:dots/models/puzzle_models.dart';

/// Shared deterministic puzzle fixtures for fast unit tests.
class TestLevels {
  const TestLevels._();

  /// 3x3 unique-solution intro puzzle:
  /// 1=(0,0) -> (0,1) -> 2=(0,2) -> 3=(1,2) -> 4=(1,1) -> (1,0) -> (2,0) -> (2,1) -> 5=(2,2)
  static PuzzleLevel level3x3Unique({int levelNumber = 1}) {
    return PuzzleLevel(
      id: 'test_3x3_$levelNumber',
      levelNumber: levelNumber,
      rows: 3,
      cols: 3,
      difficulty: levelNumber,
      checkpoints: <GridCoord, int>{
        const GridCoord(0, 0): 1,
        const GridCoord(0, 2): 2,
        const GridCoord(1, 2): 3,
        const GridCoord(1, 1): 4,
        const GridCoord(2, 2): 5,
      },
      canonicalSolution: const <GridCoord>[
        GridCoord(0, 0),
        GridCoord(0, 1),
        GridCoord(0, 2),
        GridCoord(1, 2),
        GridCoord(1, 1),
        GridCoord(1, 0),
        GridCoord(2, 0),
        GridCoord(2, 1),
        GridCoord(2, 2),
      ],
    );
  }

  /// 2x2 unique-solution micro puzzle:
  /// 1=(0,0) -> 2=(0,1) -> (1,1) -> 3=(1,0)
  static PuzzleLevel level2x2({int levelNumber = 1}) {
    return PuzzleLevel(
      id: 'test_2x2_$levelNumber',
      levelNumber: levelNumber,
      rows: 2,
      cols: 2,
      difficulty: 1,
      checkpoints: <GridCoord, int>{
        const GridCoord(0, 0): 1,
        const GridCoord(0, 1): 2,
        const GridCoord(1, 0): 3,
      },
      canonicalSolution: const <GridCoord>[
        GridCoord(0, 0),
        GridCoord(0, 1),
        GridCoord(1, 1),
        GridCoord(1, 0),
      ],
    );
  }

  /// 5x5 rainbow spiral puzzle (homage layout).
  static PuzzleLevel level5x5Spiral({int levelNumber = 1}) {
    return PuzzleLevel(
      id: 'test_5x5_$levelNumber',
      levelNumber: levelNumber,
      rows: 5,
      cols: 5,
      difficulty: 45,
      checkpoints: <GridCoord, int>{
        const GridCoord(4, 2): 1,
        const GridCoord(1, 0): 2,
        const GridCoord(3, 0): 3,
        const GridCoord(1, 3): 4,
        const GridCoord(3, 3): 5,
        const GridCoord(3, 2): 6,
        const GridCoord(2, 2): 7,
      },
      canonicalSolution: const <GridCoord>[
        GridCoord(4, 2),
        GridCoord(4, 3),
        GridCoord(4, 4),
        GridCoord(3, 4),
        GridCoord(2, 4),
        GridCoord(1, 4),
        GridCoord(0, 4),
        GridCoord(0, 3),
        GridCoord(0, 2),
        GridCoord(0, 1),
        GridCoord(0, 0),
        GridCoord(1, 0),
        GridCoord(2, 0),
        GridCoord(3, 0),
        GridCoord(4, 0),
        GridCoord(4, 1),
        GridCoord(3, 1),
        GridCoord(2, 1),
        GridCoord(1, 1),
        GridCoord(1, 2),
        GridCoord(1, 3),
        GridCoord(2, 3),
        GridCoord(3, 3),
        GridCoord(3, 2),
        GridCoord(2, 2),
      ],
    );
  }

  /// Generates a valid `size x size` serpentine Hamiltonian level for solver /
  /// hint benchmarks on `6x6` and `7x7`.
  static PuzzleLevel serpentineSquare({
    required int size,
    int levelNumber = 1,
    int checkpointStride = 4,
  }) {
    final sol = <GridCoord>[];
    for (var r = 0; r < size; r++) {
      if (r.isEven) {
        for (var c = 0; c < size; c++) {
          sol.add(GridCoord(r, c));
        }
      } else {
        for (var c = size - 1; c >= 0; c--) {
          sol.add(GridCoord(r, c));
        }
      }
    }
    final checkpoints = <GridCoord, int>{};
    var cpNum = 1;
    checkpoints[sol.first] = cpNum++;
    for (var i = checkpointStride; i < sol.length - 1; i += checkpointStride) {
      checkpoints[sol[i]] = cpNum++;
    }
    checkpoints[sol.last] = cpNum;

    return PuzzleLevel(
      id: 'test_${size}x${size}_$levelNumber',
      levelNumber: levelNumber,
      rows: size,
      cols: size,
      difficulty: size * 12,
      checkpoints: checkpoints,
      canonicalSolution: sol,
    );
  }

  /// Builds a multi-level [SagaLevelRepository] with `count` valid levels
  /// starting with [level3x3Unique] at Level 1.
  static SagaLevelRepository repo({int count = 5}) {
    final levels = List<PuzzleLevel>.generate(
      count,
      (i) => i == 0
          ? level3x3Unique(levelNumber: 1)
          : (i == 4 && count >= 5)
              ? level5x5Spiral(levelNumber: 5)
              : level3x3Unique(levelNumber: i + 1),
    );
    return SagaLevelRepository.fromLevels(levels);
  }
}
