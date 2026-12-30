/// BLAKE3 scalar, 4-chunk & 8-chunk interleaved `Simd4<u32>` SOA compression kernels (`proven`, zero heap).
///
/// 8-chunk (`2 × Simd4<u32>` lock-step interleaved) NEON engine breaks Apple M2's 448-cycle single-stream
/// latency wall to saturate all 4 NEON ALU pipes simultaneously (`rev32.8h` for `rotr16`, `tbl.16b` for
/// `rotr8`, compile-time unrolled 7-round schedule with zero message permutation copies, and pre-sliced
/// 1024-byte chunk spans for zero inner-loop bounds checks).
proven mod al.std.crypto.blake3_simd

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.intrinsics.simd

/// Scalar, 4-chunk & 8-chunk interleaved `Simd4<u32>` SOA BLAKE3 compression kernels (`effects no_alloc, no_recursion`).
pub struct Blake3Core: Sendable {
    @inline(always)
    pub static fun iv(_ i: usize) -> u32
    spec { effects no_alloc, no_recursion; requires i < 8 } {
        let tbl: Span<u32> = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19]
        tbl[i]
    }

    @inline(always)
    private static fun rotr32(_ x: u32, _ n: u32) -> u32
    spec { effects no_alloc, no_recursion; requires n >= 1 && n < 32 } { (x >> n) | (x << (32 - n)) }

    @inline(always)
    private static fun gScalar(st: inout Span<u32>, a: usize, b: usize, c: usize, d: usize, mx: u32, my: u32)
    spec { effects no_alloc, no_recursion; requires a < 16 && b < 16 && c < 16 && d < 16 && st.count >= 16 } {
        var va: u32 = st[a] +% st[b] +% mx
        var vd: u32 = Blake3Core.rotr32(st[d] ^ va, 16)
        var vc: u32 = st[c] +% vd
        var vb: u32 = Blake3Core.rotr32(st[b] ^ vc, 12)
        va = va +% vb +% my
        vd = Blake3Core.rotr32(vd ^ va, 8)
        vc = vc +% vd
        vb = Blake3Core.rotr32(vb ^ vc, 7)
        st[a] = va
        st[b] = vb
        st[c] = vc
        st[d] = vd
    }

    @inline(always)
    private static fun roundScalar(st: inout Span<u32>, _ m: Span<u32>)
    spec { effects no_alloc, no_recursion; requires st.count >= 16 && m.count >= 16 } {
        Blake3Core.gScalar(&st, a: 0, b: 4, c: 8, d: 12, mx: m[0], my: m[1])
        Blake3Core.gScalar(&st, a: 1, b: 5, c: 9, d: 13, mx: m[2], my: m[3])
        Blake3Core.gScalar(&st, a: 2, b: 6, c: 10, d: 14, mx: m[4], my: m[5])
        Blake3Core.gScalar(&st, a: 3, b: 7, c: 11, d: 15, mx: m[6], my: m[7])
        Blake3Core.gScalar(&st, a: 0, b: 5, c: 10, d: 15, mx: m[8], my: m[9])
        Blake3Core.gScalar(&st, a: 1, b: 6, c: 11, d: 12, mx: m[10], my: m[11])
        Blake3Core.gScalar(&st, a: 2, b: 7, c: 8, d: 13, mx: m[12], my: m[13])
        Blake3Core.gScalar(&st, a: 3, b: 4, c: 9, d: 14, mx: m[14], my: m[15])
    }

    @inline(always)
    private static fun permuteScalar(m: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires m.count >= 16 } {
        let p: Span<usize> = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]
        var tmp = Span<u32>(stack: 16)
        for i in 0..16 { tmp[i] = m[p[i]] }
        for i in 0..16 { m[i] = tmp[i] }
        ConstantTime.wipe(&tmp)
    }

    /// Core BLAKE3 7-round scalar compression (zero inner DIT barrier).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun compressNoDit(_ cv: Span<u32>, _ blockWords: Span<u32>, counter: u64, blockLen: u32, flags: u32, outState: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires cv.count >= 8 && blockWords.count >= 16 && outState.count >= 16 } {
        var m = Span<u32>(stack: 16)
        for i in 0..8 { outState[i] = cv[i] }
        outState[8] = 0x6A09E667
        outState[9] = 0xBB67AE85
        outState[10] = 0x3C6EF372
        outState[11] = 0xA54FF53A
        outState[12] = counter as u32
        outState[13] = (counter >> 32) as u32
        outState[14] = blockLen
        outState[15] = flags
        for i in 0..16 { m[i] = blockWords[i] }
        for r in 0..7 {
            Blake3Core.roundScalar(&outState, m)
            if r < 6 { Blake3Core.permuteScalar(&m) }
        }
        for i in 0..8 { outState[i] = outState[i] ^ outState[i +% 8]
            outState[i +% 8] = outState[i +% 8] ^ cv[i] }
        ConstantTime.wipe(&m)
    }

    /// Core BLAKE3 7-round scalar compression producing 16 output words in `outState[0..16)`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun compress(_ cv: Span<u32>, _ blockWords: Span<u32>, counter: u64, blockLen: u32, flags: u32, outState: inout Span<u32>)
    spec { effects constant_time, no_alloc, no_recursion; requires cv.count >= 8 && blockWords.count >= 16 && outState.count >= 16 } {
        Blake3Core.compressNoDit(cv, blockWords, counter: counter, blockLen: blockLen, flags: flags, &outState)
    }

    @inline(always)
    private static fun loadPaddedWords(_ src: Span<u8>, at off: usize, len n: usize, words: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires n <= 64 && off <= 1_000_000_000 && off + n <= src.count && words.count >= 16 } {
        if n == 64 {
            for i in 0..16 { words[i] = Endian.loadLE32(src, at: off +% i *% 4) }
            return
        }
        var pad = Span<u8>(stack: 64)
        for i in 0..n { pad[i] = src[off +% i] }
        for i in n..64 { pad[i] = 0 }
        for i in 0..16 { words[i] = Endian.loadLE32(pad, at: i *% 4) }
        ConstantTime.wipe(&pad)
    }

    /// Compresses a single `<= 1024`-byte chunk into its 8-word chaining value `outCv[0..8)`.
    pub static fun compressChunkCv(_ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, len chunkLen: usize, chunkCounter: u64, flags: u32, outCv: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires keyWords.count >= 8 && outCv.count >= 8 && chunkLen <= 1024 && startOff <= 1_000_000_000 && startOff + chunkLen <= data.count } {
        var cv = Span<u32>(stack: 8)
        var words = Span<u32>(stack: 16)
        var st = Span<u32>(stack: 16)
        for i in 0..8 { cv[i] = keyWords[i] }
        if chunkLen == 0 {
            for i in 0..16 { words[i] = 0 }
            Blake3Core.compressNoDit(cv, words, counter: chunkCounter, blockLen: 0, flags: flags | 3, &st)
            for i in 0..8 { outCv[i] = st[i] }
            ConstantTime.wipe(&cv)
            ConstantTime.wipe(&st)
            return
        }
        var pos: usize = 0
        var blkIdx: usize = 0
        while pos < chunkLen limit 16 invariant pos <= chunkLen {
            let rem: usize = chunkLen -% pos
            let take: usize = rem < 64 ? rem : 64
            let bf: u32 = flags | (blkIdx == 0 ? 1 : 0) | (pos +% take >= chunkLen ? 2 : 0)
            Blake3Core.loadPaddedWords(data, at: startOff +% pos, len: take, &words)
            Blake3Core.compressNoDit(cv, words, counter: chunkCounter, blockLen: take as u32, flags: bf, &st)
            for i in 0..8 { cv[i] = st[i] }
            pos +%= take
            blkIdx +%= 1
        }
        for i in 0..8 { outCv[i] = cv[i] }
        ConstantTime.wipe(&cv)
        ConstantTime.wipe(&words)
        ConstantTime.wipe(&st)
    }

    @inline(always)
    private static fun colStep1(s: inout Span<u32>, _ mb: Span<u32>, _ i0: usize, _ i1: usize, _ i2: usize, _ i3: usize)
    spec { effects no_alloc, no_recursion; requires s.count >= 64 && i0 + 4 <= mb.count && i1 + 4 <= mb.count && i2 + 4 <= mb.count && i3 + 4 <= mb.count } {
        let a0: Simd4<u32> = Simd4<u32>.load(s, at: 0).add(Simd4<u32>.load(s, at: 16)).add(Simd4<u32>.load(mb, at: i0))
        let a1: Simd4<u32> = Simd4<u32>.load(s, at: 4).add(Simd4<u32>.load(s, at: 20)).add(Simd4<u32>.load(mb, at: i1))
        let a2: Simd4<u32> = Simd4<u32>.load(s, at: 8).add(Simd4<u32>.load(s, at: 24)).add(Simd4<u32>.load(mb, at: i2))
        let a3: Simd4<u32> = Simd4<u32>.load(s, at: 12).add(Simd4<u32>.load(s, at: 28)).add(Simd4<u32>.load(mb, at: i3))
        let d0: Simd4<u32> = Simd4<u32>.load(s, at: 48).xor(a0).rotl(16)
        let d1: Simd4<u32> = Simd4<u32>.load(s, at: 52).xor(a1).rotl(16)
        let d2: Simd4<u32> = Simd4<u32>.load(s, at: 56).xor(a2).rotl(16)
        let d3: Simd4<u32> = Simd4<u32>.load(s, at: 60).xor(a3).rotl(16)
        let c0: Simd4<u32> = Simd4<u32>.load(s, at: 32).add(d0)
        let c1: Simd4<u32> = Simd4<u32>.load(s, at: 36).add(d1)
        let c2: Simd4<u32> = Simd4<u32>.load(s, at: 40).add(d2)
        let c3: Simd4<u32> = Simd4<u32>.load(s, at: 44).add(d3)
        Simd4<u32>.load(s, at: 16).xor(c0).rotl(20).store(&s, at: 16)
        Simd4<u32>.load(s, at: 20).xor(c1).rotl(20).store(&s, at: 20)
        Simd4<u32>.load(s, at: 24).xor(c2).rotl(20).store(&s, at: 24)
        Simd4<u32>.load(s, at: 28).xor(c3).rotl(20).store(&s, at: 28)
        a0.store(&s, at: 0)
        a1.store(&s, at: 4)
        a2.store(&s, at: 8)
        a3.store(&s, at: 12)
        c0.store(&s, at: 32)
        c1.store(&s, at: 36)
        c2.store(&s, at: 40)
        c3.store(&s, at: 44)
        d0.store(&s, at: 48)
        d1.store(&s, at: 52)
        d2.store(&s, at: 56)
        d3.store(&s, at: 60)
    }

    @inline(always)
    private static fun colStep2(s: inout Span<u32>, _ mb: Span<u32>, _ i0: usize, _ i1: usize, _ i2: usize, _ i3: usize)
    spec { effects no_alloc, no_recursion; requires s.count >= 64 && i0 + 4 <= mb.count && i1 + 4 <= mb.count && i2 + 4 <= mb.count && i3 + 4 <= mb.count } {
        let r8 = Simd16<u8>.make(1, 2, 3, 0, 5, 6, 7, 4, 9, 10, 11, 8, 13, 14, 15, 12)
        let a0: Simd4<u32> = Simd4<u32>.load(s, at: 0).add(Simd4<u32>.load(s, at: 16)).add(Simd4<u32>.load(mb, at: i0))
        let a1: Simd4<u32> = Simd4<u32>.load(s, at: 4).add(Simd4<u32>.load(s, at: 20)).add(Simd4<u32>.load(mb, at: i1))
        let a2: Simd4<u32> = Simd4<u32>.load(s, at: 8).add(Simd4<u32>.load(s, at: 24)).add(Simd4<u32>.load(mb, at: i2))
        let a3: Simd4<u32> = Simd4<u32>.load(s, at: 12).add(Simd4<u32>.load(s, at: 28)).add(Simd4<u32>.load(mb, at: i3))
        let d0: Simd4<u32> = Simd4<u32>.load(s, at: 48).xor(a0).asSimd16().tbl(r8).asSimd4()
        let d1: Simd4<u32> = Simd4<u32>.load(s, at: 52).xor(a1).asSimd16().tbl(r8).asSimd4()
        let d2: Simd4<u32> = Simd4<u32>.load(s, at: 56).xor(a2).asSimd16().tbl(r8).asSimd4()
        let d3: Simd4<u32> = Simd4<u32>.load(s, at: 60).xor(a3).asSimd16().tbl(r8).asSimd4()
        let c0: Simd4<u32> = Simd4<u32>.load(s, at: 32).add(d0)
        let c1: Simd4<u32> = Simd4<u32>.load(s, at: 36).add(d1)
        let c2: Simd4<u32> = Simd4<u32>.load(s, at: 40).add(d2)
        let c3: Simd4<u32> = Simd4<u32>.load(s, at: 44).add(d3)
        Simd4<u32>.load(s, at: 16).xor(c0).rotl(25).store(&s, at: 16)
        Simd4<u32>.load(s, at: 20).xor(c1).rotl(25).store(&s, at: 20)
        Simd4<u32>.load(s, at: 24).xor(c2).rotl(25).store(&s, at: 24)
        Simd4<u32>.load(s, at: 28).xor(c3).rotl(25).store(&s, at: 28)
        a0.store(&s, at: 0)
        a1.store(&s, at: 4)
        a2.store(&s, at: 8)
        a3.store(&s, at: 12)
        c0.store(&s, at: 32)
        c1.store(&s, at: 36)
        c2.store(&s, at: 40)
        c3.store(&s, at: 44)
        d0.store(&s, at: 48)
        d1.store(&s, at: 52)
        d2.store(&s, at: 56)
        d3.store(&s, at: 60)
    }

    @inline(always)
    private static fun diagStep1(s: inout Span<u32>, _ mb: Span<u32>, _ i0: usize, _ i1: usize, _ i2: usize, _ i3: usize)
    spec { effects no_alloc, no_recursion; requires s.count >= 64 && i0 + 4 <= mb.count && i1 + 4 <= mb.count && i2 + 4 <= mb.count && i3 + 4 <= mb.count } {
        let b0 = Simd4<u32>.load(s, at: 16)
        let c0 = Simd4<u32>.load(s, at: 32)
        let c1 = Simd4<u32>.load(s, at: 36)
        let d3 = Simd4<u32>.load(s, at: 60)
        Simd4<u32>.load(s, at: 20).store(&s, at: 16)
        Simd4<u32>.load(s, at: 24).store(&s, at: 20)
        Simd4<u32>.load(s, at: 28).store(&s, at: 24)
        b0.store(&s, at: 28)
        Simd4<u32>.load(s, at: 40).store(&s, at: 32)
        Simd4<u32>.load(s, at: 44).store(&s, at: 36)
        c0.store(&s, at: 40)
        c1.store(&s, at: 44)
        Simd4<u32>.load(s, at: 56).store(&s, at: 60)
        Simd4<u32>.load(s, at: 52).store(&s, at: 56)
        Simd4<u32>.load(s, at: 48).store(&s, at: 52)
        d3.store(&s, at: 48)
        Blake3Core.colStep1(&s, mb, i0, i1, i2, i3)
    }

    @inline(always)
    private static fun diagStep2(s: inout Span<u32>, _ mb: Span<u32>, _ i0: usize, _ i1: usize, _ i2: usize, _ i3: usize)
    spec { effects no_alloc, no_recursion; requires s.count >= 64 && i0 + 4 <= mb.count && i1 + 4 <= mb.count && i2 + 4 <= mb.count && i3 + 4 <= mb.count } {
        Blake3Core.colStep2(&s, mb, i0, i1, i2, i3)
        let b3 = Simd4<u32>.load(s, at: 28)
        Simd4<u32>.load(s, at: 24).store(&s, at: 28)
        Simd4<u32>.load(s, at: 20).store(&s, at: 24)
        Simd4<u32>.load(s, at: 16).store(&s, at: 20)
        b3.store(&s, at: 16)
        let c0 = Simd4<u32>.load(s, at: 32)
        let c1 = Simd4<u32>.load(s, at: 36)
        Simd4<u32>.load(s, at: 40).store(&s, at: 32)
        Simd4<u32>.load(s, at: 44).store(&s, at: 36)
        c0.store(&s, at: 40)
        c1.store(&s, at: 44)
        let d0 = Simd4<u32>.load(s, at: 48)
        Simd4<u32>.load(s, at: 52).store(&s, at: 48)
        Simd4<u32>.load(s, at: 56).store(&s, at: 52)
        Simd4<u32>.load(s, at: 60).store(&s, at: 56)
        d0.store(&s, at: 60)
    }

    @inline(always)
    private static fun run7Rounds4x(s: inout Span<u32>, _ mb: Span<u32>)
    spec { effects no_alloc, no_recursion; requires s.count >= 64 && mb.count >= 64 } {
        Blake3Core.colStep1(&s, mb, 0, 8, 16, 24)
        Blake3Core.colStep2(&s, mb, 4, 12, 20, 28)
        Blake3Core.diagStep1(&s, mb, 32, 40, 48, 56)
        Blake3Core.diagStep2(&s, mb, 36, 44, 52, 60)
        Blake3Core.colStep1(&s, mb, 8, 12, 28, 16)
        Blake3Core.colStep2(&s, mb, 24, 40, 0, 52)
        Blake3Core.diagStep1(&s, mb, 4, 48, 36, 60)
        Blake3Core.diagStep2(&s, mb, 44, 20, 56, 32)
        Blake3Core.colStep1(&s, mb, 12, 40, 52, 28)
        Blake3Core.colStep2(&s, mb, 16, 48, 8, 56)
        Blake3Core.diagStep1(&s, mb, 24, 36, 44, 32)
        Blake3Core.diagStep2(&s, mb, 20, 0, 60, 4)
        Blake3Core.colStep1(&s, mb, 40, 48, 56, 52)
        Blake3Core.colStep2(&s, mb, 28, 36, 12, 60)
        Blake3Core.diagStep1(&s, mb, 16, 44, 20, 4)
        Blake3Core.diagStep2(&s, mb, 0, 8, 32, 24)
        Blake3Core.colStep1(&s, mb, 48, 36, 60, 56)
        Blake3Core.colStep2(&s, mb, 52, 44, 40, 32)
        Blake3Core.diagStep1(&s, mb, 28, 20, 0, 24)
        Blake3Core.diagStep2(&s, mb, 8, 12, 4, 16)
        Blake3Core.colStep1(&s, mb, 36, 44, 32, 60)
        Blake3Core.colStep2(&s, mb, 56, 20, 48, 4)
        Blake3Core.diagStep1(&s, mb, 52, 0, 8, 16)
        Blake3Core.diagStep2(&s, mb, 12, 40, 24, 28)
        Blake3Core.colStep1(&s, mb, 44, 20, 4, 32)
        Blake3Core.colStep2(&s, mb, 60, 0, 36, 24)
        Blake3Core.diagStep1(&s, mb, 56, 8, 12, 28)
        Blake3Core.diagStep2(&s, mb, 40, 48, 16, 52)
    }

    @inline(always)
    private static fun runRounds8x(sa: inout Span<u32>, sb: inout Span<u32>, _ ma: Span<u32>, _ mb: Span<u32>)
    spec { effects no_alloc, no_recursion; requires sa.count >= 64 && sb.count >= 64 && ma.count >= 64 && mb.count >= 64 } {
        Blake3Core.colStep1(&sa, ma, 0, 8, 16, 24)
        Blake3Core.colStep1(&sb, mb, 0, 8, 16, 24)
        Blake3Core.colStep2(&sa, ma, 4, 12, 20, 28)
        Blake3Core.colStep2(&sb, mb, 4, 12, 20, 28)
        Blake3Core.diagStep1(&sa, ma, 32, 40, 48, 56)
        Blake3Core.diagStep1(&sb, mb, 32, 40, 48, 56)
        Blake3Core.diagStep2(&sa, ma, 36, 44, 52, 60)
        Blake3Core.diagStep2(&sb, mb, 36, 44, 52, 60)
        Blake3Core.colStep1(&sa, ma, 8, 12, 28, 16)
        Blake3Core.colStep1(&sb, mb, 8, 12, 28, 16)
        Blake3Core.colStep2(&sa, ma, 24, 40, 0, 52)
        Blake3Core.colStep2(&sb, mb, 24, 40, 0, 52)
        Blake3Core.diagStep1(&sa, ma, 4, 48, 36, 60)
        Blake3Core.diagStep1(&sb, mb, 4, 48, 36, 60)
        Blake3Core.diagStep2(&sa, ma, 44, 20, 56, 32)
        Blake3Core.diagStep2(&sb, mb, 44, 20, 56, 32)
        Blake3Core.colStep1(&sa, ma, 12, 40, 52, 28)
        Blake3Core.colStep1(&sb, mb, 12, 40, 52, 28)
        Blake3Core.colStep2(&sa, ma, 16, 48, 8, 56)
        Blake3Core.colStep2(&sb, mb, 16, 48, 8, 56)
        Blake3Core.diagStep1(&sa, ma, 24, 36, 44, 32)
        Blake3Core.diagStep1(&sb, mb, 24, 36, 44, 32)
        Blake3Core.diagStep2(&sa, ma, 20, 0, 60, 4)
        Blake3Core.diagStep2(&sb, mb, 20, 0, 60, 4)
        Blake3Core.colStep1(&sa, ma, 40, 48, 56, 52)
        Blake3Core.colStep1(&sb, mb, 40, 48, 56, 52)
        Blake3Core.colStep2(&sa, ma, 28, 36, 12, 60)
        Blake3Core.colStep2(&sb, mb, 28, 36, 12, 60)
        Blake3Core.diagStep1(&sa, ma, 16, 44, 20, 4)
        Blake3Core.diagStep1(&sb, mb, 16, 44, 20, 4)
        Blake3Core.diagStep2(&sa, ma, 0, 8, 32, 24)
        Blake3Core.diagStep2(&sb, mb, 0, 8, 32, 24)
        Blake3Core.colStep1(&sa, ma, 48, 36, 60, 56)
        Blake3Core.colStep1(&sb, mb, 48, 36, 60, 56)
        Blake3Core.colStep2(&sa, ma, 52, 44, 40, 32)
        Blake3Core.colStep2(&sb, mb, 52, 44, 40, 32)
        Blake3Core.diagStep1(&sa, ma, 28, 20, 0, 24)
        Blake3Core.diagStep1(&sb, mb, 28, 20, 0, 24)
        Blake3Core.diagStep2(&sa, ma, 8, 12, 4, 16)
        Blake3Core.diagStep2(&sb, mb, 8, 12, 4, 16)
        Blake3Core.colStep1(&sa, ma, 36, 44, 32, 60)
        Blake3Core.colStep1(&sb, mb, 36, 44, 32, 60)
        Blake3Core.colStep2(&sa, ma, 56, 20, 48, 4)
        Blake3Core.colStep2(&sb, mb, 56, 20, 48, 4)
        Blake3Core.diagStep1(&sa, ma, 52, 0, 8, 16)
        Blake3Core.diagStep1(&sb, mb, 52, 0, 8, 16)
        Blake3Core.diagStep2(&sa, ma, 12, 40, 24, 28)
        Blake3Core.diagStep2(&sb, mb, 12, 40, 24, 28)
        Blake3Core.colStep1(&sa, ma, 44, 20, 4, 32)
        Blake3Core.colStep1(&sb, mb, 44, 20, 4, 32)
        Blake3Core.colStep2(&sa, ma, 60, 0, 36, 24)
        Blake3Core.colStep2(&sb, mb, 60, 0, 36, 24)
        Blake3Core.diagStep1(&sa, ma, 56, 8, 12, 28)
        Blake3Core.diagStep1(&sb, mb, 56, 8, 12, 28)
        Blake3Core.diagStep2(&sa, ma, 40, 48, 16, 52)
        Blake3Core.diagStep2(&sb, mb, 40, 48, 16, 52)
    }

    @inline(always)
    private static fun transposeBlock4(_ data: Span<u8>, at startOff: usize, blkOff: usize, mb: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires startOff <= 1_000_000_000 && blkOff <= 960 && startOff + 4096 <= data.count && mb.count >= 64 } {
        let s0: Span<u8> = data[startOff..startOff + 1024]
        let s1: Span<u8> = data[startOff + 1024..startOff + 2048]
        let s2: Span<u8> = data[startOff + 2048..startOff + 3072]
        let s3: Span<u8> = data[startOff + 3072..startOff + 4096]
        for q in 0..4 {
            let off: usize = blkOff + q * 16
            let t0: Simd2<u64> = Simd16<u8>.load(s0, at: off).asSimd4().zipLo(Simd16<u8>.load(s1, at: off).asSimd4()).asSimd2()
            let t1: Simd2<u64> = Simd16<u8>.load(s0, at: off).asSimd4().zipHi(Simd16<u8>.load(s1, at: off).asSimd4()).asSimd2()
            let t2: Simd2<u64> = Simd16<u8>.load(s2, at: off).asSimd4().zipLo(Simd16<u8>.load(s3, at: off).asSimd4()).asSimd2()
            let t3: Simd2<u64> = Simd16<u8>.load(s2, at: off).asSimd4().zipHi(Simd16<u8>.load(s3, at: off).asSimd4()).asSimd2()
            t0.zipLo(t2).asSimd4().store(&mb, at: q * 16)
            t0.zipHi(t2).asSimd4().store(&mb, at: q * 16 + 4)
            t1.zipLo(t3).asSimd4().store(&mb, at: q * 16 + 8)
            t1.zipHi(t3).asSimd4().store(&mb, at: q * 16 + 12)
        }
    }

    @inline(always)
    private static fun storeCv4(_ h: Span<u32>, out: inout Span<u32>, outBase: usize)
    spec { effects no_alloc, no_recursion; requires h.count >= 32 && outBase <= 32 && outBase + 32 <= out.count } {
        for half in 0..2 {
            let b: usize = half * 16
            let t0: Simd2<u64> = Simd4<u32>.load(h, at: b).zipLo(Simd4<u32>.load(h, at: b + 4)).asSimd2()
            let t1: Simd2<u64> = Simd4<u32>.load(h, at: b).zipHi(Simd4<u32>.load(h, at: b + 4)).asSimd2()
            let t2: Simd2<u64> = Simd4<u32>.load(h, at: b + 8).zipLo(Simd4<u32>.load(h, at: b + 12)).asSimd2()
            let t3: Simd2<u64> = Simd4<u32>.load(h, at: b + 8).zipHi(Simd4<u32>.load(h, at: b + 12)).asSimd2()
            let ob: usize = outBase + half * 4
            t0.zipLo(t2).asSimd4().store(&out, at: ob)
            t0.zipHi(t2).asSimd4().store(&out, at: ob + 8)
            t1.zipLo(t3).asSimd4().store(&out, at: ob + 16)
            t1.zipHi(t3).asSimd4().store(&out, at: ob + 24)
        }
    }

    @inline(always)
    private static fun initBlockState(s: inout Span<u32>, _ h: Span<u32>, _ cLo: Simd4<u32>, _ cHi: Simd4<u32>, _ vFl: Simd4<u32>)
    spec { effects no_alloc, no_recursion; requires s.count >= 64 && h.count >= 32 } {
        for i in 0..8 { Simd4<u32>.load(h, at: i * 4).store(&s, at: i * 4) }
        Simd4<u32>.splat(0x6A09E667).store(&s, at: 32)
        Simd4<u32>.splat(0xBB67AE85).store(&s, at: 36)
        Simd4<u32>.splat(0x3C6EF372).store(&s, at: 40)
        Simd4<u32>.splat(0xA54FF53A).store(&s, at: 44)
        cLo.store(&s, at: 48)
        cHi.store(&s, at: 52)
        Simd4<u32>.splat(64).store(&s, at: 56)
        vFl.store(&s, at: 60)
    }

    /// 4-chunk parallel `Simd4<u32>` SOA compression of `4 × 1024 = 4096` bytes (`cvsOut[0..32)`).
    pub static fun compress4xSimd4(_ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, baseCounter: u64, flags: u32, cvsOut: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires keyWords.count >= 8 && cvsOut.count >= 32 && startOff <= 1_000_000_000 && startOff + 4096 <= data.count } {
        var h = Span<u32>(stack: 32)
        for i in 0..8 { Simd4<u32>.splat(keyWords[i]).store(&h, at: i * 4) }
        let cLo = Simd4<u32>.make(baseCounter as u32, (baseCounter +% 1) as u32, (baseCounter +% 2) as u32, (baseCounter +% 3) as u32)
        let cHi = Simd4<u32>.make((baseCounter >> 32) as u32, ((baseCounter +% 1) >> 32) as u32, ((baseCounter +% 2) >> 32) as u32, ((baseCounter +% 3) >> 32) as u32)
        var mb = Span<u32>(stack: 64)
        var s = Span<u32>(stack: 64)
        for blk in 0..16 {
            Blake3Core.transposeBlock4(data, at: startOff, blkOff: blk * 64, &mb)
            Blake3Core.initBlockState(&s, h, cLo, cHi, Simd4<u32>.splat(flags | (blk == 0 ? 1 : 0) | (blk == 15 ? 2 : 0)))
            Blake3Core.run7Rounds4x(&s, mb)
            for i in 0..8 { Simd4<u32>.load(s, at: i * 4).xor(Simd4<u32>.load(s, at: 32 + i * 4)).store(&h, at: i * 4) }
        }
        Blake3Core.storeCv4(h, &cvsOut, outBase: 0)
    }

    /// 8-chunk (`2 × Simd4<u32>` lock-step interleaved) NEON SOA compression of `8 × 1024 = 8192` bytes (`cvsOut[0..64)`).
    pub static fun compress8xSimd4(_ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, baseCounter: u64, flags: u32, cvsOut: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires keyWords.count >= 8 && cvsOut.count >= 64 && startOff <= 1_000_000_000 && startOff + 8192 <= data.count } {
        var ha = Span<u32>(stack: 32)
        var hb = Span<u32>(stack: 32)
        for i in 0..8 { let kv = Simd4<u32>.splat(keyWords[i])
            kv.store(&ha, at: i * 4)
            kv.store(&hb, at: i * 4) }
        let cLoA = Simd4<u32>.make(baseCounter as u32, (baseCounter +% 1) as u32, (baseCounter +% 2) as u32, (baseCounter +% 3) as u32)
        let cHiA = Simd4<u32>.make((baseCounter >> 32) as u32, ((baseCounter +% 1) >> 32) as u32, ((baseCounter +% 2) >> 32) as u32, ((baseCounter +% 3) >> 32) as u32)
        let cLoB = Simd4<u32>.make((baseCounter +% 4) as u32, (baseCounter +% 5) as u32, (baseCounter +% 6) as u32, (baseCounter +% 7) as u32)
        let cHiB = Simd4<u32>.make(((baseCounter +% 4) >> 32) as u32, ((baseCounter +% 5) >> 32) as u32, ((baseCounter +% 6) >> 32) as u32, ((baseCounter +% 7) >> 32) as u32)
        var ma = Span<u32>(stack: 64)
        var mb = Span<u32>(stack: 64)
        var sa = Span<u32>(stack: 64)
        var sb = Span<u32>(stack: 64)
        for blk in 0..16 {
            Blake3Core.transposeBlock4(data, at: startOff, blkOff: blk * 64, &ma)
            Blake3Core.transposeBlock4(data, at: startOff + 4096, blkOff: blk * 64, &mb)
            let vFl = Simd4<u32>.splat(flags | (blk == 0 ? 1 : 0) | (blk == 15 ? 2 : 0))
            Blake3Core.initBlockState(&sa, ha, cLoA, cHiA, vFl)
            Blake3Core.initBlockState(&sb, hb, cLoB, cHiB, vFl)
            Blake3Core.runRounds8x(&sa, &sb, ma, mb)
            for i in 0..8 {
                Simd4<u32>.load(sa, at: i * 4).xor(Simd4<u32>.load(sa, at: 32 + i * 4)).store(&ha, at: i * 4)
                Simd4<u32>.load(sb, at: i * 4).xor(Simd4<u32>.load(sb, at: 32 + i * 4)).store(&hb, at: i * 4)
            }
        }
        Blake3Core.storeCv4(ha, &cvsOut, outBase: 0)
        Blake3Core.storeCv4(hb, &cvsOut, outBase: 32)
    }

    /// 4-way parallel `Simd4<u32>` parent-node compression: hashes 4 pairs of child CVs (`64` u32) -> 4 parent CVs (`32` u32).
    pub static fun compressParents4xSimd4(_ keyWords: Span<u32>, _ childCvs: Span<u32>, flags: u32, parentsOut: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires keyWords.count >= 8 && childCvs.count >= 64 && parentsOut.count >= 32 } {
        var mb = Span<u32>(stack: 64)
        var s = Span<u32>(stack: 64)
        var h = Span<u32>(stack: 32)
        for q in 0..4 {
            let off: usize = q * 4
            let t0: Simd2<u64> = Simd4<u32>.load(childCvs, at: off).zipLo(Simd4<u32>.load(childCvs, at: 16 + off)).asSimd2()
            let t1: Simd2<u64> = Simd4<u32>.load(childCvs, at: off).zipHi(Simd4<u32>.load(childCvs, at: 16 + off)).asSimd2()
            let t2: Simd2<u64> = Simd4<u32>.load(childCvs, at: 32 + off).zipLo(Simd4<u32>.load(childCvs, at: 48 + off)).asSimd2()
            let t3: Simd2<u64> = Simd4<u32>.load(childCvs, at: 32 + off).zipHi(Simd4<u32>.load(childCvs, at: 48 + off)).asSimd2()
            t0.zipLo(t2).asSimd4().store(&mb, at: q * 16)
            t0.zipHi(t2).asSimd4().store(&mb, at: q * 16 + 4)
            t1.zipLo(t3).asSimd4().store(&mb, at: q * 16 + 8)
            t1.zipHi(t3).asSimd4().store(&mb, at: q * 16 + 12)
        }
        for i in 0..8 { Simd4<u32>.splat(keyWords[i]).store(&h, at: i * 4) }
        Blake3Core.initBlockState(&s, h, Simd4<u32>.splat(0), Simd4<u32>.splat(0), Simd4<u32>.splat(flags | 4))
        Blake3Core.run7Rounds4x(&s, mb)
        for i in 0..8 { Simd4<u32>.load(s, at: i * 4).xor(Simd4<u32>.load(s, at: 32 + i * 4)).store(&h, at: i * 4) }
        Blake3Core.storeCv4(h, &parentsOut, outBase: 0)
    }

    pub static fun compress4xScalar(_ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, baseCounter: u64, flags: u32, cvsOut: inout Span<u32>)
    spec { effects constant_time, no_alloc, no_recursion; requires keyWords.count >= 8 && cvsOut.count >= 32 && startOff <= 1_000_000_000 && startOff + 4096 <= data.count } {
        var tmp = Span<u32>(stack: 8)
        for k in 0..4 {
            Blake3Core.compressChunkCv(keyWords, data, at: startOff +% k *% 1024, len: 1024, chunkCounter: baseCounter +% (k as u64), flags: flags, &tmp)
            for i in 0..8 { cvsOut[k *% 8 +% i] = tmp[i] }
        }
        ConstantTime.wipe(&tmp)
    }
}

test "Blake3Core 4x & 8x Simd4 SOA compression match scalar reference bit-for-bit" {
    var buf = Span<u8>(heap: 8192)
    for i in 0..8192 { buf[i] = (i % 251) as u8 }
    var keyW = Span<u32>(stack: 8)
    for i in 0..8 { keyW[i] = Blake3Core.iv(i) }
    var out4a = Span<u32>(stack: 32)
    var out4b = Span<u32>(stack: 32)
    var out8 = Span<u32>(stack: 64)
    var ref4 = Span<u32>(stack: 32)
    Blake3Core.compress4xSimd4(keyW, buf, at: 0, baseCounter: 0, flags: 0, &out4a)
    Blake3Core.compress4xSimd4(keyW, buf, at: 4096, baseCounter: 4, flags: 0, &out4b)
    Blake3Core.compress8xSimd4(keyW, buf, at: 0, baseCounter: 0, flags: 0, &out8)
    Blake3Core.compress4xScalar(keyW, buf, at: 0, baseCounter: 0, flags: 0, &ref4)
    for i in 0..32 { expect(out4a[i] == ref4[i] && out8[i] == out4a[i] && out8[32 +% i] == out4b[i]) }
}
