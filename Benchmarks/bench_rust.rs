use std::hint::black_box;
use std::time::Instant;

#[inline(never)]
fn rust_clamp(v: i32, lo: i32, hi: i32) -> i32 {
    v.clamp(lo, hi)
}

#[inline(never)]
fn rust_midpoint(lo: usize, hi: usize) -> usize {
    lo + ((hi - lo) >> 1)
}

#[inline(never)]
fn rust_find_byte_iter(buf: &[u8], needle: u8) -> usize {
    buf.iter().position(|&b| b == needle).unwrap_or(buf.len())
}

#[inline(never)]
fn rust_ct_eq_scalar(a: &[u8], b: &[u8]) -> u32 {
    let mut diff: u8 = 0;
    for (&x, &y) in a.iter().zip(b.iter()) {
        diff |= black_box(x ^ y);
    }
    u32::from(black_box(diff) == 0)
}

#[cfg(target_arch = "aarch64")]
#[inline(never)]
fn rust_ct_eq_neon(a: &[u8], b: &[u8]) -> u32 {
    use std::arch::aarch64::*;
    unsafe {
        let mut acc = vdupq_n_u8(0);
        let mut i = 0usize;
        while i + 16 <= a.len() {
            let va = vld1q_u8(a.as_ptr().add(i));
            let vb = vld1q_u8(b.as_ptr().add(i));
            acc = vorrq_u8(acc, veorq_u8(va, vb));
            i += 16;
        }
        let mut diff = vmaxvq_u8(acc);
        while i < a.len() {
            diff |= a[i] ^ b[i];
            i += 1;
        }
        u32::from(black_box(diff) == 0)
    }
}

fn median7(mut v: [f64; 7]) -> f64 {
    v.sort_by(|a, b| a.total_cmp(b));
    v[3]
}

fn main() {
    const BUF_SZ: usize = 16 * 1024 * 1024;
    const ITERS: usize = 32;
    let mut buf_a = vec![b'a'; BUF_SZ];
    let mut buf_b = vec![b'a'; BUF_SZ];
    buf_a[BUF_SZ - 1] = b'!';
    buf_b[BUF_SZ - 1] = b'!';

    let total_gb = (BUF_SZ * ITERS) as f64 / 1e9;
    let mut times = [0.0f64; 7];
    let mut sink = 0usize;

    for t in &mut times {
        let t0 = Instant::now();
        for _ in 0..ITERS {
            sink = sink.wrapping_add(rust_find_byte_iter(black_box(&buf_a), b'!'));
        }
        *t = t0.elapsed().as_secs_f64();
    }
    println!("rust_iter_find_byte_gbs={:.2}", total_gb / median7(times));

    #[cfg(target_arch = "aarch64")]
    {
        for t in &mut times {
            let t0 = Instant::now();
            for _ in 0..ITERS {
                sink = sink.wrapping_add(rust_ct_eq_neon(black_box(&buf_a), black_box(&buf_b)) as usize);
            }
            *t = t0.elapsed().as_secs_f64();
        }
        println!("rust_neon_ct_eq_gbs={:.2}", total_gb / median7(times));
    }

    for t in &mut times {
        let t0 = Instant::now();
        for _ in 0..ITERS {
            sink = sink.wrapping_add(rust_ct_eq_scalar(black_box(&buf_a), black_box(&buf_b)) as usize);
        }
        *t = t0.elapsed().as_secs_f64();
    }
    println!("rust_scalar_ct_eq_gbs={:.2}", total_gb / median7(times));

    const NOPS: usize = 20_000_000;
    for t in &mut times {
        let t0 = Instant::now();
        let mut acc = 0usize;
        for i in 0..NOPS {
            acc = acc.wrapping_add(rust_clamp((i & 255) as i32, 10, 200) as usize);
            acc = acc.wrapping_add(rust_midpoint(i, i + 1000));
        }
        sink = sink.wrapping_add(acc);
        *t = t0.elapsed().as_secs_f64();
    }
    println!("rust_o3_clamp_mid_mops={:.1}", ((NOPS * 2) as f64 / 1e6) / median7(times));
    black_box(sink);
}
