use std::thread;
use std::time::Instant;

const B2_IV: [u64; 8] = [
    0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1,
    0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179,
];
const SIGMA: [[usize; 16]; 10] = [
    [0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15], [14,10,4,8,9,15,13,6,1,12,0,2,11,7,5,3],
    [11,8,12,0,5,2,15,13,10,14,3,6,7,1,9,4], [7,9,3,1,13,12,11,14,2,6,5,10,4,0,15,8],
    [9,0,5,7,2,4,10,15,14,1,11,12,6,8,3,13], [2,12,6,10,0,11,8,3,4,13,7,5,15,14,1,9],
    [12,5,1,15,14,13,4,10,0,7,6,3,9,2,8,11], [13,11,7,14,12,1,3,9,5,0,15,4,8,6,2,10],
    [6,15,14,9,11,3,0,8,12,2,13,7,1,4,10,5], [10,2,8,4,7,6,1,5,15,11,9,14,3,12,13,0],
];

#[inline(always)]
fn b2_g(v: &mut [u64; 16], a: usize, b: usize, c: usize, d: usize, x: u64, y: u64) {
    v[a] = v[a].wrapping_add(v[b]).wrapping_add(x); v[d] = (v[d] ^ v[a]).rotate_right(32);
    v[c] = v[c].wrapping_add(v[d]);                 v[b] = (v[b] ^ v[c]).rotate_right(24);
    v[a] = v[a].wrapping_add(v[b]).wrapping_add(y); v[d] = (v[d] ^ v[a]).rotate_right(16);
    v[c] = v[c].wrapping_add(v[d]);                 v[b] = (v[b] ^ v[c]).rotate_right(63);
}

fn blake2b(data: &[u8], out: &mut [u8]) {
    let mut st = B2_IV;
    st[0] ^= 0x01010000 | (out.len() as u64);
    let mut off = 0usize;
    let mut total = 0u64;
    loop {
        let rem = data.len() - off;
        let last = rem <= 128;
        let take = if last { rem } else { 128 };
        let mut m = [0u64; 16];
        for i in 0..take { m[i >> 3] |= (data[off + i] as u64) << ((i & 7) * 8); }
        total = total.wrapping_add(take as u64);
        let mut v = [0u64; 16];
        v[..8].copy_from_slice(&st);
        v[8..].copy_from_slice(&B2_IV);
        v[12] ^= total;
        if last { v[14] ^= u64::MAX; }
        for r in 0..12 {
            let s = &SIGMA[r % 10];
            b2_g(&mut v, 0,4,8,12,  m[s[0]],m[s[1]]);  b2_g(&mut v, 1,5,9,13,  m[s[2]],m[s[3]]);
            b2_g(&mut v, 2,6,10,14, m[s[4]],m[s[5]]);  b2_g(&mut v, 3,7,11,15, m[s[6]],m[s[7]]);
            b2_g(&mut v, 0,5,10,15, m[s[8]],m[s[9]]);  b2_g(&mut v, 1,6,11,12, m[s[10]],m[s[11]]);
            b2_g(&mut v, 2,7,8,13,  m[s[12]],m[s[13]]); b2_g(&mut v, 3,4,9,14,  m[s[14]],m[s[15]]);
        }
        for i in 0..8 { st[i] ^= v[i] ^ v[i + 8]; }
        if last { break; }
        off += 128;
    }
    for (i, b) in out.iter_mut().enumerate() { *b = ((st[i >> 3] >> ((i & 7) * 8)) & 0xFF) as u8; }
}

fn h_prime(input: &[u8], out: &mut [u8]) {
    let mut pref = Vec::with_capacity(input.len() + 4);
    pref.extend_from_slice(&(out.len() as u32).to_le_bytes());
    pref.extend_from_slice(input);
    if out.len() <= 64 { blake2b(&pref, out); return; }
    let mut cur = [0u8; 64];
    let mut nxt = [0u8; 64];
    blake2b(&pref, &mut cur);
    out[..32].copy_from_slice(&cur[..32]);
    let mut pos = 32;
    while out.len() - pos > 64 {
        blake2b(&cur, &mut nxt);
        out[pos..pos + 32].copy_from_slice(&nxt[..32]);
        cur = nxt;
        pos += 32;
    }
    let tail = out.len() - pos;
    blake2b(&cur, &mut nxt[..tail]);
    out[pos..].copy_from_slice(&nxt[..tail]);
}

#[inline(always)]
fn blamka(x: u64, y: u64) -> u64 {
    x.wrapping_add(y).wrapping_add(2u64.wrapping_mul((x & 0xFFFF_FFFF).wrapping_mul(y & 0xFFFF_FFFF)))
}

#[inline(always)]
fn gb(v: &mut [u64; 16], a: usize, b: usize, c: usize, d: usize) {
    v[a] = blamka(v[a], v[b]); v[d] = (v[d] ^ v[a]).rotate_right(32);
    v[c] = blamka(v[c], v[d]); v[b] = (v[b] ^ v[c]).rotate_right(24);
    v[a] = blamka(v[a], v[b]); v[d] = (v[d] ^ v[a]).rotate_right(16);
    v[c] = blamka(v[c], v[d]); v[b] = (v[b] ^ v[c]).rotate_right(63);
}

#[inline(always)]
fn permute_16(v: &mut [u64; 16]) {
    gb(v,0,4,8,12); gb(v,1,5,9,13); gb(v,2,6,10,14); gb(v,3,7,11,15);
    gb(v,0,5,10,15); gb(v,1,6,11,12); gb(v,2,7,8,13); gb(v,3,4,9,14);
}

#[inline(always)]
fn permute_block(z: &mut [u64; 128]) {
    let mut v = [0u64; 16];
    for row in 0..8 {
        let base = row * 16;
        v.copy_from_slice(&z[base..base + 16]);
        permute_16(&mut v);
        z[base..base + 16].copy_from_slice(&v);
    }
    for col in 0..8 {
        for p in 0..8 { v[2 * p] = z[2 * col + 16 * p]; v[2 * p + 1] = z[2 * col + 16 * p + 1]; }
        permute_16(&mut v);
        for p in 0..8 { z[2 * col + 16 * p] = v[2 * p]; z[2 * col + 16 * p + 1] = v[2 * p + 1]; }
    }
}

fn compress_block(dst: &mut [u64], prev: &[u64], refb: &[u64], with_xor: bool) {
    let mut r = [0u64; 128];
    let mut z = [0u64; 128];
    for i in 0..128 { let x = prev[i] ^ refb[i]; r[i] = x; z[i] = x; }
    permute_block(&mut z);
    if with_xor { for i in 0..128 { dst[i] ^= z[i] ^ r[i]; } }
    else        { for i in 0..128 { dst[i] = z[i] ^ r[i]; } }
}

fn compress_zero(dst: &mut [u64; 128], src: &[u64; 128]) {
    let mut z = *src;
    permute_block(&mut z);
    for i in 0..128 { dst[i] = z[i] ^ src[i]; }
}

fn ref_col(pass: u32, slice: u32, lane_len: u32, idx: u32, pseudo_low: u32, same_lane: bool) -> u32 {
    let seg = lane_len >> 2;
    let base = if pass == 0 { slice * seg } else { lane_len - seg };
    let area = if same_lane { base + idx - 1 } else if idx == 0 { base - 1 } else { base };
    let p64 = pseudo_low as u64;
    let sq = (p64 * p64) >> 32;
    let rel = (area as u64) - 1 - (((area as u64) * sq) >> 32);
    let start = if pass == 0 || slice == 3 { 0 } else { (slice + 1) * seg };
    let col = (start as u64) + rel;
    (if col >= lane_len as u64 { col - lane_len as u64 } else { col }) as u32
}

struct SyncPtr(*mut u64);
unsafe impl Sync for SyncPtr {}
unsafe impl Send for SyncPtr {}

unsafe fn fill_segment(ptr: *mut u64, lanes: u32, lane_len: u32, passes: u32, pass: u32, slice: u32, lane: u32) {
    let seg = lane_len >> 2;
    let indep = pass == 0 && slice < 2;
    let mut addr = [0u64; 128];
    let mut inp = [0u64; 128];
    let mut scr = [0u64; 128];
    if indep {
        inp[0] = pass as u64; inp[1] = lane as u64; inp[2] = slice as u64;
        inp[3] = (lanes as u64) * (lane_len as u64); inp[4] = passes as u64; inp[5] = 2;
        if pass == 0 && slice == 0 { inp[6] += 1; compress_zero(&mut scr, &inp); compress_zero(&mut addr, &scr); }
    }
    let lane_base = (lane as usize) * (lane_len as usize);
    let first = if pass == 0 && slice == 0 { 2 } else { 0 };
    for idx in first..seg {
        let col = slice * seg + idx;
        let prev = if col == 0 { lane_len - 1 } else { col - 1 };
        let pseudo = if indep {
            if (idx & 127) == 0 { inp[6] += 1; compress_zero(&mut scr, &inp); compress_zero(&mut addr, &scr); }
            addr[(idx & 127) as usize]
        } else {
            unsafe { *ptr.add((lane_base + prev as usize) * 128) }
        };
        let rlane = if pass == 0 && slice == 0 { lane } else { ((pseudo >> 32) as u32) % lanes };
        let rcol = ref_col(pass, slice, lane_len, idx, pseudo as u32, rlane == lane);
        unsafe {
            let dst = std::slice::from_raw_parts_mut(ptr.add((lane_base + col as usize) * 128), 128);
            let pr = std::slice::from_raw_parts(ptr.add((lane_base + prev as usize) * 128), 128);
            let rf = std::slice::from_raw_parts(ptr.add(((rlane as usize) * (lane_len as usize) + rcol as usize) * 128), 128);
            compress_block(dst, pr, rf, pass != 0);
        }
    }
}

fn argon2id(pwd: &[u8], salt: &[u8], mem_kib: u32, passes: u32, lanes: u32, threads: u32) -> [u8; 32] {
    let lane_len = (mem_kib / (4 * lanes)) * 4;
    let mut mem = vec![0u64; (lanes as usize) * (lane_len as usize) * 128];
    let mut h0_in = Vec::with_capacity(40 + pwd.len() + salt.len());
    for v in [lanes, 32, mem_kib, passes, 0x13, 2, pwd.len() as u32] { h0_in.extend_from_slice(&v.to_le_bytes()); }
    h0_in.extend_from_slice(pwd);
    h0_in.extend_from_slice(&(salt.len() as u32).to_le_bytes());
    h0_in.extend_from_slice(salt);
    h0_in.extend_from_slice(&0u32.to_le_bytes());
    h0_in.extend_from_slice(&0u32.to_le_bytes());
    let mut seed = [0u8; 64];
    blake2b(&h0_in, &mut seed);
    let mut inp = [0u8; 72];
    inp[..64].copy_from_slice(&seed);
    let mut blk = [0u8; 1024];
    for lane in 0..lanes {
        for col in 0..2u32 {
            inp[64..68].copy_from_slice(&col.to_le_bytes());
            inp[68..72].copy_from_slice(&lane.to_le_bytes());
            h_prime(&inp, &mut blk);
            let base = ((lane as usize) * (lane_len as usize) + col as usize) * 128;
            for w in 0..128 {
                mem[base + w] = u64::from_le_bytes(blk[w * 8..w * 8 + 8].try_into().unwrap());
            }
        }
    }
    let wcnt = threads.clamp(1, lanes);
    let sp = SyncPtr(mem.as_mut_ptr());
    for pass in 0..passes {
        for slice in 0..4 {
            if wcnt == 1 {
                for lane in 0..lanes { unsafe { fill_segment(sp.0, lanes, lane_len, passes, pass, slice, lane); } }
            } else {
                thread::scope(|s| {
                    for wid in 0..wcnt {
                        let p = SyncPtr(sp.0);
                        s.spawn(move || {
                            let p = p;
                            let mut ln = wid;
                            while ln < lanes {
                                unsafe { fill_segment(p.0, lanes, lane_len, passes, pass, slice, ln); }
                                ln += wcnt;
                            }
                        });
                    }
                });
            }
        }
    }
    let mut last = [0u8; 1024];
    for lane in 0..lanes as usize {
        let base = (lane * (lane_len as usize) + (lane_len as usize) - 1) * 128;
        for w in 0..128 {
            let bs = mem[base + w].to_le_bytes();
            for b in 0..8 { last[w * 8 + b] ^= bs[b]; }
        }
    }
    let mut tag = [0u8; 32];
    h_prime(&last, &mut tag);
    tag
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mem_kib: u32 = args[1].parse().unwrap();
    let passes: u32 = args[2].parse().unwrap();
    let lanes: u32 = args[3].parse().unwrap();
    let threads: u32 = args[4].parse().unwrap();
    let iters: usize = args[5].parse().unwrap();
    let pwd = [1u8; 32];
    let salt = [2u8; 16];
    let _warm = argon2id(&pwd, &salt, mem_kib, passes, lanes, threads);
    let mut best_ms = f64::MAX;
    let mut tag = [0u8; 32];
    for _ in 0..iters {
        let t0 = Instant::now();
        tag = argon2id(&pwd, &salt, mem_kib, passes, lanes, threads);
        let ms = t0.elapsed().as_secs_f64() * 1000.0;
        if ms < best_ms { best_ms = ms; }
    }
    print!("{:.3} ", best_ms);
    for b in tag { print!("{:02x}", b); }
    println!();
}
