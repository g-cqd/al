mod aemi.benchmarks.taquin_board

/// Deterministic SplitMix64 PRNG (byte-for-byte identical across al, Rust, and Swift).
pub struct SplitMix64 {
    pub fun step(_ state: u64) -> u64 { state +% 0x9E3779B97F4A7C15 }

    pub fun mix(_ state: u64) -> u64 {
        let z1: u64 = (state ^ (state >> 30)) *% 0xBF58476D1CE4E5B9
        let z2: u64 = (z1 ^ (z1 >> 27)) *% 0x94D049BB133111EB
        z2 ^ (z2 >> 31)
    }
}

/// Formally verified packed 64-bit N×N Taquin board (4 bits per tile; 3×3 and 4×4 in one register)
/// matching `g-cqd/taquin` goal states, solvability parity, Manhattan distance, and Linear Conflict.
pub struct Taquin {
    pub fun goal_3x3() -> u64 { 0x0000000087654321 }
    pub fun goal_4x4() -> u64 { 0x0FEDCBA987654321 }

    /// Reads the 4-bit tile value at cell index `pos` (`0..15`).
    pub fun get_tile(_ board: u64, at pos: usize) -> u8
    spec {
        requires pos < 16
        ensures  result <= 15
    } {
        ((board >> ((pos as u64) * 4)) & 15) as u8
    }

    /// Swaps cells `a` and `b` in a packed 64-bit board.
    pub fun swap_cells(_ board: u64, _ a: usize, _ b: usize) -> u64
    spec {
        requires a < 16 && b < 16
        ensures  (a == b) ==> (result == board)
    } {
        let sa: u64 = (a as u64) * 4
        let sb: u64 = (b as u64) * 4
        let diff: u64 = ((board >> sa) & 15) ^ ((board >> sb) & 15)
        board ^ (diff << sa) ^ (diff << sb)
    }

    /// Slides the tile at `next` into the blank cell `blank`.
    pub fun slide_blank(_ board: u64, blank: usize, next: usize) -> u64
    spec {
        requires blank < 16 && next < 16
    } {
        let sb: u64 = (blank as u64) * 4
        let sn: u64 = (next as u64) * 4
        let tile: u64 = (board >> sn) & 15
        (board ^ (tile << sn)) | (tile << sb)
    }

    pub fun find_blank(_ board: u64, len: usize) -> usize
    spec {
        requires len <= 16
    } {
        for i in 0..len {
            if Taquin.get_tile(board, at: i) == 0 { return i }
        }
        0
    }

    pub fun abs_diff(_ a: u32, _ b: u32) -> u32
    spec {
        requires a <= 15 && b <= 15
        ensures  result <= 15
        ensures  (a >= b) ==> (result == a - b)
        ensures  (a < b) ==> (result == b - a)
    } {
        a >= b ? (a - b) : (b - a)
    }

    pub fun tile_manhattan(_ tile: u8, at pos: usize, width: usize) -> u32
    spec {
        requires (width == 3 || width == 4) && pos < width * width && (tile as usize) < width * width
        ensures  result <= 6
    } {
        if tile == 0 {
            0
        } else {
            let target: u32 = (tile as u32) - 1
            let w: u32 = width as u32
            let p: u32 = pos as u32
            Taquin.abs_diff(p % w, target % w) + Taquin.abs_diff(p / w, target / w)
        }
    }

    pub fun manhattan(_ board: u64, width: usize) -> u32
    spec {
        requires width == 3 || width == 4
    } {
        let len: usize = width * width
        var total: u32 = 0
        for pos in 0..len {
            total += Taquin.tile_manhattan(Taquin.get_tile(board, at: pos), at: pos, width: width)
        }
        total
    }

    pub fun row_conflict(_ board: u64, row r: usize, width: usize) -> u32
    spec {
        requires (width == 3 || width == 4) && r < width
    } {
        let base: usize = r * width
        let lo: u8 = (base + 1) as u8
        let hi: u8 = (base + width) as u8
        var c: u32 = 0
        for i in 0..width {
            let t1: u8 = Taquin.get_tile(board, at: base + i)
            if t1 >= lo && t1 <= hi {
                for j in (i + 1)..width {
                    let t2: u8 = Taquin.get_tile(board, at: base + j)
                    if t2 >= lo && t2 <= hi && t1 > t2 { c += 2 }
                }
            }
        }
        c
    }

    pub fun col_conflict(_ board: u64, col: usize, width: usize) -> u32
    spec {
        requires (width == 3 || width == 4) && col < width
    } {
        let w8: u8 = width as u8
        let col8: u8 = col as u8
        var c: u32 = 0
        for i in 0..width {
            let t1: u8 = Taquin.get_tile(board, at: i * width + col)
            if t1 != 0 && ((t1 - 1) % w8) == col8 {
                for j in (i + 1)..width {
                    let t2: u8 = Taquin.get_tile(board, at: j * width + col)
                    if t2 != 0 && ((t2 - 1) % w8) == col8 && t1 > t2 { c += 2 }
                }
            }
        }
        c
    }

    pub fun linear_conflict(_ board: u64, width: usize) -> u32
    spec {
        requires width == 3 || width == 4
    } {
        var total: u32 = 0
        for idx in 0..width {
            total += Taquin.row_conflict(board, row: idx, width: width)
            total += Taquin.col_conflict(board, col: idx, width: width)
        }
        total
    }

    pub fun inversions(_ board: u64, width: usize) -> u32
    spec {
        requires width == 3 || width == 4
    } {
        let len: usize = width * width
        var inv: u32 = 0
        for i in 0..len {
            let a: u8 = Taquin.get_tile(board, at: i)
            if a != 0 {
                for j in (i + 1)..len {
                    let b: u8 = Taquin.get_tile(board, at: j)
                    if b != 0 && a > b { inv += 1 }
                }
            }
        }
        inv
    }

    pub fun is_solvable(_ board: u64, width: usize) -> bool
    spec {
        requires width == 3 || width == 4
    } {
        let inv: u32 = Taquin.inversions(board, width: width)
        if (width & 1) == 1 { return (inv & 1) == 0 }
        let blank: usize = Taquin.find_blank(board, len: width * width)
        let row_from_bottom: usize = width - (blank / width)
        ((row_from_bottom & 1) == 1) == ((inv & 1) == 0)
    }

    pub fun step_blank(_ blank: usize, dir: u8, width: usize) -> usize
    spec { requires (width == 3 || width == 4) && blank < width * width } {
        let x: usize = blank % width
        let y: usize = blank / width
        if dir == 0 { return x > 0 ? (blank - 1) : 99 }
        if dir == 1 { return (x + 1) < width ? (blank + 1) : 99 }
        if dir == 2 { return y > 0 ? (blank - width) : 99 }
        (y + 1) < width ? (blank + width) : 99
    }

    pub fun next_linear_conflict(_ board: u64, _ next_board: u64, blank: usize, next: usize, dir: u8, lc: u32, width: usize) -> u32
    spec { requires (width == 3 || width == 4) && blank < width * width && next < width * width && lc <= 128 } {
        if dir < 2 {
            let c1: usize = blank % width
            let c2: usize = next % width
            let old_c: u32 = Taquin.col_conflict(board, col: c1, width: width) + Taquin.col_conflict(board, col: c2, width: width)
            let new_c: u32 = Taquin.col_conflict(next_board, col: c1, width: width) + Taquin.col_conflict(next_board, col: c2, width: width)
            return (lc -% old_c) +% new_c
        }
        let r1: usize = blank / width
        let r2: usize = next / width
        let old_r: u32 = Taquin.row_conflict(board, row: r1, width: width) + Taquin.row_conflict(board, row: r2, width: width)
        let new_r: u32 = Taquin.row_conflict(next_board, row: r1, width: width) + Taquin.row_conflict(next_board, row: r2, width: width)
        (lc -% old_r) +% new_r
    }

    pub fun verify_solution(_ start: u64, width: usize, _ moves: Span<u8>, move_len: usize) -> bool
    spec {
        requires (width == 3 || width == 4) && move_len <= moves.len
    } {
        let goal: u64 = width == 3 ? Taquin.goal_3x3() : Taquin.goal_4x4()
        var board: u64 = start
        var blank: usize = Taquin.find_blank(board, len: width * width)
        for i in 0..move_len {
            let next: usize = Taquin.step_blank(blank, dir: moves[i], width: width)
            if next >= width * width { return false }
            board = Taquin.slide_blank(board, blank: blank, next: next)
            blank = next
        }
        board == goal
    }
}

suite "Taquin Proven Core Invariants" {
    test "goal states are solvable with zero Manhattan and zero Linear Conflict" {
        let g3: u64 = Taquin.goal_3x3()
        let g4: u64 = Taquin.goal_4x4()
        Taquin.is_solvable(g3, width: 3)
            && Taquin.is_solvable(g4, width: 4)
            && Taquin.manhattan(g3, width: 3) == 0
            && Taquin.manhattan(g4, width: 4) == 0
            && Taquin.linear_conflict(g3, width: 3) == 0
            && Taquin.linear_conflict(g4, width: 4) == 0
    }

    test "swapping two non-zero tiles flips solvability parity on 3x3 and 4x4" {
        let bad3: u64 = Taquin.swap_cells(Taquin.goal_3x3(), 0, 1)
        let bad4: u64 = Taquin.swap_cells(Taquin.goal_4x4(), 0, 1)
        let fixed4: u64 = Taquin.swap_cells(bad4, 2, 3)
        !Taquin.is_solvable(bad3, width: 3)
            && !Taquin.is_solvable(bad4, width: 4)
            && Taquin.is_solvable(fixed4, width: 4)
            && Taquin.manhattan(bad3, width: 3) == 2
            && Taquin.linear_conflict(bad3, width: 3) == 2
    }
}
