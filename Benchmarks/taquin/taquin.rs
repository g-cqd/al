use std::marker::PhantomData;
use std::time::Instant;

/// Pure trait-generic board dimension — zero `const` generic parameters, matching `al` & Swift!
trait BoardWidth {
    fn width() -> usize;
    fn goal() -> u64;
}

struct Width3;
impl BoardWidth for Width3 {
    #[inline(always)]
    fn width() -> usize { 3 }
    #[inline(always)]
    fn goal() -> u64 { 0x0000_0000_8765_4321 }
}

struct Width4;
impl BoardWidth for Width4 {
    #[inline(always)]
    fn width() -> usize { 4 }
    #[inline(always)]
    fn goal() -> u64 { 0x0FED_CBA9_8765_4321 }
}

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

struct Taquin<W: BoardWidth>(PhantomData<W>);
impl<W: BoardWidth> Taquin<W> {
    #[inline(always)]
    fn len() -> usize { W::width() * W::width() }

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
    fn find_blank(board: u64) -> usize {
        for i in 0..Self::len() {
            if Self::get_tile(board, i) == 0 {
                return i;
            }
        }
        0
    }

    #[inline(always)]
    fn tile_manhattan(tile: u8, pos: usize) -> u32 {
        if tile == 0 {
            return 0;
        }
        let target = (tile as u32) - 1;
        let w = W::width() as u32;
        let p = pos as u32;
        (p % w).abs_diff(target % w) + (p / w).abs_diff(target / w)
    }

    fn manhattan(board: u64) -> u32 {
        let mut total = 0u32;
        for pos in 0..Self::len() {
            total += Self::tile_manhattan(Self::get_tile(board, pos), pos);
        }
        total
    }

    #[inline(always)]
    fn row_conflict(board: u64, r: usize) -> u32 {
        let w = W::width();
        let base = r * w;
        let lo = (base + 1) as u8;
        let hi = (base + w) as u8;
        let mut c = 0u32;
        for i in 0..w {
            let t1 = Self::get_tile(board, base + i);
            if t1 >= lo && t1 <= hi {
                for j in (i + 1)..w {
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
    fn col_conflict(board: u64, col: usize) -> u32 {
        let w = W::width();
        let w8 = w as u8;
        let col8 = col as u8;
        let mut c = 0u32;
        for i in 0..w {
            let t1 = Self::get_tile(board, i * w + col);
            if t1 != 0 && ((t1 - 1) % w8) == col8 {
                for j in (i + 1)..w {
                    let t2 = Self::get_tile(board, j * w + col);
                    if t2 != 0 && ((t2 - 1) % w8) == col8 && t1 > t2 {
                        c += 2;
                    }
                }
            }
        }
        c
    }

    fn linear_conflict(board: u64) -> u32 {
        let mut total = 0u32;
        for idx in 0..W::width() {
            total += Self::row_conflict(board, idx);
            total += Self::col_conflict(board, idx);
        }
        total
    }

    #[inline(always)]
    fn inversions(board: u64) -> u32 {
        let len = Self::len();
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
    fn is_solvable(board: u64) -> bool {
        let w = W::width();
        let inv = Self::inversions(board);
        if (w & 1) == 1 {
            return (inv & 1) == 0;
        }
        let blank = Self::find_blank(board);
        let row_from_bottom = w - (blank / w);
        ((row_from_bottom & 1) == 1) == ((inv & 1) == 0)
    }

    #[inline(always)]
    fn step_blank(blank: usize, dir: u8) -> usize {
        let w = W::width();
        let x = blank % w;
        let y = blank / w;
        match dir {
            0 => if x > 0 { blank - 1 } else { 99 },
            1 => if x + 1 < w { blank + 1 } else { 99 },
            2 => if y > 0 { blank - w } else { 99 },
            _ => if y + 1 < w { blank + w } else { 99 },
        }
    }

    #[inline(always)]
    fn next_linear_conflict(board: u64, next_board: u64, blank: usize, next: usize, dir: u8, lc: u32) -> u32 {
        let w = W::width();
        if dir < 2 {
            let c1 = blank % w;
            let c2 = next % w;
            let old_c = Self::col_conflict(board, c1) + Self::col_conflict(board, c2);
            let new_c = Self::col_conflict(next_board, c1) + Self::col_conflict(next_board, c2);
            return lc.wrapping_sub(old_c).wrapping_add(new_c);
        }
        let r1 = blank / w;
        let r2 = next / w;
        let old_r = Self::row_conflict(board, r1) + Self::row_conflict(board, r2);
        let new_r = Self::row_conflict(next_board, r1) + Self::row_conflict(next_board, r2);
        lc.wrapping_sub(old_r).wrapping_add(new_r)
    }

    fn generate_batch(seed: u64, out: &mut [u64]) -> u64 {
        let mut st = seed;
        let mut checksum = 0u64;
        for slot in out.iter_mut() {
            let board = loop {
                let mut b = W::goal();
                let mut rem = Self::len() - 1;
                while rem > 0 {
                    st = SplitMix64::step(st);
                    let j = (SplitMix64::mix(st) % ((rem + 1) as u64)) as usize;
                    b = Self::swap_cells(b, rem, j);
                    rem -= 1;
                }
                if Self::is_solvable(b) {
                    break b;
                }
            };
            *slot = board;
            checksum ^= board;
        }
        checksum
    }

    fn verify_solution(start: u64, moves: &[u8], move_len: usize) -> bool {
        let mut board = start;
        let mut blank = Self::find_blank(board);
        for &m in &moves[..move_len] {
            let next = Self::step_blank(blank, m);
            if next >= Self::len() {
                return false;
            }
            board = Self::slide_blank(board, blank, next);
            blank = next;
        }
        board == W::goal()
    }
}

struct TaquinSolver<W: BoardWidth>(PhantomData<W>);
impl<W: BoardWidth> TaquinSolver<W> {
    const INF: u32 = 0x7FFF_FFFF;

    fn ida_dfs(
        board: u64,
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
            let next = Taquin::<W>::step_blank(blank, dir);
            if next >= Taquin::<W>::len() {
                continue;
            }
            let tile = Taquin::<W>::get_tile(board, next);
            let next_board = Taquin::<W>::slide_blank(board, blank, next);
            let next_md = (md - Taquin::<W>::tile_manhattan(tile, next)) + Taquin::<W>::tile_manhattan(tile, blank);
            let next_lc = Taquin::<W>::next_linear_conflict(board, next_board, blank, next, dir, lc);
            let t = Self::ida_dfs(next_board, next, next_md, next_lc, g + 1, bound, dir, path_out, stats);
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

    fn solve(board: u64, path_out: &mut [u8], stats: &mut [u64; 2]) -> u32 {
        let md = Taquin::<W>::manhattan(board);
        let lc = Taquin::<W>::linear_conflict(board);
        if md == 0 {
            stats[1] = 0;
            return 0;
        }
        let blank = Taquin::<W>::find_blank(board);
        let mut bound = md + lc;
        loop {
            let t = Self::ida_dfs(board, blank, md, lc, 0, bound, 4, path_out, stats);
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
    let mut board = Width4::goal();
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
            let nxt = Taquin::<Width4>::step_blank(blank, d);
            if nxt < 16 {
                nexts[count] = nxt;
                dirs[count] = d;
                count += 1;
            }
        }
        st = SplitMix64::step(st);
        let pick = (SplitMix64::mix(st) % (count as u64)) as usize;
        board = Taquin::<Width4>::slide_blank(board, blank, nexts[pick]);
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
        chk_gen3 = Taquin::<Width3>::generate_batch(0x1234_5678_9ABC_DEF0, &mut boards);
        t_gen3[r] = t0.elapsed().as_secs_f64();
    }

    let mut t_gen4 = [0.0f64; RUNS];
    let mut chk_gen4 = 0u64;
    for r in 0..RUNS {
        let t0 = Instant::now();
        chk_gen4 = Taquin::<Width4>::generate_batch(0xFEDC_BA98_7654_3210, &mut boards);
        t_gen4[r] = t0.elapsed().as_secs_f64();
    }

    Taquin::<Width3>::generate_batch(0xCAFE_BABE_0000_0003, &mut solve3);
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
            let d = TaquinSolver::<Width3>::solve(b, &mut path, &mut stats);
            moves3_sum += d as u64;
            nodes3_sum += stats[0];
            if r == 0 && !Taquin::<Width3>::verify_solution(b, &path, d as usize) {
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
            let d = TaquinSolver::<Width4>::solve(b, &mut path, &mut stats);
            moves4_sum += d as u64;
            nodes4_sum += stats[0];
            if r == 0 && !Taquin::<Width4>::verify_solution(b, &path, d as usize) {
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
