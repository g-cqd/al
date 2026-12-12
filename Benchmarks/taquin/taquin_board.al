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

/// Comptime-parameterized, formally verified packed 64-bit `W × W` Taquin board (`Taquin<3>`, `Taquin<4>`).
///
/// Monomorphizes `#W` at compile time into dedicated `Taquin__3` (magic-multiply) and
/// `Taquin__4` (bit-shift/mask, zero `UDIV` on ARM64) code, proven independently by FormalSAT.
pub struct Taquin<#W: usize> {
    pub fun goal() -> u64 {
        #W == 3 ? 0x0000000087654321 : 0x0FEDCBA987654321
    }

    pub fun get_tile(_ board: u64, at pos: usize) -> u8
    spec {
        requires pos < #W * #W
        ensures  result <= 15
    } {
        ((board >> ((pos as u64) * 4)) & 15) as u8
    }

    pub fun swap_cells(_ board: u64, _ a: usize, _ b: usize) -> u64
    spec {
        requires a < #W * #W && b < #W * #W
        ensures  (a == b) ==> (result == board)
    } {
        let sa: u64 = (a as u64) * 4
        let sb: u64 = (b as u64) * 4
        let diff: u64 = ((board >> sa) & 15) ^ ((board >> sb) & 15)
        board ^ (diff << sa) ^ (diff << sb)
    }

    pub fun slide_blank(_ board: u64, blank: usize, next: usize) -> u64
    spec {
        requires blank < #W * #W && next < #W * #W
    } {
        let sb: u64 = (blank as u64) * 4
        let sn: u64 = (next as u64) * 4
        let tile: u64 = (board >> sn) & 15
        (board ^ (tile << sn)) | (tile << sb)
    }

    pub fun find_blank(_ board: u64) -> usize {
        for i in 0..(#W * #W) {
            if Taquin<W>.get_tile(board, at: i) == 0 { return i }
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

    pub fun tile_manhattan(_ tile: u8, at pos: usize) -> u32
    spec {
        requires pos < #W * #W && (tile as usize) < #W * #W
        ensures  result <= 6
    } {
        if tile == 0 {
            0
        } else {
            let target: u32 = (tile as u32) - 1
            let w: u32 = #W as u32
            let p: u32 = pos as u32
            Taquin<W>.abs_diff(p % w, target % w) + Taquin<W>.abs_diff(p / w, target / w)
        }
    }

    pub fun manhattan(_ board: u64) -> u32 {
        var total: u32 = 0
        for pos in 0..(#W * #W) {
            total += Taquin<W>.tile_manhattan(Taquin<W>.get_tile(board, at: pos), at: pos)
        }
        total
    }

    pub fun row_conflict(_ board: u64, row r: usize) -> u32
    spec {
        requires r < #W
    } {
        let base: usize = r * #W
        let lo: u8 = (base + 1) as u8
        let hi: u8 = (base + #W) as u8
        var c: u32 = 0
        for i in 0..#W {
            let t1: u8 = Taquin<W>.get_tile(board, at: base + i)
            if t1 >= lo && t1 <= hi {
                for j in (i + 1)..#W {
                    let t2: u8 = Taquin<W>.get_tile(board, at: base + j)
                    if t2 >= lo && t2 <= hi && t1 > t2 { c += 2 }
                }
            }
        }
        c
    }

    pub fun col_conflict(_ board: u64, col: usize) -> u32
    spec {
        requires col < #W
    } {
        let w8: u8 = #W as u8
        let col8: u8 = col as u8
        var c: u32 = 0
        for i in 0..#W {
            let t1: u8 = Taquin<W>.get_tile(board, at: i * #W + col)
            if t1 != 0 && ((t1 - 1) % w8) == col8 {
                for j in (i + 1)..#W {
                    let t2: u8 = Taquin<W>.get_tile(board, at: j * #W + col)
                    if t2 != 0 && ((t2 - 1) % w8) == col8 && t1 > t2 { c += 2 }
                }
            }
        }
        c
    }

    pub fun linear_conflict(_ board: u64) -> u32 {
        var total: u32 = 0
        for idx in 0..#W {
            total += Taquin<W>.row_conflict(board, row: idx)
            total += Taquin<W>.col_conflict(board, col: idx)
        }
        total
    }

    pub fun inversions(_ board: u64) -> u32 {
        var inv: u32 = 0
        for i in 0..(#W * #W) {
            let a: u8 = Taquin<W>.get_tile(board, at: i)
            if a != 0 {
                for j in (i + 1)..(#W * #W) {
                    let b: u8 = Taquin<W>.get_tile(board, at: j)
                    if b != 0 && a > b { inv += 1 }
                }
            }
        }
        inv
    }

    pub fun is_solvable(_ board: u64) -> bool {
        let inv: u32 = Taquin<W>.inversions(board)
        if (#W & 1) == 1 { return (inv & 1) == 0 }
        let blank: usize = Taquin<W>.find_blank(board)
        let row_from_bottom: usize = #W - (blank / #W)
        ((row_from_bottom & 1) == 1) == ((inv & 1) == 0)
    }

    pub fun step_blank(_ blank: usize, dir: u8) -> usize
    spec {
        requires blank < #W * #W
    } {
        let x: usize = blank % #W
        let y: usize = blank / #W
        if dir == 0 { return x > 0 ? (blank - 1) : 99 }
        if dir == 1 { return (x + 1) < #W ? (blank + 1) : 99 }
        if dir == 2 { return y > 0 ? (blank - #W) : 99 }
        (y + 1) < #W ? (blank + #W) : 99
    }

    pub fun next_linear_conflict(_ board: u64, _ next_board: u64, blank: usize, next: usize, dir: u8, lc: u32) -> u32
    spec {
        requires blank < #W * #W && next < #W * #W && lc <= 128
    } {
        if dir < 2 {
            let c1: usize = blank % #W
            let c2: usize = next % #W
            let old_c: u32 = Taquin<W>.col_conflict(board, col: c1) + Taquin<W>.col_conflict(board, col: c2)
            let new_c: u32 = Taquin<W>.col_conflict(next_board, col: c1) + Taquin<W>.col_conflict(next_board, col: c2)
            return (lc -% old_c) +% new_c
        }
        let r1: usize = blank / #W
        let r2: usize = next / #W
        let old_r: u32 = Taquin<W>.row_conflict(board, row: r1) + Taquin<W>.row_conflict(board, row: r2)
        let new_r: u32 = Taquin<W>.row_conflict(next_board, row: r1) + Taquin<W>.row_conflict(next_board, row: r2)
        (lc -% old_r) +% new_r
    }

    pub fun verify_solution(_ start: u64, _ moves: Span<u8>, move_len: usize) -> bool
    spec {
        requires move_len <= moves.len
    } {
        let goal: u64 = Taquin<W>.goal()
        var board: u64 = start
        var blank: usize = Taquin<W>.find_blank(board)
        for i in 0..move_len {
            let next: usize = Taquin<W>.step_blank(blank, dir: moves[i])
            if next >= #W * #W { return false }
            board = Taquin<W>.slide_blank(board, blank: blank, next: next)
            blank = next
        }
        board == goal
    }
}

/// Explicit compile-time instantiations (`Taquin<3>` & `Taquin<4>`), each verified by FormalSAT!
pub fun taquin3_verify(_ start: u64, _ moves: Span<u8>, move_len: usize) -> bool
spec { requires move_len <= moves.len } {
    Taquin<3>.verify_solution(start, moves, move_len: move_len)
}

pub fun taquin4_verify(_ start: u64, _ moves: Span<u8>, move_len: usize) -> bool
spec { requires move_len <= moves.len } {
    Taquin<4>.verify_solution(start, moves, move_len: move_len)
}

suite "Comptime Taquin<3> & Taquin<4> Proven Invariants" {
    test "Taquin<3> and Taquin<4> goal states are solvable with zero heuristics" {
        let g3: u64 = Taquin<3>.goal()
        let g4: u64 = Taquin<4>.goal()
        Taquin<3>.is_solvable(g3)
            && Taquin<4>.is_solvable(g4)
            && Taquin<3>.manhattan(g3) == 0
            && Taquin<4>.manhattan(g4) == 0
            && Taquin<3>.linear_conflict(g3) == 0
            && Taquin<4>.linear_conflict(g4) == 0
    }

    test "swapping two non-zero tiles flips solvability parity on Taquin<3> and Taquin<4>" {
        let bad3: u64 = Taquin<3>.swap_cells(Taquin<3>.goal(), 0, 1)
        let bad4: u64 = Taquin<4>.swap_cells(Taquin<4>.goal(), 0, 1)
        let fixed4: u64 = Taquin<4>.swap_cells(bad4, 2, 3)
        !Taquin<3>.is_solvable(bad3)
            && !Taquin<4>.is_solvable(bad4)
            && Taquin<4>.is_solvable(fixed4)
            && Taquin<3>.manhattan(bad3) == 2
            && Taquin<3>.linear_conflict(bad3) == 2
    }
}
