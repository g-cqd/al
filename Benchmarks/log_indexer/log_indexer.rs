use std::time::Instant;

#[inline(never)]
fn count_newlines_rs(buf: &[u8]) -> usize {
    buf.iter().filter(|&&b| b == b'\n').count()
}

fn main() {
    let n: usize = 64 * 1024 * 1024;
    let mut buf = vec![0u8; n];
    for i in 0..n {
        buf[i] = if i % 64 == 63 { b'\n' } else { b'a' + (i % 26) as u8 };
    }
    let mut lines = count_newlines_rs(&buf);
    let mut samples = Vec::with_capacity(7);
    for _ in 0..7 {
        let t0 = Instant::now();
        lines = std::hint::black_box(count_newlines_rs(std::hint::black_box(&buf)));
        samples.push(t0.elapsed().as_nanos() as u64);
    }
    samples.sort_unstable();
    let ns = samples[3] as f64;
    println!("Rust  : lines={}  median={:.3} ms  throughput={:.2} GB/s", lines, ns / 1e6, (n as f64) / ns);
}
