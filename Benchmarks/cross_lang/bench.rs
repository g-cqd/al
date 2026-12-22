use std::hint::black_box;
use std::time::Instant;

const LOG_BYTES: usize = 33_554_432;
const JSON_BYTES: usize = 16_777_216;
const TS_COUNT: usize = 262_144;
const QUERY_COUNT: usize = 2_000_000;

#[inline(always)]
fn splitmix64(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
    let mut z = *state;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

#[inline(never)]
fn scan_logs(buf: &[u8], salt: u64) -> u64 {
    let n = buf.len();
    let mut lines: u64 = 0;
    let mut err5xx: u64 = 0;
    let mut acc: u64 = salt;
    let mut i: usize = 0;
    while i < n {
        let b = buf[i];
        if b == 10 {
            lines = lines.wrapping_add(1);
            acc = acc.wrapping_add(i as u64);
        } else if b == 53 && i > 0 && i + 2 < n && buf[i - 1] == 32 {
            let d1 = buf[i + 1];
            let d2 = buf[i + 2];
            if (48..=57).contains(&d1) && (48..=57).contains(&d2) {
                err5xx = err5xx.wrapping_add(1);
                acc ^= i as u64;
            }
        }
        i += 1;
    }
    (lines << 32) ^ (err5xx << 16) ^ (acc & 0xFFFF_FFFF)
}

#[inline(never)]
fn scan_json(buf: &[u8], salt: u64) -> u64 {
    let mut in_str = false;
    let mut esc = false;
    let mut structural: u64 = 0;
    let mut strings: u64 = 0;
    let mut pos_hash: u64 = salt;
    for (i, &b) in buf.iter().enumerate() {
        if in_str {
            if esc {
                esc = false;
            } else if b == 92 {
                esc = true;
            } else if b == 34 {
                in_str = false;
                strings = strings.wrapping_add(1);
            }
        } else if b == 34 {
            in_str = true;
        } else if matches!(b, 123 | 125 | 91 | 93 | 58 | 44) {
            structural = structural.wrapping_add(1);
            pos_hash = pos_hash.wrapping_mul(31).wrapping_add(i as u64).wrapping_add(b as u64);
        }
    }
    (structural << 32) ^ (strings << 16) ^ (pos_hash & 0xFFFF_FFFF)
}

#[inline(never)]
fn fnv1a64(buf: &[u8], salt: u64) -> u64 {
    let mut h: u64 = 0xCBF2_9CE4_8422_2325 ^ salt;
    for &b in buf {
        h = (h ^ (b as u64)).wrapping_mul(0x0000_0100_0000_01B3);
    }
    h
}

#[inline(never)]
fn query_timestamps(ts: &[u64], queries: &[u64], salt: u64) -> u64 {
    let n = ts.len();
    let mut acc: u64 = salt;
    for &target in queries {
        let mut lo: usize = 0;
        let mut hi: usize = n;
        while lo < hi {
            let mid = lo + ((hi - lo) >> 1);
            if ts[mid] < target {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        let idx = if lo < n { lo } else { n - 1 };
        acc = acc.wrapping_mul(1_315_423_911) ^ ts[idx].wrapping_sub(target);
    }
    acc
}

fn run_bench<F: FnMut(u64) -> u64>(prefix: &str, mut f: F) {
    let mut chk = black_box(f(99));
    let mut samples = [0u64; 7];
    for (r, slot) in samples.iter_mut().enumerate() {
        let t0 = Instant::now();
        chk ^= black_box(f(r as u64));
        *slot = t0.elapsed().as_nanos() as u64;
    }
    samples.sort_unstable();
    println!("{prefix}_NS={} {prefix}_CHK={chk}", samples[3]);
}

fn main() {
    let log_tmpl = b"GET /api/v1/items/000000000000 HTTP/1.1 200 0000000000000001420\n";
    let mut log_buf = vec![0u8; LOG_BYTES];
    for r in 0..(LOG_BYTES >> 6) {
        let base = r << 6;
        log_buf[base..base + 64].copy_from_slice(log_tmpl);
        if r % 17 == 0 {
            log_buf[base + 40] = b'5';
            log_buf[base + 41] = b'0';
            log_buf[base + 42] = b'3';
        }
        log_buf[base + 29] = b'0' + ((r & 7) as u8);
    }

    let json_tmpl = b"{\"id\":100001,\"ok\":true,\"msg\":\"hi \\\"ok\\\"!\",\"n\":[1,2,3,4,5,6,7]},\n";
    let mut json_buf = vec![0u8; JSON_BYTES];
    for r in 0..(JSON_BYTES >> 6) {
        let base = r << 6;
        json_buf[base..base + 64].copy_from_slice(json_tmpl);
        json_buf[base + 11] = b'0' + ((r & 7) as u8);
    }

    let mut ts = vec![0u64; TS_COUNT];
    let mut queries = vec![0u64; QUERY_COUNT];
    let mut st: u64 = 0x1234_5678_9ABC_DEF0;
    ts[0] = 1_700_000_000_000;
    for i in 1..TS_COUNT {
        ts[i] = ts[i - 1] + 10 + (splitmix64(&mut st) & 127);
    }
    let min_t = ts[0];
    let span = (ts[TS_COUNT - 1] - min_t) + 1;
    for q in &mut queries {
        *q = min_t + (splitmix64(&mut st) % span);
    }

    run_bench("LOG",  |s| scan_logs(black_box(&log_buf), s));
    run_bench("JSON", |s| scan_json(black_box(&json_buf), s));
    run_bench("HASH", |s| fnv1a64(black_box(&log_buf), s));
    run_bench("TS",   |s| query_timestamps(black_box(&ts), black_box(&queries), s));
}
