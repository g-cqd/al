draft mod aemi.benchmarks.taquin_solver

/// Cross-module links to the FormalSAT-proven primitives in `taquin_board.al`
/// (inlined at zero cost by LLVM LTO!).
native fun SplitMix64__step(_ state: u64) -> u64
native fun SplitMix64__mix(_ state: u64) -> u64
native fun Taquin__goal_3x3() -> u64
native fun Taquin__goal_4x4() -> u64
native fun Taquin__get_tile(_ board: u64, at pos: usize) -> u8
native fun Taquin__swap_cells(_ board: u64, _ a: usize, _ b: usize) -> u64
native fun Taquin__slide_blank(_ board: u64, blank: usize, next: usize) -> u64
native fun Taquin__find_blank(_ board: u64, len: usize) -> usize
native fun Taquin__tile_manhattan(_ tile: u8, at pos: usize, width: usize) -> u32
native fun Taquin__manhattan(_ board: u64, width: usize) -> u32
native fun Taquin__linear_conflict(_ board: u64, width: usize) -> u32
native fun Taquin__is_solvable(_ board: u64, width: usize) -> bool
native fun Taquin__step_blank(_ blank: usize, dir: u8, width: usize) -> usize
native fun Taquin__next_linear_conflict(_ board: u64, _ next_board: u64, blank: usize, next: usize, dir: u8, lc: u32, width: usize) -> u32

/// Random solvable Taquin generator matching `g-cqd/taquin`'s `magic(1)`.
pub struct TaquinGenerator {
    pub fun generate_batch(width: usize, seed: u64, mut out: Span<u64>) -> u64
    spec {
        effects div
    } {
        let len: usize = width * width
        let start_goal: u64 = width == 3 ? Taquin__goal_3x3() : Taquin__goal_4x4()
        var st: u64 = seed
        var checksum: u64 = 0
        for idx in 0..out.len {
            var board: u64 = start_goal
            for true {
                board = start_goal
                var rem: usize = len - 1
                for rem > 0 {
                    st = SplitMix64__step(st)
                    let j: usize = (SplitMix64__mix(st) % ((rem + 1) as u64)) as usize
                    board = Taquin__swap_cells(board, rem, j)
                    rem -= 1
                }
                if Taquin__is_solvable(board, width: width) { break }
            }
            out[idx] = board
            checksum = checksum ^ board
        }
        checksum
    }
}

/// Optimal IDA* solver (incremental Manhattan + incremental Linear Conflict) matching `g-cqd/taquin`.
pub struct TaquinSolver {
    pub fun inf() -> u32 { 0x7FFFFFFF }

    fun ida_dfs(_ board: u64, width: usize, blank: usize, md: u32, lc: u32, g: u32, bound: u32, last_dir: u8, mut path_out: Span<u8>, mut stats: Span<u64>) -> u32
    spec {
        effects div
    } {
        stats[0] = stats[0] +% 1
        let f: u32 = g +% md +% lc
        if f > bound { return f }
        if md == 0 {
            stats[1] = g as u64
            return 0
        }
        var min_over: u32 = TaquinSolver.inf()
        for d in 0..4 {
            let dir: u8 = d as u8
            if last_dir < 4 && dir == (last_dir ^ 1) { continue }
            let next: usize = Taquin__step_blank(blank, dir: dir, width: width)
            if next < 16 {
                let tile: u8 = Taquin__get_tile(board, at: next)
                let next_board: u64 = Taquin__slide_blank(board, blank: blank, next: next)
                let next_md: u32 = (md -% Taquin__tile_manhattan(tile, at: next, width: width)) +% Taquin__tile_manhattan(tile, at: blank, width: width)
                let next_lc: u32 = Taquin__next_linear_conflict(board, next_board, blank: blank, next: next, dir: dir, lc: lc, width: width)
                let t: u32 = TaquinSolver.ida_dfs(next_board, width: width, blank: next, md: next_md, lc: next_lc, g: g +% 1, bound: bound, last_dir: dir, mut path_out, mut stats)
                if t == 0 {
                    path_out[g as usize] = dir
                    return 0
                }
                if t < min_over { min_over = t }
            }
        }
        min_over
    }

    pub fun solve(_ board: u64, width: usize, mut path_out: Span<u8>, mut stats: Span<u64>) -> u32
    spec {
        effects div
    } {
        let md: u32 = Taquin__manhattan(board, width: width)
        let lc: u32 = Taquin__linear_conflict(board, width: width)
        if md == 0 {
            stats[1] = 0
            return 0
        }
        let blank: usize = Taquin__find_blank(board, len: width * width)
        var bound: u32 = md +% lc
        for true {
            let t: u32 = TaquinSolver.ida_dfs(board, width: width, blank: blank, md: md, lc: lc, g: 0, bound: bound, last_dir: 4, mut path_out, mut stats)
            if t == 0 { return stats[1] as u32 }
            if t >= TaquinSolver.inf() { return TaquinSolver.inf() }
            bound = t
        }
        TaquinSolver.inf()
    }
}
