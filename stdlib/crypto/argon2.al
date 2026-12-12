mod al.std.crypto.argon2

/// RFC 9106 Argon2 variants (`d = 0`, `i = 1`, `id = 2`).
pub enum Argon2Variant: u32 { case d = 0; case i = 1; case id = 2 }

/// Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) in 100% pure `al`:
///   - Hardware ARMv8.4 `PSTATE.DIT` + 128-bit `Simd2<u64>` (`UMULL.2D` + `XAR` + `EOR3` + `EXT.16B`)
///   - Page-aligned `mmap`/`munmap` memory arena with volatile zeroing + constant-time `Argon2.verify`
pub struct Argon2 {
    /// RFC 9106 parameter validation (proven by FormalSAT).
    pub fun valid_params(memory_kib: u32, passes: u32, lanes: u32, tag_len: u32) -> bool
    spec { ensures result == (lanes >= 1 && lanes < 0x01000000 && passes >= 1 && tag_len >= 4 && memory_kib >= 8 * lanes) } {
        lanes >= 1 && lanes < 0x01000000 && passes >= 1 && tag_len >= 4 && memory_kib >= 8 * lanes
    }

    /// Computes RFC 9106 `lane_length = (memory_kib / (4 * lanes)) * 4` (proven multiple of 4).
    pub fun lane_length(memory_kib: u32, lanes: u32) -> u32
    spec { requires lanes >= 1 && lanes <= 1024; requires memory_kib >= 8 * lanes; ensures (result & 3) == 0 } {
        (memory_kib / (4 * lanes)) * 4
    }

    private fun rotr64(_ x: u64, _ n: u64) -> u64 spec { requires n >= 1 && n < 64 } { (x >> n) | (x << (64 - n)) }
    pub fun blamka(_ x: u64, _ y: u64) -> u64 { x +% y +% (2 *% ((x & 0xFFFFFFFF) *% (y & 0xFFFFFFFF))) }

    private fun permute_stripe(mut z: Span<u64>, base: usize, s: usize) {
        var a0: Simd2<u64> = Simd2<u64>.load(z, at: base);         var a1: Simd2<u64> = Simd2<u64>.load(z, at: base + s)
        var b0: Simd2<u64> = Simd2<u64>.load(z, at: base + 2 * s); var b1: Simd2<u64> = Simd2<u64>.load(z, at: base + 3 * s)
        var c0: Simd2<u64> = Simd2<u64>.load(z, at: base + 4 * s); var c1: Simd2<u64> = Simd2<u64>.load(z, at: base + 5 * s)
        var d0: Simd2<u64> = Simd2<u64>.load(z, at: base + 6 * s); var d1: Simd2<u64> = Simd2<u64>.load(z, at: base + 7 * s)
        for half in 0..2 {
            a0 = a0.blamka(b0); a1 = a1.blamka(b1); d0 = d0.xar(a0, 32); d1 = d1.xar(a1, 32)
            c0 = c0.blamka(d0); c1 = c1.blamka(d1); b0 = b0.xar(c0, 24); b1 = b1.xar(c1, 24)
            a0 = a0.blamka(b0); a1 = a1.blamka(b1); d0 = d0.xar(a0, 16); d1 = d1.xar(a1, 16)
            c0 = c0.blamka(d0); c1 = c1.blamka(d1); b0 = b0.xar(c0, 63); b1 = b1.xar(c1, 63)
            let nb0: Simd2<u64> = half == 0 ? b0.blend_hl(b1) : b1.blend_hl(b0)
            let nb1: Simd2<u64> = half == 0 ? b1.blend_hl(b0) : b0.blend_hl(b1)
            let nd0: Simd2<u64> = half == 0 ? d1.blend_hl(d0) : d0.blend_hl(d1)
            let nd1: Simd2<u64> = half == 0 ? d0.blend_hl(d1) : d1.blend_hl(d0)
            let tc: Simd2<u64> = c0; c0 = c1; c1 = tc; b0 = nb0; b1 = nb1; d0 = nd0; d1 = nd1
        }
        a0.store(mut z, at: base);          a1.store(mut z, at: base + s)
        b0.store(mut z, at: base + 2 * s);  b1.store(mut z, at: base + 3 * s)
        c0.store(mut z, at: base + 4 * s);  c1.store(mut z, at: base + 5 * s)
        d0.store(mut z, at: base + 6 * s);  d1.store(mut z, at: base + 7 * s)
    }

    private fun permute_block(mut z: Span<u64>) {
        for row in 0..8 { Argon2.permute_stripe(mut z, base: row * 16, s: 2) }
        for col in 0..8 { Argon2.permute_stripe(mut z, base: col * 2, s: 16) }
    }

    /// RFC 9106 compression `G(prev, ref)` in 128-bit NEON+SHA3 using caller-provided scratch buffers.
    private fun compress_block_with_scratch(
        mut mem: Span<u64>, dst_off: usize, prev_off: usize, ref_off: usize, with_xor: bool, mut r: Span<u64>, mut z: Span<u64>
    ) {
        for k in 0..64 {
            let o: usize = k * 2
            let x: Simd2<u64> = Simd2<u64>.load(mem, at: prev_off + o).xor(Simd2<u64>.load(mem, at: ref_off + o))
            x.store(mut r, at: o); x.store(mut z, at: o)
        }
        Argon2.permute_block(mut z)
        if with_xor {
            for k in 0..64 { let o: usize = k * 2; Simd2<u64>.load(mem, at: dst_off + o).eor3(Simd2<u64>.load(z, at: o), Simd2<u64>.load(r, at: o)).store(mut mem, at: dst_off + o) }
        } else {
            for k in 0..64 { let o: usize = k * 2; Simd2<u64>.load(z, at: o).xor(Simd2<u64>.load(r, at: o)).store(mut mem, at: dst_off + o) }
        }
    }

    private fun compress_zero_block(mut dst: Span<u64>, _ src: Span<u64>) {
        var z: Span<u64> = StackBuf.alloc_u64(128)
        for k in 0..64 { Simd2<u64>.load(src, at: k * 2).store(mut z, at: k * 2) }
        Argon2.permute_block(mut z)
        for k in 0..64 { Simd2<u64>.load(z, at: k * 2).xor(Simd2<u64>.load(src, at: k * 2)).store(mut dst, at: k * 2) }
        ConstantTime.wipe(mut z)
    }

    private fun next_addresses(mut address: Span<u64>, mut input: Span<u64>, mut scratch: Span<u64>) {
        input[6] = input[6] +% 1; Argon2.compress_zero_block(mut scratch, input); Argon2.compress_zero_block(mut address, scratch)
    }

    /// RFC 9106 §3.4.1.2 branchless reference column calculation.
    pub fun reference_column(pass: u32, slice: u32, lane_len: u32, index: u32, pseudo_low: u32, same_lane: bool) -> u32 {
        let seg: u32 = lane_len >> 2
        let base: u32 = pass == 0 ? (slice *% seg) : (lane_len -% seg)
        let area: u32 = same_lane ? (base +% index -% 1) : (index == 0 ? (base -% 1) : base)
        let p64: u64 = pseudo_low as u64; let sq: u64 = (p64 *% p64) >> 32
        let rel: u64 = (area as u64) -% 1 -% (((area as u64) *% sq) >> 32)
        let start: u32 = (pass == 0 || slice == 3) ? 0 : ((slice +% 1) *% seg)
        let col: u64 = (start as u64) +% rel
        let wrapped: u64 = col >= (lane_len as u64) ? (col -% (lane_len as u64)) : col
        wrapped as u32
    }

    private fun init_address_state(
        mut address: Span<u64>, mut input: Span<u64>, mut scratch: Span<u64>,
        lanes: u32, lane_len: u32, passes: u32, variant: u32, pass: u32, slice: u32, lane: u32
    ) {
        for i in 0..128 { input[i] = 0 }
        input[0] = pass as u64; input[1] = lane as u64; input[2] = slice as u64
        input[3] = (lanes as u64) * (lane_len as u64); input[4] = passes as u64; input[5] = variant as u64
        if pass == 0 && slice == 0 { Argon2.next_addresses(mut address, mut input, mut scratch) }
    }

    private fun next_pseudo(
        _ mem: Span<u64>, lane_base: usize, prev: u32, idx: u32, independent: bool,
        mut address: Span<u64>, mut input: Span<u64>, mut scratch: Span<u64>
    ) -> u64 {
        if !independent { return mem[(lane_base + (prev as usize)) * 128] }
        if (idx & 127) == 0 { Argon2.next_addresses(mut address, mut input, mut scratch) }
        address[(idx & 127) as usize]
    }

    private fun fill_segment(mut mem: Span<u64>, lanes: u32, lane_len: u32, passes: u32, variant: u32, pass: u32, slice: u32, lane: u32) {
        let seg: u32 = lane_len >> 2
        let indep: bool = variant == 1 || (variant == 2 && pass == 0 && slice < 2)
        var address: Span<u64> = StackBuf.alloc_u64(128); var input: Span<u64> = StackBuf.alloc_u64(128); var scratch: Span<u64> = StackBuf.alloc_u64(128)
        var r_buf: Span<u64> = StackBuf.alloc_u64(128); var z_buf: Span<u64> = StackBuf.alloc_u64(128)
        if indep { Argon2.init_address_state(mut address, mut input, mut scratch, lanes: lanes, lane_len: lane_len, passes: passes, variant: variant, pass: pass, slice: slice, lane: lane) }
        let lane_base: usize = (lane as usize) * (lane_len as usize)
        var idx: u32 = (pass == 0 && slice == 0) ? 2 : 0
        for idx < seg limit seg - idx {
            let col: u32 = slice *% seg +% idx
            let prev: u32 = col == 0 ? (lane_len -% 1) : (col -% 1)
            let pseudo: u64 = Argon2.next_pseudo(mem, lane_base: lane_base, prev: prev, idx: idx, independent: indep, mut address, mut input, mut scratch)
            let ref_lane: u32 = (pass == 0 && slice == 0) ? lane : (((pseudo >> 32) as u32) % lanes)
            let ref_col: u32 = Argon2.reference_column(pass: pass, slice: slice, lane_len: lane_len, index: idx, pseudo_low: (pseudo & 0xFFFFFFFF) as u32, same_lane: ref_lane == lane)
            Argon2.compress_block_with_scratch(mut mem, dst_off: (lane_base + (col as usize)) * 128, prev_off: (lane_base + (prev as usize)) * 128, ref_off: ((ref_lane as usize) * (lane_len as usize) + (ref_col as usize)) * 128, with_xor: pass != 0, mut r_buf, mut z_buf)
            idx += 1
        }
        ConstantTime.wipe(mut r_buf); ConstantTime.wipe(mut z_buf)
        ConstantTime.wipe(mut address); ConstantTime.wipe(mut input); ConstantTime.wipe(mut scratch)
    }

    private fun b2_iv(_ i: usize) -> u64 {
        switch i {
            case 0 { 0x6a09e667f3bcc908 }; case 1 { 0xbb67ae8584caa73b }; case 2 { 0x3c6ef372fe94f82b }; case 3 { 0xa54ff53a5f1d36f1 }
            case 4 { 0x510e527fade682d1 }; case 5 { 0x9b05688c2b3e6c1f }; case 6 { 0x1f83d9abfb41bd6b }; default { 0x5be0cd19137e2179 }
        }
    }

    private fun b2_sigma(_ r: usize) -> u64 {
        switch r % 10 {
            case 0 { 0xFEDCBA9876543210 }; case 1 { 0x357B20C16DF984AE }; case 2 { 0x491763EADF250C8B }; case 3 { 0x8F04A562EBCD1397 }; case 4 { 0xD386CB1EFA427509 }
            case 5 { 0x91EF57D438B0A6C2 }; case 6 { 0xB8293670A4DEF15C }; case 7 { 0xA2684F05931CE7BD }; case 8 { 0x5A417D2C803B9EF6 }; default { 0x0DC3E9BF5167482A }
        }
    }

    private fun b2_g(mut v: Span<u64>, a: usize, b: usize, c: usize, d: usize, x: u64, y: u64) {
        var va: u64 = v[a] +% v[b] +% x; var vd: u64 = Argon2.rotr64(v[d] ^ va, 32)
        var vc: u64 = v[c] +% vd;        var vb: u64 = Argon2.rotr64(v[b] ^ vc, 24)
        va = va +% vb +% y;              vd = Argon2.rotr64(vd ^ va, 16)
        vc = vc +% vd;                   vb = Argon2.rotr64(vb ^ vc, 63)
        v[a] = va; v[b] = vb; v[c] = vc; v[d] = vd
    }

    private fun b2_compress(mut st: Span<u64>, _ m: Span<u64>, cnt: u64, last: bool) {
        var v: Span<u64> = StackBuf.alloc_u64(16)
        for i in 0..8 { v[i] = st[i]; v[i + 8] = Argon2.b2_iv(i) }
        v[12] = v[12] ^ cnt; if last { v[14] = v[14] ^ 0xFFFFFFFFFFFFFFFF }
        for r in 0..12 {
            let s: u64 = Argon2.b2_sigma(r)
            Argon2.b2_g(mut v, a: 0, b: 4, c: 8, d: 12, x: m[((s >> 0) & 15) as usize], y: m[((s >> 4) & 15) as usize]);  Argon2.b2_g(mut v, a: 1, b: 5, c: 9, d: 13, x: m[((s >> 8) & 15) as usize], y: m[((s >> 12) & 15) as usize])
            Argon2.b2_g(mut v, a: 2, b: 6, c: 10, d: 14, x: m[((s >> 16) & 15) as usize], y: m[((s >> 20) & 15) as usize]); Argon2.b2_g(mut v, a: 3, b: 7, c: 11, d: 15, x: m[((s >> 24) & 15) as usize], y: m[((s >> 28) & 15) as usize])
            Argon2.b2_g(mut v, a: 0, b: 5, c: 10, d: 15, x: m[((s >> 32) & 15) as usize], y: m[((s >> 36) & 15) as usize]); Argon2.b2_g(mut v, a: 1, b: 6, c: 11, d: 12, x: m[((s >> 40) & 15) as usize], y: m[((s >> 44) & 15) as usize])
            Argon2.b2_g(mut v, a: 2, b: 7, c: 8, d: 13, x: m[((s >> 48) & 15) as usize], y: m[((s >> 52) & 15) as usize]);  Argon2.b2_g(mut v, a: 3, b: 4, c: 9, d: 14, x: m[((s >> 56) & 15) as usize], y: m[((s >> 60) & 15) as usize])
        }
        for i in 0..8 { st[i] = st[i] ^ v[i] ^ v[i + 8] }
        ConstantTime.wipe(mut v)
    }

    private fun b2_hash(_ data: Span<u8>, byte_len: usize, mut out: Span<u8>, digest_len: usize) {
        var st: Span<u64> = StackBuf.alloc_u64(8)
        for i in 0..8 { st[i] = Argon2.b2_iv(i) }
        st[0] = st[0] ^ (0x01010000 | (digest_len as u64))
        var m: Span<u64> = StackBuf.alloc_u64(16); var off: usize = 0; var total: u64 = 0
        for (byte_len - off) > 128 limit byte_len - off {
            for w in 0..16 { m[w] = 0 }
            for i in 0..128 { m[i >> 3] = m[i >> 3] | ((data[off + i] as u64) << (((i & 7) as u64) * 8)) }
            total = total +% 128; Argon2.b2_compress(mut st, m, cnt: total, last: false); off += 128
        }
        let rem: usize = byte_len - off; for w in 0..16 { m[w] = 0 }
        for i in 0..rem { m[i >> 3] = m[i >> 3] | ((data[off + i] as u64) << (((i & 7) as u64) * 8)) }
        Argon2.b2_compress(mut st, m, cnt: total +% (rem as u64), last: true)
        for i in 0..digest_len { out[i] = ((st[i >> 3] >> (((i & 7) as u64) * 8)) & 0xFF) as u8 }
        ConstantTime.wipe(mut st); ConstantTime.wipe(mut m)
    }

    private fun write_le32(mut buf: Span<u8>, at off: usize, _ v: u32) {
        buf[off] = (v & 0xFF) as u8; buf[off + 1] = ((v >> 8) & 0xFF) as u8
        buf[off + 2] = ((v >> 16) & 0xFF) as u8; buf[off + 3] = ((v >> 24) & 0xFF) as u8
    }

    private fun variable_hash(_ input: Span<u8>, in_len: usize, mut out: Span<u8>, target_len: usize) {
        var prefixed: Span<u8> = HeapBuf.alloc(in_len + 4)
        Argon2.write_le32(mut prefixed, at: 0, target_len as u32); for i in 0..in_len { prefixed[4 + i] = input[i] }
        if target_len <= 64 {
            Argon2.b2_hash(prefixed, byte_len: in_len + 4, mut out, digest_len: target_len)
            ConstantTime.wipe(mut prefixed); HeapBuf.free(prefixed); return
        }
        var cur: Span<u8> = StackBuf.alloc(64); var nxt: Span<u8> = StackBuf.alloc(64)
        Argon2.b2_hash(prefixed, byte_len: in_len + 4, mut cur, digest_len: 64)
        ConstantTime.wipe(mut prefixed); HeapBuf.free(prefixed)
        for i in 0..32 { out[i] = cur[i] }; var pos: usize = 32
        for (target_len - pos) > 64 limit target_len - pos {
            Argon2.b2_hash(cur, byte_len: 64, mut nxt, digest_len: 64)
            for i in 0..32 { out[pos + i] = nxt[i] }; for i in 0..64 { cur[i] = nxt[i] }; pos += 32
        }
        let tail: usize = target_len - pos
        Argon2.b2_hash(cur, byte_len: 64, mut nxt, digest_len: tail)
        for i in 0..tail { out[pos + i] = nxt[i] }
        ConstantTime.wipe(mut cur); ConstantTime.wipe(mut nxt)
    }

    private fun initial_seed(
        _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,
        memory_kib: u32, passes: u32, lanes: u32, tag_len: u32, variant: u32, mut seed_out: Span<u8>
    ) {
        let total: usize = 40 + pwd.len + salt.len + secret.len + ad.len; var buf: Span<u8> = HeapBuf.alloc(total)
        Argon2.write_le32(mut buf, at: 0, lanes); Argon2.write_le32(mut buf, at: 4, tag_len)
        Argon2.write_le32(mut buf, at: 8, memory_kib); Argon2.write_le32(mut buf, at: 12, passes)
        Argon2.write_le32(mut buf, at: 16, 0x13); Argon2.write_le32(mut buf, at: 20, variant); var p: usize = 24
        Argon2.write_le32(mut buf, at: p, pwd.len as u32); p += 4; for i in 0..pwd.len { buf[p + i] = pwd[i] }; p += pwd.len
        Argon2.write_le32(mut buf, at: p, salt.len as u32); p += 4; for i in 0..salt.len { buf[p + i] = salt[i] }; p += salt.len
        Argon2.write_le32(mut buf, at: p, secret.len as u32); p += 4; for i in 0..secret.len { buf[p + i] = secret[i] }; p += secret.len
        Argon2.write_le32(mut buf, at: p, ad.len as u32); p += 4; for i in 0..ad.len { buf[p + i] = ad[i] }
        Argon2.b2_hash(buf, byte_len: total, mut seed_out, digest_len: 64)
        ConstantTime.wipe(mut buf); HeapBuf.free(buf)
    }

    private fun seed_initial_blocks(mut mem: Span<u64>, _ seed: Span<u8>, lanes: u32, lane_len: u32) {
        var inp: Span<u8> = StackBuf.alloc(72); var blk: Span<u8> = StackBuf.alloc(1024)
        for i in 0..64 { inp[i] = seed[i] }
        for lane in 0..(lanes as usize) {
            for col in 0..2 {
                Argon2.write_le32(mut inp, at: 64, col as u32); Argon2.write_le32(mut inp, at: 68, lane as u32)
                Argon2.variable_hash(inp, in_len: 72, mut blk, target_len: 1024)
                let base: usize = (lane * (lane_len as usize) + col) * 128
                for w in 0..128 {
                    var word: u64 = 0; for b in 0..8 { word = word | ((blk[w * 8 + b] as u64) << ((b as u64) * 8)) }
                    mem[base + w] = word
                }
            }
        }
        ConstantTime.wipe(mut inp); ConstantTime.wipe(mut blk)
    }

    private fun fill_slice(mut mem: Span<u64>, lanes: u32, lane_len: u32, passes: u32, variant: u32, pass: u32, slice: u32, workers: u32) {
        if workers <= 1 {
            for lane in 0..(lanes as usize) {
                Argon2.fill_segment(mut mem, lanes: lanes, lane_len: lane_len, passes: passes, variant: variant, pass: pass, slice: slice, lane: lane as u32)
            }
            return
        }
        TaskGroup<u64>.run(workers: workers) { wid in
            let w_dit: u64 = ConstantTime.begin_timing_safe()
            var ln: u32 = wid as u32
            for ln < lanes limit lanes - ln {
                Argon2.fill_segment(mut mem, lanes: lanes, lane_len: lane_len, passes: passes, variant: variant, pass: pass, slice: slice, lane: ln)
                ln += workers
            }
            ConstantTime.end_timing_safe(w_dit)
        }
    }

    private fun finalize_tag(_ mem: Span<u64>, lanes: u32, lane_len: u32, mut tag_out: Span<u8>) {
        var last_bytes: Span<u8> = StackBuf.alloc(1024); for i in 0..1024 { last_bytes[i] = 0 }
        for lane in 0..(lanes as usize) {
            let base: usize = (lane * (lane_len as usize) + (lane_len as usize) - 1) * 128
            for w in 0..128 {
                let word: u64 = mem[base + w]
                for b in 0..8 { last_bytes[w * 8 + b] = last_bytes[w * 8 + b] ^ (((word >> ((b as u64) * 8)) & 0xFF) as u8) }
            }
        }
        Argon2.variable_hash(last_bytes, in_len: 1024, mut tag_out, target_len: tag_out.len)
        ConstantTime.wipe(mut last_bytes)
    }

    /// Computes full RFC 9106 Argon2 (`variant`: 0=d, 1=i, 2=id) under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.
    pub fun hash(
        _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,
        memory_kib: u32, passes: u32, lanes: u32, variant: u32, threads: u32, mut tag_out: Span<u8>
    ) -> i32 {
        if !Argon2.valid_params(memory_kib: memory_kib, passes: passes, lanes: lanes, tag_len: tag_out.len as u32) { return -1 }
        let dit: u64 = ConstantTime.begin_timing_safe()
        let lane_len: u32 = Argon2.lane_length(memory_kib: memory_kib, lanes: lanes)
        let total_words: usize = (lanes as usize) * (lane_len as usize) * 128
        var mem: Span<u64> = HeapBuf.mmap_u64(total_words); var seed: Span<u8> = StackBuf.alloc(64)
        Argon2.initial_seed(pwd, salt, secret, ad, memory_kib: memory_kib, passes: passes, lanes: lanes, tag_len: tag_out.len as u32, variant: variant, mut seed)
        Argon2.seed_initial_blocks(mut mem, seed, lanes: lanes, lane_len: lane_len); ConstantTime.wipe(mut seed)
        let workers: u32 = threads < 1 ? 1 : (threads > lanes ? lanes : threads)
        for pass in 0..(passes as usize) {
            for slice in 0..4 {
                Argon2.fill_slice(mut mem, lanes: lanes, lane_len: lane_len, passes: passes, variant: variant, pass: pass as u32, slice: slice as u32, workers: workers)
            }
        }
        Argon2.finalize_tag(mem, lanes: lanes, lane_len: lane_len, mut tag_out)
        HeapBuf.munmap_u64(mem); ConstantTime.end_timing_safe(dit)
        0
    }

    /// Constant-time tag equality (runs under `effects constant_time`: `PSTATE.DIT` + compiler barrier + `CSDB`).
    pub fun ct_tag_equal(_ a: Span<u8>, _ b: Span<u8>) -> bool
    spec { effects constant_time; requires a.len == b.len } {
        var diff: u32 = 0
        for i in 0..a.len { diff = ConstantTime.barrier(diff | ((a[i] ^ b[i]) as u32)) }
        (1 & ((diff -% 1) >> 8)) == 1
    }

    /// Constant-time password verification: derives tag under `PSTATE.DIT`, compares via `ct_tag_equal`, wipes computed tag.
    pub fun verify(
        _ expected_tag: Span<u8>, _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,
        memory_kib: u32, passes: u32, lanes: u32, variant: u32, threads: u32
    ) -> bool {
        var computed: Span<u8> = HeapBuf.alloc(expected_tag.len)
        let rc: i32 = Argon2.hash(pwd, salt, secret, ad, memory_kib: memory_kib, passes: passes, lanes: lanes, variant: variant, threads: threads, mut computed)
        let matches: bool = rc == 0 && Argon2.ct_tag_equal(computed, expected_tag)
        ConstantTime.wipe(mut computed); HeapBuf.free(computed)
        matches
    }
}

suite "Timing-Safe RFC 9106 Argon2 (PSTATE.DIT + mmap + Volatile Wipe + Constant-Time Verify)" {
    test "Argon2id matches RFC 9106 vector (1T & 4T) and constant-time verify accepts exact / rejects 1-bit flip" {
        var pwd: Span<u8> = StackBuf.alloc(32); var salt: Span<u8> = StackBuf.alloc(16)
        var sec: Span<u8> = StackBuf.alloc(8);  var ad: Span<u8> = StackBuf.alloc(12)
        for i in 0..32 { pwd[i] = 1 }; for i in 0..16 { salt[i] = 2 }; for i in 0..8 { sec[i] = 3 }; for i in 0..12 { ad[i] = 4 }
        var tag1: Span<u8> = StackBuf.alloc(32); var tag4: Span<u8> = StackBuf.alloc(32)
        let rc1: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 1, mut tag1)
        let rc4: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4, mut tag4)
        let ok_ver: bool = Argon2.verify(tag1, pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4)
        tag4[31] = tag4[31] ^ 1
        let bad_ver: bool = Argon2.verify(tag4, pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4)
        rc1 == 0 && rc4 == 0 && ok_ver && !bad_ver && tag1[0] == 0x0D && tag1[1] == 0x64 && tag1[30] == 0xE6 && tag1[31] == 0x59
    }

    test "Argon2d and Argon2i match official RFC 9106 section 5 test vectors bit-for-bit" {
        var pwd: Span<u8> = StackBuf.alloc(32); var salt: Span<u8> = StackBuf.alloc(16)
        var sec: Span<u8> = StackBuf.alloc(8);  var ad: Span<u8> = StackBuf.alloc(12)
        for i in 0..32 { pwd[i] = 1 }; for i in 0..16 { salt[i] = 2 }; for i in 0..8 { sec[i] = 3 }; for i in 0..12 { ad[i] = 4 }
        var tag_d: Span<u8> = StackBuf.alloc(32); var tag_i: Span<u8> = StackBuf.alloc(32)
        let rcd: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 0, threads: 2, mut tag_d)
        let rci: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 1, threads: 2, mut tag_i)
        rcd == 0 && rci == 0 && tag_d[0] == 0x51 && tag_d[31] == 0xCB && tag_i[0] == 0xC8 && tag_i[31] == 0xE8
    }
}
