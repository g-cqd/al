/// BLAKE3 scalar & 4-chunk parallel `Simd4<u32>` SOA compression primitives (`proven`, zero heap).
///
/// Split from `al.std.crypto.blake3` to keep both modules concise (`<= 500L`, `CC <= 12`).
/// Public entrypoints in `al.std.crypto.blake3` guard all calls under `effects constant_time`.
///
/// ```al
/// var cv: Span<u32> = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19]
/// var words = Span<u32>(stack: 16)
/// var st = Span<u32>(stack: 16)
/// Blake3Core.compress(cv, words, counter: 0, blockLen: 0, flags: 11, &st)
/// expect((st[0] & 0xFF) == 0xaf && ((st[0] >> 8) & 0xFF) == 0x13)
/// ```
proven mod al.std.crypto.blake3_simd

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.intrinsics.simd

/// Scalar & 4-way `Simd4<u32>` SOA BLAKE3 compression kernels (`effects no_alloc, no_recursion`).
pub struct Blake3Core: Sendable {
    /// BLAKE3 initialization vector word `i` (`0 <= i < 8`).
    @inline(always)
    pub static fun iv(_ i: usize) -> u32
    spec { effects no_alloc, no_recursion; requires i < 8 } {
        let tbl: Span<u32> = [
            0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
            0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19
        ]
        tbl[i]
    }

    @inline(always)
    private static fun rotr32(_ x: u32, _ n: u32) -> u32
    spec { effects no_alloc, no_recursion; requires n >= 1 && n < 32 } {
        (x >> n) | (x << (32 - n))
    }

    @inline(always)
    private static fun gScalar(
        st: inout Span<u32>, a: usize, b: usize, c: usize, d: usize, mx: u32, my: u32
    )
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
    private static fun permuteMsg(m: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires m.count >= 16 } {
        let perm: Span<usize> = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]
        var tmp = Span<u32>(stack: 16)
        for i in 0..16 { tmp[i] = m[perm[i]] }
        for i in 0..16 { m[i] = tmp[i] }
        ConstantTime.wipe(&tmp)
    }

    /// Core BLAKE3 7-round scalar compression producing 16 output words in `outState[0..16)`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun compress(
        _ cv: Span<u32>, _ blockWords: Span<u32>, counter: u64, blockLen: u32, flags: u32, outState: inout Span<u32>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires cv.count >= 8 && blockWords.count >= 16 && outState.count >= 16
    } {
        var m = Span<u32>(stack: 16)
        for i in 0..8 { outState[i] = cv[i] }
        outState[8] = 0x6A09E667
        outState[9] = 0xBB67AE85
        outState[10] = 0x3C6EF372
        outState[11] = 0xA54FF53A
        outState[12] = (counter & 0xFFFF_FFFF) as u32
        outState[13] = ((counter >> 32) & 0xFFFF_FFFF) as u32
        outState[14] = blockLen
        outState[15] = flags
        for i in 0..16 { m[i] = blockWords[i] }
        for r in 0..7 {
            Blake3Core.roundScalar(&outState, m)
            if r < 6 { Blake3Core.permuteMsg(&m) }
        }
        for i in 0..8 {
            outState[i] = outState[i] ^ outState[i +% 8]
            outState[i +% 8] = outState[i +% 8] ^ cv[i]
        }
        ConstantTime.wipe(&m)
    }

    @inline(always)
    private static fun loadBlockWords(_ src: Span<u8>, at off: usize, len n: usize, words: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires n <= 64 && off <= 1_000_000_000 && off + n <= src.count && words.count >= 16
    } {
        if n == 64 {
            for i in 0..16 { words[i] = Endian.loadLE32(src, at: off +% i *% 4) }
            return
        }
        var padded = Span<u8>(stack: 64)
        for i in 0..n { padded[i] = src[off +% i] }
        for i in n..64 { padded[i] = 0 }
        for i in 0..16 { words[i] = Endian.loadLE32(padded, at: i *% 4) }
        ConstantTime.wipe(&padded)
    }

    /// Compresses a single `<= 1024`-byte chunk into its 8-word chaining value `outCv[0..8)`.
    pub static fun compressChunkCv(
        _ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, len chunkLen: usize,
        chunkCounter: u64, flags: u32, outCv: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires keyWords.count >= 8 && outCv.count >= 8 && chunkLen <= 1024
        requires startOff <= 1_000_000_000 && startOff + chunkLen <= data.count
    } {
        var cv = Span<u32>(stack: 8)
        var words = Span<u32>(stack: 16)
        var st = Span<u32>(stack: 16)
        for i in 0..8 { cv[i] = keyWords[i] }
        if chunkLen == 0 {
            for i in 0..16 { words[i] = 0 }
            Blake3Core.compress(cv, words, counter: chunkCounter, blockLen: 0, flags: flags | 3, &st)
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
            Blake3Core.loadBlockWords(data, at: startOff +% pos, len: take, &words)
            Blake3Core.compress(cv, words, counter: chunkCounter, blockLen: take as u32, flags: bf, &st)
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
    private static fun gSimd4(
        va: inout Simd4<u32>, vb: inout Simd4<u32>, vc: inout Simd4<u32>, vd: inout Simd4<u32>,
        _ mx: Simd4<u32>, _ my: Simd4<u32>
    )
    spec { effects no_alloc, no_recursion } {
        va = va.add(vb).add(mx)
        vd = vd.xor(va).rotl(16)
        vc = vc.add(vd)
        vb = vb.xor(vc).rotl(20)
        va = va.add(vb).add(my)
        vd = vd.xor(va).rotl(24)
        vc = vc.add(vd)
        vb = vb.xor(vc).rotl(25)
    }

    @inline(always)
    private static fun schedIdx(round: usize, slot: usize) -> usize
    spec { effects no_alloc, no_recursion; requires round < 7 && slot < 16; ensures result < 16 } {
        let tbl: Span<usize> = [
            0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
            2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8,
            3, 4, 10, 12, 13, 2, 7, 14, 6, 5, 9, 0, 11, 15, 8, 1,
            10, 7, 12, 9, 14, 3, 13, 15, 4, 0, 11, 2, 5, 8, 1, 6,
            12, 13, 9, 11, 15, 10, 14, 8, 7, 2, 5, 3, 0, 1, 6, 4,
            9, 14, 11, 5, 8, 12, 15, 1, 13, 3, 0, 10, 2, 6, 4, 7,
            11, 15, 5, 0, 1, 9, 8, 6, 14, 10, 2, 12, 3, 4, 7, 13
        ]
        tbl[round *% 16 +% slot]
    }

    @inline(always)
    private static fun loadMVec(_ mWords: Span<u32>, wordIdx: usize) -> Simd4<u32>
    spec { effects no_alloc, no_recursion; requires wordIdx < 16 && mWords.count >= 64 } {
        let o: usize = wordIdx *% 4
        Simd4<u32>.make(mWords[o], mWords[o +% 1], mWords[o +% 2], mWords[o +% 3])
    }

    private static fun transpose4xMsg(_ data: Span<u8>, at bOff: usize, mWords: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires bOff <= 1_000_000_000 && bOff + 3136 <= data.count && mWords.count >= 64 } {
        for w in 0..16 {
            let off: usize = bOff +% w *% 4
            let dst: usize = w *% 4
            mWords[dst] = Endian.loadLE32(data, at: off)
            mWords[dst +% 1] = Endian.loadLE32(data, at: off +% 1024)
            mWords[dst +% 2] = Endian.loadLE32(data, at: off +% 2048)
            mWords[dst +% 3] = Endian.loadLE32(data, at: off +% 3072)
        }
    }

    private static fun compress4xBlock(
        _ mWords: Span<u32>, ctrLo: Simd4<u32>, ctrHi: Simd4<u32>, bf: u32, cWords: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires mWords.count >= 64 && cWords.count >= 32 } {
        var v0 = Simd4<u32>.make(cWords[0], cWords[1], cWords[2], cWords[3])
        var v1 = Simd4<u32>.make(cWords[4], cWords[5], cWords[6], cWords[7])
        var v2 = Simd4<u32>.make(cWords[8], cWords[9], cWords[10], cWords[11])
        var v3 = Simd4<u32>.make(cWords[12], cWords[13], cWords[14], cWords[15])
        var v4 = Simd4<u32>.make(cWords[16], cWords[17], cWords[18], cWords[19])
        var v5 = Simd4<u32>.make(cWords[20], cWords[21], cWords[22], cWords[23])
        var v6 = Simd4<u32>.make(cWords[24], cWords[25], cWords[26], cWords[27])
        var v7 = Simd4<u32>.make(cWords[28], cWords[29], cWords[30], cWords[31])
        var v8 = Simd4<u32>.splat(0x6A09E667)
        var v9 = Simd4<u32>.splat(0xBB67AE85)
        var v10 = Simd4<u32>.splat(0x3C6EF372)
        var v11 = Simd4<u32>.splat(0xA54FF53A)
        var v12 = ctrLo
        var v13 = ctrHi
        var v14 = Simd4<u32>.splat(64)
        var v15 = Simd4<u32>.splat(bf)
        for r in 0..7 {
            Blake3Core.gSimd4(&v0, &v4, &v8, &v12, Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 0)), Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 1)))
            Blake3Core.gSimd4(&v1, &v5, &v9, &v13, Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 2)), Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 3)))
            Blake3Core.gSimd4(&v2, &v6, &v10, &v14, Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 4)), Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 5)))
            Blake3Core.gSimd4(&v3, &v7, &v11, &v15, Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 6)), Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 7)))
            Blake3Core.gSimd4(&v0, &v5, &v10, &v15, Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 8)), Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 9)))
            Blake3Core.gSimd4(&v1, &v6, &v11, &v12, Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 10)), Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 11)))
            Blake3Core.gSimd4(&v2, &v7, &v8, &v13, Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 12)), Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 13)))
            Blake3Core.gSimd4(&v3, &v4, &v9, &v14, Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 14)), Blake3Core.loadMVec(mWords, wordIdx: Blake3Core.schedIdx(round: r, slot: 15)))
        }
        let o0 = v0.xor(v8)
        let o1 = v1.xor(v9)
        let o2 = v2.xor(v10)
        let o3 = v3.xor(v11)
        let o4 = v4.xor(v12)
        let o5 = v5.xor(v13)
        let o6 = v6.xor(v14)
        let o7 = v7.xor(v15)
        for lane in 0..4 {
            cWords[lane] = o0.lane(lane)
            cWords[4 +% lane] = o1.lane(lane)
            cWords[8 +% lane] = o2.lane(lane)
            cWords[12 +% lane] = o3.lane(lane)
            cWords[16 +% lane] = o4.lane(lane)
            cWords[20 +% lane] = o5.lane(lane)
            cWords[24 +% lane] = o6.lane(lane)
            cWords[28 +% lane] = o7.lane(lane)
        }
    }

    /// 4-chunk parallel `Simd4<u32>` SOA compression of `4 × 1024 = 4096` bytes (`cvsOut[0..32)` = 4×8 `u32`).
    pub static fun compress4xSimd4(
        _ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, baseCounter: u64, flags: u32, cvsOut: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires keyWords.count >= 8 && cvsOut.count >= 32
        requires startOff <= 1_000_000_000 && startOff + 4096 <= data.count
    } {
        var cWords = Span<u32>(stack: 32)
        var mWords = Span<u32>(stack: 64)
        for w in 0..8 {
            let kv: u32 = keyWords[w]
            for lane in 0..4 { cWords[w *% 4 +% lane] = kv }
        }
        let ctrLo = Simd4<u32>.make(
            (baseCounter & 0xFFFF_FFFF) as u32,
            ((baseCounter +% 1) & 0xFFFF_FFFF) as u32,
            ((baseCounter +% 2) & 0xFFFF_FFFF) as u32,
            ((baseCounter +% 3) & 0xFFFF_FFFF) as u32
        )
        let ctrHi = Simd4<u32>.make(
            ((baseCounter >> 32) & 0xFFFF_FFFF) as u32,
            (((baseCounter +% 1) >> 32) & 0xFFFF_FFFF) as u32,
            (((baseCounter +% 2) >> 32) & 0xFFFF_FFFF) as u32,
            (((baseCounter +% 3) >> 32) & 0xFFFF_FFFF) as u32
        )
        for blk in 0..16 {
            let bf: u32 = flags | (blk == 0 ? 1 : 0) | (blk == 15 ? 2 : 0)
            Blake3Core.transpose4xMsg(data, at: startOff +% blk *% 64, &mWords)
            Blake3Core.compress4xBlock(mWords, ctrLo: ctrLo, ctrHi: ctrHi, bf: bf, &cWords)
        }
        for lane in 0..4 {
            for w in 0..8 { cvsOut[lane *% 8 +% w] = cWords[w *% 4 +% lane] }
        }
        ConstantTime.wipe(&cWords)
        ConstantTime.wipe(&mWords)
    }

    /// Portable scalar 4-chunk compression reference (also used for differential verification).
    pub static fun compress4xScalar(
        _ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, baseCounter: u64, flags: u32, cvsOut: inout Span<u32>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires keyWords.count >= 8 && cvsOut.count >= 32
        requires startOff <= 1_000_000_000 && startOff + 4096 <= data.count
    } {
        var tmp = Span<u32>(stack: 8)
        for k in 0..4 {
            Blake3Core.compressChunkCv(
                keyWords, data, at: startOff +% k *% 1024, len: 1024,
                chunkCounter: baseCounter +% (k as u64), flags: flags, &tmp
            )
            for i in 0..8 { cvsOut[k *% 8 +% i] = tmp[i] }
        }
        ConstantTime.wipe(&tmp)
    }
}

test "Blake3Core 4-chunk Simd4 SOA compression matches scalar reference bit-for-bit" {
    var buf = Span<u8>(heap: 4096)
    for i in 0..4096 { buf[i] = (i % 251) as u8 }
    var keyW = Span<u32>(stack: 8)
    for i in 0..8 { keyW[i] = Blake3Core.iv(i) }
    var simdOut = Span<u32>(stack: 32)
    var refOut = Span<u32>(stack: 32)
    Blake3Core.compress4xSimd4(keyW, buf, at: 0, baseCounter: 0, flags: 0, &simdOut)
    Blake3Core.compress4xScalar(keyW, buf, at: 0, baseCounter: 0, flags: 0, &refOut)
    for i in 0..32 { expect(simdOut[i] == refOut[i]) }
}
