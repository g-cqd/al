// Cross-target Rust reference 7-workload benchmark suite (shared WASM32 SIMD128 & x86_64).
// Bit-for-bit identical deterministic checksums with `suite_wasm.al` and `suite_x64.al`.
#![allow(clippy::needless_range_loop)]

#[cfg(target_arch = "wasm32")]
use std::arch::wasm32::*;

fn fill_json_4k(buf: &mut [u8; 4096]) {
    let row = b"{\"id\":1029384,\"name\":\"svc-alpha\",\"ok\":true,\"val\":3.14,\"tags\":[\"a\",\"b\"]},";
    buf[0] = b'[';
    let mut p = 1usize;
    for _ in 0..64 {
        if p + row.len() + 2 > 4096 { break; }
        buf[p..p + row.len()].copy_from_slice(row);
        p += row.len();
    }
    buf[p - 1] = b']';
    while p < 4096 { buf[p] = b' '; p += 1; }
}

fn fill_utf8_4k(buf: &mut [u8; 4096]) {
    const PAT: [u8; 16] = [
        0x61, 0x6C, 0x2D, 0x63, 0x61, 0x66, 0xC3, 0xA9,
        0x2D, 0xE2, 0x82, 0xAC, 0xF0, 0x9F, 0x9A, 0x80,
    ];
    for b in 0..256 { buf[b * 16..b * 16 + 16].copy_from_slice(&PAT); }
}

fn scan_json_4k(buf: &[u8; 4096], salt: u64) -> u64 {
    let (mut structs, mut quotes, mut hash) = (0u64, 0u64, salt);
    let (mut in_s, mut esc) = (false, false);
    for (p, &b) in buf.iter().enumerate() {
        if in_s {
            if esc { esc = false; }
            else if b == b'\\' { esc = true; }
            else if b == b'"' { in_s = false; quotes = quotes.wrapping_add(1); }
        } else if b == b'"' {
            in_s = true;
        } else if matches!(b, b'{' | b'}' | b'[' | b']' | b':' | b',') {
            structs = structs.wrapping_add(1);
            hash = hash.wrapping_mul(31).wrapping_add(b as u64).wrapping_add(p as u64);
        }
    }
    (structs << 32) ^ (quotes << 16) ^ (hash & 0xFFFF)
}

#[no_mangle]
pub extern "C" fn benchJsonSimd(iters: i32) -> u64 {
    let mut buf = [0u8; 4096];
    fill_json_4k(&mut buf);
    let mut acc = 0u64;
    let n = if iters > 0 { iters as usize } else { 1 };
    for i in 0..n { acc ^= scan_json_4k(&buf, i as u64); }
    acc
}

#[inline(always)]
fn qr(x: &mut [u32; 16], a: usize, b: usize, c: usize, d: usize) {
    x[a] = x[a].wrapping_add(x[b]); x[d] = (x[d] ^ x[a]).rotate_left(16);
    x[c] = x[c].wrapping_add(x[d]); x[b] = (x[b] ^ x[c]).rotate_left(12);
    x[a] = x[a].wrapping_add(x[b]); x[d] = (x[d] ^ x[a]).rotate_left(8);
    x[c] = x[c].wrapping_add(x[d]); x[b] = (x[b] ^ x[c]).rotate_left(7);
}

fn chacha20_xor(key: &[u8; 32], mut ctr: u32, nonce: &[u8; 12], input: &[u8; 16384], out: &mut [u8; 16384]) {
    let mut init = [0u32; 16];
    init[0] = 0x61707865; init[1] = 0x3320646E; init[2] = 0x79622D32; init[3] = 0x6B206574;
    for i in 0..8 { init[4 + i] = u32::from_le_bytes(key[i*4..i*4+4].try_into().unwrap()); }
    init[13] = u32::from_le_bytes(nonce[0..4].try_into().unwrap());
    init[14] = u32::from_le_bytes(nonce[4..8].try_into().unwrap());
    init[15] = u32::from_le_bytes(nonce[8..12].try_into().unwrap());
    for off in (0..16384).step_by(64) {
        let mut x = init;
        x[12] = ctr;
        init[12] = ctr;
        ctr = ctr.wrapping_add(1);
        for _ in 0..10 {
            qr(&mut x, 0,4,8,12); qr(&mut x, 1,5,9,13); qr(&mut x, 2,6,10,14); qr(&mut x, 3,7,11,15);
            qr(&mut x, 0,5,10,15); qr(&mut x, 1,6,11,12); qr(&mut x, 2,7,8,13); qr(&mut x, 3,4,9,14);
        }
        for i in 0..16 {
            let ks = x[i].wrapping_add(init[i]);
            let inw = u32::from_le_bytes(input[off+i*4..off+i*4+4].try_into().unwrap());
            out[off+i*4..off+i*4+4].copy_from_slice(&(inw ^ ks).to_le_bytes());
        }
    }
}

#[no_mangle]
pub extern "C" fn benchChaCha20(iters: i32) -> u64 {
    let mut key = [0u8; 32];
    let mut nonce = [0u8; 12];
    let mut pt = [0u8; 16384];
    let mut ct = [0u8; 16384];
    for i in 0..32 { key[i] = i as u8; }
    for i in 0..12 { nonce[i] = (i + 1) as u8; }
    for i in 0..16384 { pt[i] = ((i.wrapping_mul(13).wrapping_add(7)) & 0xFF) as u8; }
    let mut acc = 0u64;
    let n = if iters > 0 { iters as usize } else { 1 };
    for i in 0..n {
        chacha20_xor(&key, (i as u32).wrapping_add(1), &nonce, &pt, &mut ct);
        acc = acc.wrapping_add(ct[0] as u64).wrapping_add((ct[8191] as u64) << 8).wrapping_add((ct[16383] as u64) << 16);
    }
    acc
}

const SHA512_K: [u64; 80] = [
    0x428a2f98d728ae22,0x7137449123ef65cd,0xb5c0fbcfec4d3b2f,0xe9b5dba58189dbbc,
    0x3956c25bf348b538,0x59f111f1b605d019,0x923f82a4af194f9b,0xab1c5ed5da6d8118,
    0xd807aa98a3030242,0x12835b0145706fbe,0x243185be4ee4b28c,0x550c7dc3d5ffb4e2,
    0x72be5d74f27b896f,0x80deb1fe3b1696b1,0x9bdc06a725c71235,0xc19bf174cf692694,
    0xe49b69c19ef14ad2,0xefbe4786384f25e3,0x0fc19dc68b8cd5b5,0x240ca1cc77ac9c65,
    0x2de92c6f592b0275,0x4a7484aa6ea6e483,0x5cb0a9dcbd41fbd4,0x76f988da831153b5,
    0x983e5152ee66dfab,0xa831c66d2db43210,0xb00327c898fb213f,0xbf597fc7beef0ee4,
    0xc6e00bf33da88fc2,0xd5a79147930aa725,0x06ca6351e003826f,0x142929670a0e6e70,
    0x27b70a8546d22ffc,0x2e1b21385c26c926,0x4d2c6dfc5ac42aed,0x53380d139d95b3df,
    0x650a73548baf63de,0x766a0abb3c77b2a8,0x81c2c92e47edaee6,0x92722c851482353b,
    0xa2bfe8a14cf10364,0xa81a664bbc423001,0xc24b8b70d0f89791,0xc76c51a30654be30,
    0xd192e819d6ef5218,0xd69906245565a910,0xf40e35855771202a,0x106aa07032bbd1b8,
    0x19a4c116b8d2d0c8,0x1e376c085141ab53,0x2748774cdf8eeb99,0x34b0bcb5e19b48a8,
    0x391c0cb3c5c95a63,0x4ed8aa4ae3418acb,0x5b9cca4f7763e373,0x682e6ff3d6b2b8a3,
    0x748f82ee5defb2fc,0x78a5636f43172f60,0x84c87814a1f0ab72,0x8cc702081a6439ec,
    0x90befffa23631e28,0xa4506cebde82bde9,0xbef9a3f7b2c67915,0xc67178f2e372532b,
    0xca273eceea26619c,0xd186b8c721c0c207,0xeada7dd6cde0eb1e,0xf57d4f7fee6ed178,
    0x06f067aa72176fba,0x0a637dc5a2c898a6,0x113f9804bef90dae,0x1b710b35131c471b,
    0x28db77f523047d84,0x32caab7b40c72493,0x3c9ebe0a15c9bebc,0x431d67c49c100d4c,
    0x4cc5d4becb3e42b6,0x597f299cfc657e2a,0x5fcb6fab3ad6faec,0x6c44198c4a475817,
];

fn sha512_compress(h: &mut [u64; 8], blk: &[u8]) {
    let mut w = [0u64; 80];
    for i in 0..16 { w[i] = u64::from_be_bytes(blk[i*8..i*8+8].try_into().unwrap()); }
    for i in 16..80 {
        let s0 = w[i-15].rotate_right(1) ^ w[i-15].rotate_right(8) ^ (w[i-15] >> 7);
        let s1 = w[i-2].rotate_right(19) ^ w[i-2].rotate_right(61) ^ (w[i-2] >> 6);
        w[i] = w[i-16].wrapping_add(s0).wrapping_add(w[i-7]).wrapping_add(s1);
    }
    let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut hh] = *h;
    for i in 0..80 {
        let s1 = e.rotate_right(14) ^ e.rotate_right(18) ^ e.rotate_right(41);
        let ch = (e & f) ^ ((!e) & g);
        let t1 = hh.wrapping_add(s1).wrapping_add(ch).wrapping_add(SHA512_K[i]).wrapping_add(w[i]);
        let s0 = a.rotate_right(28) ^ a.rotate_right(34) ^ a.rotate_right(39);
        let maj = (a & b) ^ (a & c) ^ (b & c);
        let t2 = s0.wrapping_add(maj);
        hh=g; g=f; f=e; e=d.wrapping_add(t1); d=c; c=b; b=a; a=t1.wrapping_add(t2);
    }
    h[0]=h[0].wrapping_add(a); h[1]=h[1].wrapping_add(b); h[2]=h[2].wrapping_add(c); h[3]=h[3].wrapping_add(d);
    h[4]=h[4].wrapping_add(e); h[5]=h[5].wrapping_add(f); h[6]=h[6].wrapping_add(g); h[7]=h[7].wrapping_add(hh);
}

fn sha512_hash(msg: &[u8; 16384], out: &mut [u8; 64]) {
    let mut h: [u64; 8] = [
        0x6a09e667f3bcc908,0xbb67ae8584caa73b,0x3c6ef372fe94f82b,0xa54ff53a5f1d36f1,
        0x510e527fade682d1,0x9b05688c2b3e6c1f,0x1f83d9abfb41bd6b,0x5be0cd19137e2179,
    ];
    for off in (0..16384).step_by(128) { sha512_compress(&mut h, &msg[off..off+128]); }
    let mut pad = [0u8; 128];
    pad[0] = 0x80;
    pad[120..128].copy_from_slice(&(16384u64 * 8).to_be_bytes());
    sha512_compress(&mut h, &pad);
    for i in 0..8 { out[i*8..i*8+8].copy_from_slice(&h[i].to_be_bytes()); }
}

#[no_mangle]
pub extern "C" fn benchSha512(iters: i32) -> u64 {
    let mut msg = [0u8; 16384];
    let mut dig = [0u8; 64];
    for i in 0..16384 { msg[i] = ((i.wrapping_mul(31).wrapping_add(5)) & 0xFF) as u8; }
    let mut acc = 0u64;
    let n = if iters > 0 { iters as usize } else { 1 };
    for i in 0..n {
        msg[0] = (i & 0xFF) as u8;
        sha512_hash(&msg, &mut dig);
        acc ^= (dig[0] as u64) | ((dig[1] as u64) << 8) | ((dig[2] as u64) << 16) | ((dig[63] as u64) << 24);
    }
    acc
}

#[no_mangle]
pub extern "C" fn benchUtf8(iters: i32) -> u64 {
    let mut buf = [0u8; 4096];
    fill_utf8_4k(&mut buf);
    let mut acc = 0u64;
    let n = if iters > 0 { iters as usize } else { 1 };
    for i in 0..n {
        buf[0] = 0x61 + (i & 15) as u8;
        acc += if core::str::from_utf8(&buf).is_ok() { 1 } else { 0 };
    }
    acc
}

#[cfg(target_arch = "wasm32")]
fn dot_f32_1024(a: &[f32; 1024], b: &[f32; 1024]) -> f32 {
    unsafe {
        let mut v0 = f32x4_splat(0.0);
        let mut v1 = f32x4_splat(0.0);
        let mut i = 0usize;
        while i < 1024 {
            v0 = f32x4_add(v0, f32x4_mul(v128_load(a.as_ptr().add(i) as *const v128), v128_load(b.as_ptr().add(i) as *const v128)));
            v1 = f32x4_add(v1, f32x4_mul(v128_load(a.as_ptr().add(i + 4) as *const v128), v128_load(b.as_ptr().add(i + 4) as *const v128)));
            i += 8;
        }
        let s = f32x4_add(v0, v1);
        f32x4_extract_lane::<0>(s) + f32x4_extract_lane::<1>(s) + f32x4_extract_lane::<2>(s) + f32x4_extract_lane::<3>(s)
    }
}

#[cfg(not(target_arch = "wasm32"))]
fn dot_f32_1024(a: &[f32; 1024], b: &[f32; 1024]) -> f32 {
    let (mut s0, mut s1, mut s2, mut s3) = (0.0f32, 0.0f32, 0.0f32, 0.0f32);
    for i in (0..1024).step_by(4) {
        s0 += a[i] * b[i]; s1 += a[i+1] * b[i+1]; s2 += a[i+2] * b[i+2]; s3 += a[i+3] * b[i+3];
    }
    (s0 + s1) + (s2 + s3)
}

#[no_mangle]
pub extern "C" fn benchDotF32(iters: i32) -> u64 {
    let mut a = [0.0f32; 1024];
    let mut b = [0.0f32; 1024];
    for i in 0..1024 {
        a[i] = ((i & 15) + 1) as f32 * 0.25;
        b[i] = (((i * 3) & 15) + 1) as f32 * 0.125;
    }
    let mut sum = 0.0f32;
    let n = if iters > 0 { iters as usize } else { 1 };
    for i in 0..n {
        a[0] = ((i & 7) + 1) as f32 * 0.25;
        sum += dot_f32_1024(&a, &b);
    }
    (sum * 16.0 + 0.5) as u64
}

#[inline(always)]
fn bsearch4096(arr: &[u32; 4096], target: u32) -> usize {
    let (mut base, mut half) = (0usize, 2048usize);
    for _ in 0..12 {
        let mid = base + half;
        if arr[mid] <= target { base = mid; }
        half >>= 1;
    }
    base
}

#[no_mangle]
pub extern "C" fn benchBsearch(iters: i32) -> u64 {
    let mut arr = [0u32; 4096];
    for i in 0..4096 { arr[i] = (i as u32).wrapping_mul(3); }
    let mut acc = 0u64;
    let mut x = 0x1234_5678u32;
    let n = if iters > 0 { iters as usize } else { 1 };
    for _ in 0..n {
        for _ in 0..100_000 {
            x ^= x << 13; x ^= x >> 17; x ^= x << 5;
            acc = acc.wrapping_add(bsearch4096(&arr, x % 12_288) as u64);
        }
    }
    acc
}

#[no_mangle]
pub extern "C" fn benchSumCompute(iters: i32) -> u64 {
    let mut acc = 0x9E37_79B9_7F4A_7C15u64;
    let n = if iters > 0 { iters as usize } else { 1 };
    for i in 0..n {
        let mut s = acc ^ (i as u64);
        for k in 0..100_000u64 {
            s = (s.wrapping_add(k.wrapping_mul(0xBF58_476D_1CE4_E5B9))) ^ (s >> 27);
            s = s.wrapping_mul(0x94D0_49BB_1331_11EB);
        }
        acc ^= s;
    }
    acc
}

#[cfg(not(target_arch = "wasm32"))]
fn main() {
    use std::time::Instant;
    let cases: [(&str, extern "C" fn(i32) -> u64, i32); 7] = [
        ("JSON_SIMD", benchJsonSimd, 5000),
        ("CHACHA20", benchChaCha20, 1000),
        ("SHA512", benchSha512, 500),
        ("UTF8", benchUtf8, 5000),
        ("DOT_F32", benchDotF32, 50000),
        ("BSEARCH", benchBsearch, 10),
        ("SUM_COMPUTE", benchSumCompute, 50),
    ];
    for (name, f, it) in cases {
        let t0 = Instant::now();
        let c = f(it);
        let ns = t0.elapsed().as_nanos();
        println!("{} {} {}", name, ns, c);
    }
}

#[cfg(target_arch = "wasm32")]
fn main() {}
