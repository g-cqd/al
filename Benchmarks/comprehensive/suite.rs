use std::convert::TryInto;
use std::time::Instant;

const LOG_BYTES: usize = 33_554_432;
const JSON_BYTES: usize = 16_777_216;
const TS_COUNT: usize = 262_144;
const QUERY_COUNT: usize = 2_000_000;
const PROTO_COUNT: usize = 500_000;
const SORT_COUNT: usize = 500_000;
const MAT_N: usize = 160;
const MAT_REPS: usize = 8;
const CHACHA_BYTES: usize = 16_777_216;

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
    let (mut lines, mut err5xx, mut acc) = (0u64, 0u64, salt);
    for i in 0..n {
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
    }
    (lines << 32) ^ (err5xx << 16) ^ (acc & 0xFFFF_FFFF)
}

#[inline(never)]
fn scan_json(buf: &[u8], salt: u64) -> u64 {
    let (mut in_str, mut esc) = (false, false);
    let (mut structural, mut strings, mut pos_hash) = (0u64, 0u64, salt);
    for (i, &b) in buf.iter().enumerate() {
        if in_str {
            if esc { esc = false; }
            else if b == 92 { esc = true; }
            else if b == 34 { in_str = false; strings = strings.wrapping_add(1); }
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
    let mut h = 0xCBF2_9CE4_8422_2325u64 ^ salt;
    for &b in buf { h = (h ^ b as u64).wrapping_mul(0x0000_0100_0000_01B3); }
    h
}

#[inline(never)]
fn query_timestamps(ts: &[u64], queries: &[u64], salt: u64) -> u64 {
    let n = ts.len();
    let mut acc = salt;
    for &target in queries {
        let (mut lo, mut hi) = (0usize, n);
        while lo < hi {
            let mid = lo + ((hi - lo) >> 1);
            if ts[mid] < target { lo = mid + 1; } else { hi = mid; }
        }
        acc = acc.wrapping_mul(131).wrapping_add(lo as u64).wrapping_add(if lo < n { ts[lo] } else { 0 });
    }
    acc
}

#[inline(always)]
fn put_varint(buf: &mut [u8], mut pos: usize, mut v: u64) -> usize {
    for _ in 0..10 {
        if v < 0x80 {
            if pos < buf.len() { buf[pos] = v as u8; pos += 1; }
            break;
        }
        if pos < buf.len() { buf[pos] = ((v & 0x7F) | 0x80) as u8; pos += 1; }
        v >>= 7;
    }
    pos
}

#[inline(always)]
fn read_varint(buf: &[u8], mut pos: usize, end: usize) -> (usize, u64) {
    let (mut v, mut sh) = (0u64, 0u32);
    for _ in 0..10 {
        if pos >= end { break; }
        let b = buf[pos];
        pos += 1;
        v |= ((b & 0x7F) as u64) << sh;
        if (b & 0x80) == 0 { break; }
        sh += 7;
    }
    (pos, v)
}

#[inline(never)]
fn bench_proto_wire(wire: &mut [u8], count: usize) -> u64 {
    let mut p = 0usize;
    let mut seed = 0x517C_C1B7_2722_0A95u64;
    for _ in 0..count {
        let id = splitmix64(&mut seed) & 0x0FFF_FFFF;
        let delta = (splitmix64(&mut seed) & 0xFFFF_FFFF) as i64 - 0x7FFF_FFFF;
        let ts = splitmix64(&mut seed);
        let zz = ((delta as u64) << 1) ^ ((delta >> 63) as u64);
        if p < wire.len() { wire[p] = 0x08; p += 1; }
        p = put_varint(wire, p, id);
        if p < wire.len() { wire[p] = 0x10; p += 1; }
        p = put_varint(wire, p, zz);
        if p + 9 <= wire.len() {
            wire[p] = 0x19; p += 1;
            wire[p..p + 8].copy_from_slice(&ts.to_le_bytes());
            p += 8;
        }
    }
    let mut r = 0usize;
    let mut acc = p as u64;
    while r < p {
        let tag = wire[r]; r += 1;
        if tag == 0x08 {
            let (nr, v) = read_varint(wire, r, p); r = nr;
            acc = acc.wrapping_mul(131).wrapping_add(v);
        } else if tag == 0x10 {
            let (nr, v) = read_varint(wire, r, p); r = nr;
            let d = (v >> 1) ^ 0u64.wrapping_sub(v & 1);
            acc ^= d;
        } else if tag == 0x19 && r + 8 <= p {
            let v64 = u64::from_le_bytes(wire[r..r + 8].try_into().unwrap());
            r += 8; acc = acc.wrapping_add(v64);
        } else { break; }
    }
    acc
}

fn radix_pass(src: &[u64], dst: &mut [u64], shift: u32, counts: &mut [u32; 256]) {
    counts.fill(0);
    for &v in src { counts[((v >> shift) & 0xFF) as usize] += 1; }
    let mut sum = 0u32;
    for c in counts.iter_mut() { let old = *c; *c = sum; sum += old; }
    for &v in src {
        let b = ((v >> shift) & 0xFF) as usize;
        let idx = counts[b] as usize;
        counts[b] += 1;
        dst[idx] = v;
    }
}

#[inline(never)]
fn bench_radix_sort(a: &mut [u64], b: &mut [u64]) -> u64 {
    let mut counts = [0u32; 256];
    for pass in 0..4u32 {
        let sh0 = pass * 16;
        radix_pass(a, b, sh0, &mut counts);
        radix_pass(b, a, sh0 + 8, &mut counts);
    }
    let (mut acc, mut ok) = (0u64, 1u64);
    for i in 0..a.len() {
        if i > 0 && a[i - 1] > a[i] { ok = 0; }
        acc = acc.wrapping_mul(31) ^ a[i];
    }
    acc ^ ok
}

#[inline(never)]
fn bench_matmul(a: &[f64], b: &[f64], c: &mut [f64], n: usize, reps: usize) -> u64 {
    let mut acc = 0u64;
    for rep in 0..reps {
        c.fill(0.0);
        for i in 0..n {
            let row = i * n;
            for k in 0..n {
                let aik = a[row + k];
                let boff = k * n;
                for j in 0..n { c[row + j] += aik * b[boff + j]; }
            }
        }
        let mut sum = 0u64;
        for &v in c.iter() { sum = sum.wrapping_add(v as u64); }
        acc = acc.wrapping_mul(131).wrapping_add(sum).wrapping_add(rep as u64);
    }
    acc
}

#[inline(always)]
fn qr(s: &mut [u32; 16], a: usize, b: usize, c: usize, d: usize) {
    s[a] = s[a].wrapping_add(s[b]); s[d] = (s[d] ^ s[a]).rotate_left(16);
    s[c] = s[c].wrapping_add(s[d]); s[b] = (s[b] ^ s[c]).rotate_left(12);
    s[a] = s[a].wrapping_add(s[b]); s[d] = (s[d] ^ s[a]).rotate_left(8);
    s[c] = s[c].wrapping_add(s[d]); s[b] = (s[b] ^ s[c]).rotate_left(7);
}

#[inline(never)]
fn bench_chacha20(buf: &mut [u8]) -> u64 {
    let mut init_st = [0u32; 16];
    init_st[0] = 0x6170_7865; init_st[1] = 0x3320_646E; init_st[2] = 0x7962_2D32; init_st[3] = 0x6B20_6574;
    for i in 0..8 { init_st[4 + i] = 0x0302_0100u32.wrapping_add((i as u32).wrapping_mul(0x0404_0404)); }
    init_st[12] = 1; init_st[13] = 0x0900_0000; init_st[14] = 0x4A00_0000; init_st[15] = 0;
    for (blk, chunk) in buf.chunks_exact_mut(64).enumerate() {
        let mut st = init_st;
        st[12] = (blk + 1) as u32;
        for _ in 0..10 {
            qr(&mut st, 0, 4, 8, 12); qr(&mut st, 1, 5, 9, 13); qr(&mut st, 2, 6, 10, 14); qr(&mut st, 3, 7, 11, 15);
            qr(&mut st, 0, 5, 10, 15); qr(&mut st, 1, 6, 11, 12); qr(&mut st, 2, 7, 8, 13); qr(&mut st, 3, 4, 9, 14);
        }
        for w in 0..16 {
            let ks = st[w].wrapping_add(if w == 12 { (blk + 1) as u32 } else { init_st[w] });
            let off = w * 4;
            let v = u32::from_le_bytes(chunk[off..off + 4].try_into().unwrap()) ^ ks;
            chunk[off..off + 4].copy_from_slice(&v.to_le_bytes());
        }
    }
    let mut h = 0xCBF2_9CE4_8422_2325u64;
    for i in (0..buf.len()).step_by(64) { h = (h ^ buf[i] as u64).wrapping_mul(0x0000_0100_0000_01B3); }
    h
}

fn main() {
    let mut log_buf = vec![0u8; LOG_BYTES];
    let ok = b"2026-04-12T10:15:30Z GET /api/v1/orders/98412 200 1421\n";
    let err = b"2026-04-12T10:15:31Z POST /api/v1/checkout 503 88420\n";
    let (mut pos, mut row) = (0usize, 0u64);
    while pos < LOG_BYTES {
        let line: &[u8] = if (row & 7) == 5 { err } else { ok };
        let take = (LOG_BYTES - pos).min(line.len());
        log_buf[pos..pos + take].copy_from_slice(&line[..take]);
        pos += take; row += 1;
    }
    let mut json_buf = vec![0u8; JSON_BYTES];
    let rec = b"{\"id\":48219,\"service\":\"edge-gw\",\"msg\":\"ok \\\"quoted\\\" path\",\"lat_us\":312,\"tags\":[\"prod\",\"eu\"]},";
    pos = 0;
    while pos < JSON_BYTES {
        let take = (JSON_BYTES - pos).min(rec.len());
        json_buf[pos..pos + take].copy_from_slice(&rec[..take]);
        pos += take;
    }
    let mut ts = vec![0u64; TS_COUNT];
    let (mut seed, mut cur) = (0x243F_6A88_85A3_08D3u64, 1_700_000_000u64);
    for v in ts.iter_mut() { cur = cur.wrapping_add((splitmix64(&mut seed) & 255) + 1); *v = cur; }
    let span_ts = cur - 1_700_000_000 + 64;
    let mut queries = vec![0u64; QUERY_COUNT];
    for q in queries.iter_mut() { *q = 1_700_000_000 + (splitmix64(&mut seed) % span_ts); }
    let mut wire = vec![0u8; 16_777_216];
    let mut sort_a = vec![0u64; SORT_COUNT];
    let mut sort_b = vec![0u64; SORT_COUNT];
    for v in sort_a.iter_mut() { *v = splitmix64(&mut seed); }
    let mut mat_a = vec![0.0f64; MAT_N * MAT_N];
    let mut mat_b = vec![0.0f64; MAT_N * MAT_N];
    let mut mat_c = vec![0.0f64; MAT_N * MAT_N];
    for i in 0..MAT_N {
        for j in 0..MAT_N {
            mat_a[i * MAT_N + j] = ((i * 7 + j * 13) & 7) as f64;
            mat_b[i * MAT_N + j] = ((i * 11 + j * 5 + 3) & 7) as f64;
        }
    }
    let mut cc_buf = vec![0u8; CHACHA_BYTES];
    for i in 0..CHACHA_BYTES { cc_buf[i] = ((i * 37 + 11) & 0xFF) as u8; }

    let mut total = 0u64;
    let mut run = |name: &str, f: &mut dyn FnMut() -> u64| {
        let t0 = Instant::now();
        let chk = f();
        let dt = t0.elapsed().as_nanos() as u64;
        total += dt;
        println!("WORKLOAD={name} NS={dt} CHK={chk}");
    };
    run("LOG", &mut || scan_logs(&log_buf, 0));
    run("JSON", &mut || scan_json(&json_buf, 0));
    run("HASH", &mut || fnv1a64(&log_buf, 0));
    run("BSEARCH", &mut || query_timestamps(&ts, &queries, 0));
    run("PROTO", &mut || bench_proto_wire(&mut wire, PROTO_COUNT));
    run("SORT", &mut || bench_radix_sort(&mut sort_a, &mut sort_b));
    run("MATMUL", &mut || bench_matmul(&mat_a, &mat_b, &mut mat_c, MAT_N, MAT_REPS));
    run("CHACHA", &mut || bench_chacha20(&mut cc_buf));
    println!("TOTAL_NS={total}");
}
