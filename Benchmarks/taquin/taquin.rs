use std::time::Instant;

struct SplitMix64;
impl SplitMix64 {
    #[inline(always)]
    fn step(state: u64) -> u64 {
        state.wrapping_add(0x9E37_79B9_7F4A_7C15)
    }

    #[inline(always)]
    fn mix(state: u64) -> u64 {
        let z1 = (state ^ (state >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        let z2 = (z1 ^ (z1 >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z2 ^ (z2 >> 31)
    }
}

struct Taquin;
impl Taquin {
    const GOAL_3X3: u64 = 0x0000_0000_8765_4321;
    const GOAL_4X4: u64 = 0x0FED_CBA9_8765_4321;

    #[inline(always)]
    fn get_tile(board: u64, pos: usize) -> u8 {
        ((board >> ((pos as u64) * 4)) & 15) as u8
    }

    #[inline(always)]
    fn swap_cells(board: u64, a: usize, b: usize) -> u64 {
        let sa = (a as u64) * 4;
        let sb = (b as u64) * 4;
        let diff = ((board >> sa) & 15) ^ ((board >> sb) & 15);
        board ^ (diff << sa) ^ (diff << sb)
    }

    #[inline(always)]
    fn slide_blank(board: u64, blank: usize, next: usize) -> u64 {
        let sb = (blank as u64) * 4;
        let sn = (next as u64) * 4;
        let tile = (board >> sn) & 15;
        (board ^ (tile << sn)) | (tile << sb)
    }

    #[inline(always)]
    fn find_blank(board: u64, len: usize) -> usize {
        for i in 0..len {
            if Self::get_tile(board, i) == 0 {
                return i;
            }
        }
        0
    }

    #[inline(always)]
    fn tile_manhattan(tile: u8, pos: usize, width: usize) -> u32 {
        if tile == 0 {
            return 0;
        }
        let target = (tile as u32) - 1;
        let w = width as u32;
        let p = pos as u32;
        (p % w).abs_diff(target % w) + (p / w).abs_diff(target / w)
    }

    fn manhattan(board: u64, width: usize) -> u32 {
        let len = width * width;
        let mut total = 0u32;
        for pos in 0..len {
            total += Self::tile_manhattan(Self::get_tile(board, pos), pos, width);
        }
        total
    }

    #[inline(always)]
    fn row_conflict(board: u64, r: usize, width: usize) -> u32 {
        let base = r * width;
        let lo = (base + 1) as u8;
        let hi = (base + width) as u8;
        let mut c = 0u32;
        for i in 0..width {
            let t1 = Self::get_tile(board, base + i);
            if t1 >= lo && t1 <= hi {
                for j in (i + 1)..width {
                    let t2 = Self::get_tile(board, base + j);
                    if t2 >= lo && t2 <= hi && t1 > t2 {
                        c += 2;
                    }
                }
            }
        }
        c
    }

    #[inline(always)]
    fn col_conflict(board: u64, col: usize, width: usize) -> u32 {
        let w8 = width as u8;
        let col8 = col as u8;
        let mut c = 0u32;
        for i in 0..width {
            let t1 = Self::get_tile(board, i * width + col);
            if t1 != 0 && ((t1 - 1) % w8) == col8 {
                for j in (i + 1)..width {
                    let t2 = Self::get_tile(board, j * width + col);
                    if t2 != 0 && ((t2 - 1) % w8) == col8 && t1 > t2 {
                        c += 2;
                    }
                }
            }
        }
        c
    }

    fn linear_conflict(board: u64, width: usize) -> u32 {
        let mut total = 0u32;
        for idx in 0..width {
            total += Self::row_conflict(board, idx, width);
            total += Self::col_conflict(board, idx, width);
        }
        total
    }

    #[inline(always)]
    fn inversions(board: u64, width: usize) -> u32 {
        let len = width * width;
        let mut inv = 0u32;
        for i in 0..len {
            let a = Self::get_tile(board, i);
            if a != 0 {
                for j in (i + 1)..len {
                    let b = Self::get_tile(board, j);
                    if b != 0 && a > b {
                        inv += 1;
                    }
                }
            }
        }
        inv
    }

    #[inline(always)]
    fn is_solvable(board: u64, width: usize) -> bool {
        let inv = Self::inversions(board, width);
        if (width & 1) == 1 {
            return (inv & 1) == 0;
        }
        let blank = Self::find_blank(board, width * width);
        let row_from_bottom = width - (blank / width);
        ((row_from_bottom & 1) == 1) == ((inv & 1) == 0)
    }

    fn generate_batch(width: usize, seed: u64, out: &mut [u64]) -> u64 {
        let len = width * width;
        let start_goal = if width == 3 { Self::GOAL_3X3 } else { Self::GOAL_4X4 };
        let mut st = seed;
        let mut checksum = 0u64;
        for slot in out.iter_mut() {
            let board = loop {
                let mut b = start_goal;
                let mut rem = len - 1;
                while rem > 0 {
                    st = SplitMix64::step(st);
                    let j = (SplitMix64::mix(st) % ((rem + 1) as u64)) as usize;
                    b = Self::swap_cells(b, rem, j);
                    rem -= 1;
                }
                if Self::is_solvable(b, width) {
                    break b;
                }
            };
            *slot = board;
            checksum ^= board;
        }
        checksum
    }

    fn verify_solution(start: u64, width: usize, moves: &[u8], move_len: usize) -> bool {
        let goal = if width == 3 { Self::GOAL_3X3 } else { Self::GOAL_4X4 };
        let mut board = start;
        let mut blank = Self::find_blank(board, width * width);
        for i in 0..move_len {
            let next = TaquinSolver::step_blank(blank, moves[i], width);
            if next >= width * width {
                return false;
            }
            board = Self::slide_blank(board, blank, next);
            blank = next;
        }
        board == goal
    }
}

struct TaquinSolver;
impl TaquinSolver {
    const INF: u32 = 0x7FFF_FFFF;

    #[inline(always)]
    fn step_blank(blank: usize, dir: u8, width: usize) -> usize {
        let x = blank % width;
        let y = blank / width;
        match dir {
            0 => if x > 0 { blank - 1 } else { 99 },
            1 => if x + 1 < width { blank + 1 } else { 99 },
            2 => if y > 0 { blank - width } else { 99 },
            _ => if y + 1 < width { blank + width } else { 99 },
        }
    }

    #[inline(always)]
    fn next_linear_conflict(
        board: u64,
        next_board: u64,
        blank: usize,
        next: usize,
        dir: u8,
        lc: u32,
        width: usize,
    ) -> u32 {
        if dir < 2 {
            let c1 = blank % width;
            let c2 = next % width;
            let old_c = Taquin::col_conflict(board, c1, width) + Taquin::col_conflict(board, c2, width);
            let new_c = Taquin::col_conflict(next_board, c1, width) + Taquin::col_conflict(next_board, c2, width);
            return lc.wrapping_sub(old_c).wrapping_add(new_c);
        }
        let r1 = blank / width;
        let r2 = next / width;
        let old_r = Taquin::row_conflict(board, r1, width) + Taquin::row_conflict(board, r2, width);
        let new_r = Taquin::row_conflict(next_board, r1, width) + Taquin::row_conflict(next_board, r2, width);
        lc.wrapping_sub(old_r).wrapping_add(new_r)
    }

    fn ida_dfs(
        board: u64,
        width: usize,
        blank: usize,
        md: u32,
        lc: u32,
        g: u32,
        bound: u32,
        last_dir: u8,
        path_out: &mut [u8],
        stats: &mut [u64; 2],
    ) -> u32 {
        stats[0] += 1;
        let f = g + md + lc;
        if f > bound {
            return f;
        }
        if md == 0 {
            stats[1] = g as u64;
            return 0;
        }
        let mut min_over = Self::INF;
        for dir in 0u8..4 {
            if last_dir < 4 && dir == (last_dir ^ 1) {
                continue;
            }
            let next = Self::step_blank(blank, dir, width);
            if next >= 99 {
                continue;
            }
            let tile = Taquin::get_tile(board, next);
            let next_board = Taquin::slide_blank(board, blank, next);
            let next_md = (md - Taquin::tile_manhattan(tile, next, width))
                + Taquin::tile_manhattan(tile, blank, width);
            let next_lc = Self::next_linear_conflict(board, next_board, blank, next, dir, lc, width);
            let t = Self::ida_dfs(next_board, width, next, next_md, next_lc, g + 1, bound, dir, path_out, stats);
            if t == 0 {
                path_out[g as usize] = dir;
                return 0;
            }
            if t < min_over {
                min_over = t;
            }
        }
        min_over
    }

    fn solve(board: u64, width: usize, path_out: &mut [u8], stats: &mut [u64; 2]) -> u32 {
        let md = Taquin::manhattan(board, width);
        let lc = Taquin::linear_conflict(board, width);
        if md == 0 {
            stats[1] = 0;
            return 0;
        }
        let blank = Taquin::find_blank(board, width * width);
        let mut bound = md + lc;
        loop {
            let t = Self::ida_dfs(board, width, blank, md, lc, 0, bound, 4, path_out, stats);
            if t == 0 {
                return stats[1] as u32;
            }
            if t >= Self::INF {
                return Self::INF;
            }
            bound = t;
        }
    }
}

fn scramble_4x4(seed: u64, steps: usize) -> u64 {
    let mut board = Taquin::GOAL_4X4;
    let mut blank = 15usize;
    let mut last_dir = 4u8;
    let mut st = seed;
    for _ in 0..steps {
        let mut nexts = [0usize; 4];
        let mut dirs = [0u8; 4];
        let mut count = 0usize;
        for d in 0u8..4 {
            if last_dir < 4 && d == (last_dir ^ 1) {
                continue;
            }
            let nxt = TaquinSolver::step_blank(blank, d, 4);
            if nxt < 16 {
                nexts[count] = nxt;
                dirs[count] = d;
                count += 1;
            }
        }
        st = SplitMix64::step(st);
        let pick = (SplitMix64::mix(st) % (count as u64)) as usize;
        board = Taquin::slide_blank(board, blank, nexts[pick]);
        blank = nexts[pick];
        last_dir = dirs[pick];
    }
    board
}

fn median(vals: &mut [f64]) -> f64 {
    vals.sort_by(|a, b| a.total_cmp(b));
    vals[vals.len() / 2]
}

fn main() {
    const RUNS: usize = 7;
    const GEN_N: usize = 100_000;
    const SOLVE3_N: usize = 2_000;
    const SOLVE4_N: usize = 12;

    let mut boards = vec![0u64; GEN_N];
    let mut solve3 = vec![0u64; SOLVE3_N];
    let mut solve4 = vec![0u64; SOLVE4_N];
    let mut path = [0u8; 128];
    let mut stats: [u64; 2];

    let mut t_gen3 = [0.0f64; RUNS];
    let mut chk_gen3 = 0u64;
    for r in 0..RUNS {
        let t0 = Instant::now();
        chk_gen3 = Taquin::generate_batch(3, 0x1234_5678_9ABC_DEF0, &mut boards);
        t_gen3[r] = t0.elapsed().as_secs_f64();
    }

    let mut t_gen4 = [0.0f64; RUNS];
    let mut chk_gen4 = 0u64;
    for r in 0..RUNS {
        let t0 = Instant::now();
        chk_gen4 = Taquin::generate_batch(4, 0xFEDC_BA98_7654_3210, &mut boards);
        t_gen4[r] = t0.elapsed().as_secs_f64();
    }

    Taquin::generate_batch(3, 0xCAFE_BABE_0000_0003, &mut solve3);
    for i in 0..SOLVE4_N {
        solve4[i] = scramble_4x4(0xDEAD_0000_0000_0000u64 + ((i + 1) as u64) * 7919, 34 + (i % 5) * 2);
    }

    let mut t_s3 = [0.0f64; RUNS];
    let mut moves3_sum = 0u64;
    let mut nodes3_sum = 0u64;
    for r in 0..RUNS {
        moves3_sum = 0;
        nodes3_sum = 0;
        let t0 = Instant::now();
        for (i, &b) in solve3.iter().enumerate() {
            stats = [0, 0];
            let d = TaquinSolver::solve(b, 3, &mut path, &mut stats);
            moves3_sum += d as u64;
            nodes3_sum += stats[0];
            if r == 0 && !Taquin::verify_solution(b, 3, &path, d as usize) {
                panic!("rust 3x3 verify FAILED on board {}", i);
            }
        }
        t_s3[r] = t0.elapsed().as_secs_f64();
    }

    let mut t_s4 = [0.0f64; RUNS];
    let mut moves4_sum = 0u64;
    let mut nodes4_sum = 0u64;
    for r in 0..RUNS {
        moves4_sum = 0;
        nodes4_sum = 0;
        let t0 = Instant::now();
        for (i, &b) in solve4.iter().enumerate() {
            stats = [0, 0];
            let d = TaquinSolver::solve(b, 4, &mut path, &mut stats);
            moves4_sum += d as u64;
            nodes4_sum += stats[0];
            if r == 0 && !Taquin::verify_solution(b, 4, &path, d as usize) {
                panic!("rust 4x4 verify FAILED on board {}", i);
            }
        }
        t_s4[r] = t0.elapsed().as_secs_f64();
    }

    println!("LANG=rust");
    println!("GEN3_MS={:.3} GEN3_CHK={:016x}", median(&mut t_gen3) * 1000.0, chk_gen3);
    println!("GEN4_MS={:.3} GEN4_CHK={:016x}", median(&mut t_gen4) * 1000.0, chk_gen4);
    println!("SOLVE3_MS={:.3} SOLVE3_MOVES={} SOLVE3_NODES={}", median(&mut t_s3) * 1000.0, moves3_sum, nodes3_sum);
    println!("SOLVE4_MS={:.3} SOLVE4_MOVES={} SOLVE4_NODES={}", median(&mut t_s4) * 1000.0, moves4_sum, nodes4_sum);
}
