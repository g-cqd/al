/// W8 Red-TDD (Study 29 PCO-7 Narrow-Domain Self-Certified Barrett Division — `1.16x` ARM64 / `0` WASM `div_u`):
/// Given `requires x <= 80`, `x / 9` SHOULD lower to `(x * 57) >> 9` with ZERO `udiv` instructions.
proven mod fixtures.verify.pco.w8_narrow_barrett_div

/// Sudoku cell index wrapper with formal invariant `0 <= idx <= 80`.
pub struct SudokuCell: Sendable {
    private var idx: u64
    invariant { self.idx <= 80 }

    /// Constructs a canonical Sudoku cell index clamped to `0..=80`.
    pub init(_ raw: u64) {
        SudokuCell(idx: raw <= 80 ? raw : 80)
    }

    /// Returns the verified cell index (`<= 80`).
    pub fun index() -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result <= 80
    } {
        self.idx
    }
}

/// Narrow-domain division `x / 9` for `x <= 80`: SHOULD lower to `(x * 57) >> 9` (0 `udiv`).
pub fun pcoSudokuRow(_ x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 80
    ensures result <= 8
} {
    x / 9
}

suite "W8 Red-TDD — Narrow-Domain Barrett Division" {
    test "pcoSudokuRow matches exact cell / 9 for all 81 Sudoku cells" {
        for i in 0..81 {
            let c = SudokuCell(i as u64)
            expect(pcoSudokuRow(c.index()) == (i as u64) / 9)
        }
    }
}
