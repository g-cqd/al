/// Official BLAKE3 cryptographic hash function (`proven`, `constant_time`, zero heap, single-proxy
/// `@target(neon|avx2|avx512|scalar)` 4-chunk & 8-chunk interleaved `Simd4<u32>` SOA compression).
proven mod al.std.crypto.blake3

use al.std.core.endian
use al.std.crypto.blake3_simd
use al.std.crypto.constant_time
use al.std.crypto.protocols
use al.std.crypto.sha256

/// Official BLAKE3 cryptographic hash, keyed MAC, KDF, and XOF (`effects constant_time, no_alloc, no_recursion`).
pub struct Blake3: CryptographicHash, Sendable {
    pub static var digestByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    pub static var blockByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    pub static var chunkByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 1024 } { 1024 }
    pub static var hasherStateWords: usize spec { effects no_alloc, no_recursion; ensures result == 448 } { 448 }

    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun compress(_ cv: Span<u32>, _ blockWords: Span<u32>, counter: u64, blockLen: u32, flags: u32, outState: inout Span<u32>)
    spec { effects constant_time, no_alloc, no_recursion; requires cv.count >= 8 && blockWords.count >= 16 && outState.count >= 16 } {
        Blake3Core.compress(cv, blockWords, counter: counter, blockLen: blockLen, flags: flags, &outState)
    }

    pub static fun compress4xScalar(_ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, baseCounter: u64, flags: u32, cvsOut: inout Span<u32>)
    spec { effects constant_time, no_alloc, no_recursion; requires keyWords.count >= 8 && cvsOut.count >= 32 && startOff <= 1_000_000_000 && startOff + 4096 <= data.count } {
        Blake3Core.compress4xScalar(keyWords, data, at: startOff, baseCounter: baseCounter, flags: flags, &cvsOut)
    }

    private @target(neon) static fun compress4xNoDit(_ k: Span<u32>, _ d: Span<u8>, at s: usize, baseCounter: u64, flags: u32, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires k.count >= 8 && out.count >= 32 && s <= 1_000_000_000 && s + 4096 <= d.count } { Blake3Core.compress4xSimd4(k, d, at: s, baseCounter: baseCounter, flags: flags, &out) }
    private @target(avx2) static fun compress4xNoDit(_ k: Span<u32>, _ d: Span<u8>, at s: usize, baseCounter: u64, flags: u32, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires k.count >= 8 && out.count >= 32 && s <= 1_000_000_000 && s + 4096 <= d.count } { Blake3Core.compress4xSimd4(k, d, at: s, baseCounter: baseCounter, flags: flags, &out) }
    private @target(avx512) static fun compress4xNoDit(_ k: Span<u32>, _ d: Span<u8>, at s: usize, baseCounter: u64, flags: u32, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires k.count >= 8 && out.count >= 32 && s <= 1_000_000_000 && s + 4096 <= d.count } { Blake3Core.compress4xSimd4(k, d, at: s, baseCounter: baseCounter, flags: flags, &out) }
    private @target(scalar) static fun compress4xNoDit(_ k: Span<u32>, _ d: Span<u8>, at s: usize, baseCounter: u64, flags: u32, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires k.count >= 8 && out.count >= 32 && s <= 1_000_000_000 && s + 4096 <= d.count } { Blake3Core.compress4xScalar(k, d, at: s, baseCounter: baseCounter, flags: flags, &out) }

    private @target(neon) static fun compress8xNoDit(_ k: Span<u32>, _ d: Span<u8>, at s: usize, baseCounter: u64, flags: u32, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires k.count >= 8 && out.count >= 64 && s <= 1_000_000_000 && s + 8192 <= d.count } { Blake3Core.compress8xSimd4(k, d, at: s, baseCounter: baseCounter, flags: flags, &out) }
    private @target(avx2) static fun compress8xNoDit(_ k: Span<u32>, _ d: Span<u8>, at s: usize, baseCounter: u64, flags: u32, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires k.count >= 8 && out.count >= 64 && s <= 1_000_000_000 && s + 8192 <= d.count } { Blake3Core.compress8xSimd4(k, d, at: s, baseCounter: baseCounter, flags: flags, &out) }
    private @target(avx512) static fun compress8xNoDit(_ k: Span<u32>, _ d: Span<u8>, at s: usize, baseCounter: u64, flags: u32, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires k.count >= 8 && out.count >= 64 && s <= 1_000_000_000 && s + 8192 <= d.count } { Blake3Core.compress8xSimd4(k, d, at: s, baseCounter: baseCounter, flags: flags, &out) }
    private @target(scalar) static fun compress8xNoDit(_ k: Span<u32>, _ d: Span<u8>, at s: usize, baseCounter: u64, flags: u32, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires k.count >= 8 && out.count >= 64 && s <= 1_000_000_000 && s + 8192 <= d.count } {
        var lo = Span<u32>(stack: 32)
        var hi = Span<u32>(stack: 32)
        Blake3Core.compress4xScalar(k, d, at: s, baseCounter: baseCounter, flags: flags, &lo)
        Blake3Core.compress4xScalar(k, d, at: s + 4096, baseCounter: baseCounter +% 4, flags: flags, &hi)
        for i in 0..32 { out[i] = lo[i]
            out[32 + i] = hi[i] }
        ConstantTime.wipe(&lo)
        ConstantTime.wipe(&hi)
    }

    pub static fun compress4x(_ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, baseCounter: u64, flags: u32, cvsOut: inout Span<u32>)
    spec { effects constant_time, no_alloc, no_recursion; requires keyWords.count >= 8 && cvsOut.count >= 32 && startOff <= 1_000_000_000 && startOff + 4096 <= data.count } {
        Blake3.compress4xNoDit(keyWords, data, at: startOff, baseCounter: baseCounter, flags: flags, &cvsOut)
    }

    private static fun collapse4ToPair(_ keyW: Span<u32>, _ cvs4: Span<u32>, at off: usize, flags: u32, pairOut: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires keyW.count >= 8 && off + 32 <= cvs4.count && pairOut.count >= 16 } {
        var p = Span<u32>(stack: 16)
        var st = Span<u32>(stack: 16)
        for i in 0..16 { p[i] = cvs4[off + i] }
        Blake3Core.compressNoDit(keyW, p, counter: 0, blockLen: 64, flags: flags | 4, &st)
        for i in 0..8 { pairOut[i] = st[i] }
        for i in 0..16 { p[i] = cvs4[off + 16 + i] }
        Blake3Core.compressNoDit(keyW, p, counter: 0, blockLen: 64, flags: flags | 4, &st)
        for i in 0..8 { pairOut[8 + i] = st[i] }
    }
    private static fun finalizeLvlTree(_ keyW: Span<u32>, flags: u32, _ lvl: Span<u32>, _ lvlHas: Span<u8>, lastLv: usize, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires keyW.count >= 8 && lvl.count >= 640 && lvlHas.count >= 20 && lastLv < 20 && out.count <= 1_000_000_000 } {
        var pair = Span<u32>(stack: 16)
        var st = Span<u32>(stack: 16)
        var rightCv = Span<u32>(stack: 8)
        var hasRight: bool = false
        for lv in 0..lastLv + 1 {
            if lvlHas[lv] == 1 {
                Blake3.collapse4ToPair(keyW, lvl, at: lv * 32, flags: flags, &pair)
                if lv == lastLv && !hasRight {
                    Blake3Hasher.squeeze(keyW, pair, 64, flags | 4, &out)
                    return
                }
                Blake3Core.compressNoDit(keyW, pair, counter: 0, blockLen: 64, flags: flags | 4, &st)
                if !hasRight {
                    for i in 0..8 { rightCv[i] = st[i] }
                    hasRight = true
                } else {
                    for i in 0..8 { pair[i] = st[i]
                        pair[8 + i] = rightCv[i] }
                    if lv == lastLv {
                        Blake3Hasher.squeeze(keyW, pair, 64, flags | 4, &out)
                        return
                    }
                    Blake3Core.compressNoDit(keyW, pair, counter: 0, blockLen: 64, flags: flags | 4, &st)
                    for i in 0..8 { rightCv[i] = st[i] }
                }
            }
        }
    }
    private static fun hash8kAligned(_ keyWords: Span<u32>, flags: u32, _ data: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires keyWords.count >= 8 && data.count >= 8192 && data.count <= 1_000_000_000 && (data.count & 8191) == 0 && out.count <= 1_000_000_000 } {
        var lvl = Span<u32>(stack: 640)
        var lvlHas = Span<u8>(stack: 20)
        for i in 0..20 { lvlHas[i] = 0 }
        var cvs8 = Span<u32>(stack: 64)
        var cur4 = Span<u32>(stack: 32)
        let n: usize = data.count
        var pos: usize = 0
        var blkIdx: u64 = 0
        var maxLv: usize = 0
        while pos + 8192 <= n limit n invariant pos <= n {
            Blake3.compress8xNoDit(keyWords, data, at: pos, baseCounter: blkIdx *% 8, flags: flags, &cvs8)
            Blake3Core.compressParents4xSimd4(keyWords, cvs8, flags: flags, &cur4)
            var lv: usize = 0
            while lv < 19 && lvlHas[lv] == 1 limit 20 {
                let lb: usize = lv * 32
                for i in 0..32 { cvs8[i] = lvl[lb + i]
                    cvs8[32 + i] = cur4[i] }
                Blake3Core.compressParents4xSimd4(keyWords, cvs8, flags: flags, &cur4)
                lvlHas[lv] = 0
                lv += 1
            }
            let dst: usize = lv * 32
            for i in 0..32 { lvl[dst + i] = cur4[i] }
            lvlHas[lv] = 1
            if lv > maxLv { maxLv = lv }
            pos += 8192
            blkIdx +%= 1
        }
        Blake3.finalizeLvlTree(keyWords, flags: flags, lvl, lvlHas, lastLv: maxLv, &out)
    }
    private static fun hashInternal(_ keyWords: Span<u32>, flags: u32, _ data: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires keyWords.count >= 8 && data.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        if data.count >= 8192 && (data.count & 8191) == 0 {
            Blake3.hash8kAligned(keyWords, flags: flags, data, &out)
            return
        }
        var state = Span<u32>(stack: 448)
        var buf = Span<u8>(stack: 64)
        for i in 0..8 { state[i] = keyWords[i]
            state[8 +% i] = keyWords[i] }
        var h = Blake3Hasher(chunkCounter: 0, flags: flags, cvStackLen: 0, blocksCompressed: 0, bufLen: 0)
        h.updateCore(data, state: &state, buf: &buf)
        h.finalizeCore(state: state, buf: buf, &out)
        ConstantTime.wipe(&state)
        ConstantTime.wipe(&buf)
    }

    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hash(_ data: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires data.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        var ivWords = Span<u32>(stack: 8)
        for i in 0..8 { ivWords[i] = Blake3Core.iv(i) }
        Blake3.hashInternal(ivWords, flags: 0, data, &out)
    }

    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hashDigest(_ msg: Span<u8>) -> Digest32
    spec { effects constant_time, no_alloc, no_recursion; requires msg.count <= 1_000_000_000 } {
        var out = Span<u8>(stack: 32)
        Blake3.hash(msg, &out)
        let d: Digest32 = Digest32.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hash(_ data: Span<u8>) -> Digest32
    spec { effects constant_time, no_alloc, no_recursion; requires data.count <= 1_000_000_000 } { Blake3.hashDigest(data) }
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun digest(_ message: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires message.count <= 1_000_000_000 && out.count >= 32 } {
        var out32 = Span<u8>(stack: 32)
        Blake3.hash(message, &out32)
        for i in 0..32 { out[i] = out32[i] }
        ConstantTime.wipe(&out32)
    }
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun keyedHash(_ key32: Span<u8>, _ data: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires key32.count >= 32 && data.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        var keyWords = Span<u32>(stack: 8)
        for i in 0..8 { keyWords[i] = Endian.loadLE32(key32, at: i *% 4) }
        Blake3.hashInternal(keyWords, flags: 16, data, &out)
        ConstantTime.wipe(&keyWords)
    }
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun keyedHashDigest(key: Span<u8>, _ msg: Span<u8>) -> Digest32
    spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && msg.count <= 1_000_000_000 } {
        var out = Span<u8>(stack: 32)
        Blake3.keyedHash(key, msg, &out)
        let d: Digest32 = Digest32.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun deriveKey(_ context: Span<u8>, _ keyMaterial: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires context.count <= 1_000_000_000 && keyMaterial.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        var ivWords = Span<u32>(stack: 8)
        for i in 0..8 { ivWords[i] = Blake3Core.iv(i) }
        var ctxKey = Span<u8>(stack: 32)
        Blake3.hashInternal(ivWords, flags: 32, context, &ctxKey)
        var ctxWords = Span<u32>(stack: 8)
        for i in 0..8 { ctxWords[i] = Endian.loadLE32(ctxKey, at: i *% 4) }
        Blake3.hashInternal(ctxWords, flags: 64, keyMaterial, &out)
        ConstantTime.wipe(&ctxKey)
        ConstantTime.wipe(&ctxWords)
    }
}

/// Zero-allocation streaming BLAKE3 hasher backed by caller-owned `state` (`>= 448` `u32`s) and `buf` (`>= 64` `u8`s).
pub struct Blake3Hasher: Sendable {
    var chunkCounter: u64
    var flags: u32
    var cvStackLen: usize
    var blocksCompressed: usize
    var bufLen: usize

    pub static fun create(state: inout Span<u32>) -> Blake3Hasher
    spec { effects constant_time, no_alloc, no_recursion; requires state.count >= 448 } {
        for i in 0..8 { let v: u32 = Blake3Core.iv(i)
            state[i] = v
            state[8 +% i] = v }
        Blake3Hasher(chunkCounter: 0, flags: 0, cvStackLen: 0, blocksCompressed: 0, bufLen: 0)
    }
    pub static fun createKeyed(_ key32: Span<u8>, state: inout Span<u32>) -> Blake3Hasher
    spec { effects constant_time, no_alloc, no_recursion; requires key32.count >= 32 && state.count >= 448 } {
        for i in 0..8 { let v: u32 = Endian.loadLE32(key32, at: i *% 4)
            state[i] = v
            state[8 +% i] = v }
        Blake3Hasher(chunkCounter: 0, flags: 16, cvStackLen: 0, blocksCompressed: 0, bufLen: 0)
    }
    pub static fun createDeriveKey(_ context: Span<u8>, state: inout Span<u32>) -> Blake3Hasher
    spec { effects constant_time, no_alloc, no_recursion; requires context.count <= 1_000_000_000 && state.count >= 448 } {
        var ctxOut = Span<u8>(stack: 32)
        var cHasher: Blake3Hasher = Blake3Hasher.create(&state)
        cHasher.flags = 32
        var cBuf = Span<u8>(stack: 64)
        cHasher.update(context, state: &state, buf: &cBuf)
        cHasher.finalize(state: state, buf: cBuf, &ctxOut)
        for i in 0..8 { let v: u32 = Endian.loadLE32(ctxOut, at: i *% 4)
            state[i] = v
            state[8 +% i] = v }
        ConstantTime.wipe(&ctxOut)
        ConstantTime.wipe(&cBuf)
        Blake3Hasher(chunkCounter: 0, flags: 64, cvStackLen: 0, blocksCompressed: 0, bufLen: 0)
    }
    private mutating fun pushCv(_ cv: Span<u32>, state: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires cv.count >= 8 && state.count >= 448 } {
        var cur = Span<u32>(stack: 8)
        var keyW = Span<u32>(stack: 8)
        var pair = Span<u32>(stack: 16)
        var st = Span<u32>(stack: 16)
        for i in 0..8 { cur[i] = cv[i]
            keyW[i] = state[i] }
        var tc: u64 = self.chunkCounter
        while (tc & 1) == 0 && self.cvStackLen > 0 limit 54 {
            self.cvStackLen -%= 1
            let base: usize = 16 +% self.cvStackLen *% 8
            for i in 0..8 { pair[i] = state[base +% i]
                pair[8 +% i] = cur[i] }
            Blake3Core.compressNoDit(keyW, pair, counter: 0, blockLen: 64, flags: self.flags | 4, &st)
            for i in 0..8 { cur[i] = st[i] }
            tc >>= 1
        }
        if self.cvStackLen < 54 {
            let dstBase: usize = 16 +% self.cvStackLen *% 8
            for i in 0..8 { state[dstBase +% i] = cur[i] }
            self.cvStackLen +%= 1
        }
        ConstantTime.wipe(&cur)
        ConstantTime.wipe(&keyW)
        ConstantTime.wipe(&pair)
        ConstantTime.wipe(&st)
    }

    private mutating fun flushFullChunk(_ keyW: Span<u32>, state: inout Span<u32>, _ buf: Span<u8>, words: inout Span<u32>, st: inout Span<u32>, curCv: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires keyW.count >= 8 && state.count >= 448 && buf.count >= 64 && words.count >= 16 && st.count >= 16 && curCv.count >= 8 } {
        for i in 0..8 { curCv[i] = state[8 +% i] }
        for i in 0..16 { words[i] = Endian.loadLE32(buf, at: i *% 4) }
        Blake3Core.compressNoDit(curCv, words, counter: self.chunkCounter, blockLen: 64, flags: self.flags | 2, &st)
        for i in 0..8 { curCv[i] = st[i] }
        self.chunkCounter +%= 1
        self.pushCv(curCv, state: &state)
        for i in 0..8 { state[8 +% i] = keyW[i] }
        self.blocksCompressed = 0
        self.bufLen = 0
    }
    private mutating fun compress4Chunks(_ keyW: Span<u32>, _ input: Span<u8>, at pos: usize, state: inout Span<u32>, cvs4: inout Span<u32>, curCv: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires keyW.count >= 8 && state.count >= 448 && cvs4.count >= 32 && curCv.count >= 8 && pos <= 1_000_000_000 && pos + 4096 <= input.count } {
        Blake3.compress4xNoDit(keyW, input, at: pos, baseCounter: self.chunkCounter, flags: self.flags, &cvs4)
        for k in 0..4 { self.chunkCounter +%= 1
            for i in 0..8 { curCv[i] = cvs4[k *% 8 +% i] }
            self.pushCv(curCv, state: &state) }
    }
    private mutating fun absorbBlock64(_ keyW: Span<u32>, _ input: Span<u8>, at pos: usize, state: inout Span<u32>, words: inout Span<u32>, st: inout Span<u32>, curCv: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires keyW.count >= 8 && state.count >= 448 && words.count >= 16 && st.count >= 16 && curCv.count >= 8 && pos <= 1_000_000_000 && pos + 64 <= input.count } {
        for i in 0..8 { curCv[i] = state[8 +% i] }
        for i in 0..16 { words[i] = Endian.loadLE32(input, at: pos +% i *% 4) }
        let bf: u32 = self.flags | (self.blocksCompressed == 0 ? 1 : 0) | (self.blocksCompressed == 15 ? 2 : 0)
        Blake3Core.compressNoDit(curCv, words, counter: self.chunkCounter, blockLen: 64, flags: bf, &st)
        if self.blocksCompressed == 15 {
            for i in 0..8 { curCv[i] = st[i] }
            self.chunkCounter +%= 1
            self.pushCv(curCv, state: &state)
            for i in 0..8 { state[8 +% i] = keyW[i] }
            self.blocksCompressed = 0
        } else {
            for i in 0..8 { state[8 +% i] = st[i] }
            self.blocksCompressed +%= 1
        }
    }
    private mutating fun flushPendingBlock(state: inout Span<u32>, _ buf: Span<u8>, words: inout Span<u32>, st: inout Span<u32>, curCv: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires state.count >= 448 && buf.count >= 64 && words.count >= 16 && st.count >= 16 && curCv.count >= 8 } {
        for i in 0..8 { curCv[i] = state[8 +% i] }
        for i in 0..16 { words[i] = Endian.loadLE32(buf, at: i *% 4) }
        Blake3Core.compressNoDit(curCv, words, counter: self.chunkCounter, blockLen: 64, flags: self.flags | (self.blocksCompressed == 0 ? 1 : 0), &st)
        for i in 0..8 { state[8 +% i] = st[i] }
        self.blocksCompressed +%= 1
        self.bufLen = 0
    }

    pub mutating fun update(_ input: Span<u8>, state: inout Span<u32>, buf: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires state.count >= 448 && buf.count >= 64 && input.count <= 1_000_000_000 } { self.updateCore(input, state: &state, buf: &buf) }

    private mutating fun updateCore(_ input: Span<u8>, state: inout Span<u32>, buf: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires state.count >= 448 && buf.count >= 64 && input.count <= 1_000_000_000 } {
        var pos: usize = 0
        let n: usize = input.count
        var words = Span<u32>(stack: 16)
        var st = Span<u32>(stack: 16)
        var curCv = Span<u32>(stack: 8)
        var keyW = Span<u32>(stack: 8)
        var cvs4 = Span<u32>(stack: 32)
        for i in 0..8 { keyW[i] = state[i] }
        while pos < n limit n invariant pos <= n {
            if self.blocksCompressed == 15 && self.bufLen == 64 { self.flushFullChunk(keyW, state: &state, buf, &words, &st, &curCv) }
            if self.blocksCompressed == 0 && self.bufLen == 0 && (n -% pos) > 4096 {
                self.compress4Chunks(keyW, input, at: pos, state: &state, &cvs4, &curCv)
                pos +%= 4096
            } else if self.bufLen == 0 && (n -% pos) > 64 {
                self.absorbBlock64(keyW, input, at: pos, state: &state, &words, &st, &curCv)
                pos +%= 64
            } else {
                if self.bufLen == 64 { self.flushPendingBlock(state: &state, buf, &words, &st, &curCv) }
                let space: usize = 64 -% self.bufLen
                let rem: usize = n -% pos
                let take: usize = rem < space ? rem : space
                for i in 0..take { buf[self.bufLen +% i] = input[pos +% i] }
                self.bufLen +%= take
                pos +%= take
            }
        }
        ConstantTime.wipe(&words)
        ConstantTime.wipe(&st)
        ConstantTime.wipe(&curCv)
        ConstantTime.wipe(&keyW)
        ConstantTime.wipe(&cvs4)
    }

    private fun finalizeMergeParents(_ keyW: Span<u32>, _ state: Span<u32>, curCv: inout Span<u32>, words: inout Span<u32>, st: inout Span<u32>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires keyW.count >= 8 && state.count >= 448 && curCv.count >= 8 && words.count >= 16 && st.count >= 16 && out.count <= 1_000_000_000 } {
        var idx: usize = self.cvStackLen
        while idx > 1 limit 54 {
            idx -%= 1
            let base: usize = 16 +% idx *% 8
            for i in 0..8 { words[i] = state[base +% i]
                words[8 +% i] = curCv[i] }
            Blake3Core.compressNoDit(keyW, words, counter: 0, blockLen: 64, flags: self.flags | 4, &st)
            for i in 0..8 { curCv[i] = st[i] }
        }
        for i in 0..8 { words[i] = state[16 +% i]
            words[8 +% i] = curCv[i] }
        Blake3Hasher.squeeze(keyW, words, 64, self.flags | 4, &out)
    }

    pub fun finalize(state: Span<u32>, buf: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires state.count >= 448 && buf.count >= 64 && out.count <= 1_000_000_000 } { self.finalizeCore(state: state, buf: buf, &out) }

    private fun finalizeCore(state: Span<u32>, buf: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires state.count >= 448 && buf.count >= 64 && out.count <= 1_000_000_000 } {
        var words = Span<u32>(stack: 16)
        var padded = Span<u8>(stack: 64)
        var keyW = Span<u32>(stack: 8)
        var curCv = Span<u32>(stack: 8)
        var st = Span<u32>(stack: 16)
        for i in 0..8 { keyW[i] = state[i]
            curCv[i] = state[8 +% i] }
        let bl: usize = self.bufLen <= 64 ? self.bufLen : 64
        for i in 0..bl { padded[i] = buf[i] }
        for i in bl..64 { padded[i] = 0 }
        for i in 0..16 { words[i] = Endian.loadLE32(padded, at: i *% 4) }
        let leafFlags: u32 = self.flags | (self.blocksCompressed == 0 ? 1 : 0) | 2
        if self.cvStackLen == 0 {
            Blake3Hasher.squeeze(curCv, words, bl as u32, leafFlags, &out)
        } else {
            Blake3Core.compressNoDit(curCv, words, counter: self.chunkCounter, blockLen: bl as u32, flags: leafFlags, &st)
            for i in 0..8 { curCv[i] = st[i] }
            self.finalizeMergeParents(keyW, state, &curCv, &words, &st, &out)
        }
        ConstantTime.wipe(&words)
        ConstantTime.wipe(&padded)
        ConstantTime.wipe(&keyW)
        ConstantTime.wipe(&curCv)
        ConstantTime.wipe(&st)
    }

    private static fun squeeze(_ rootCv: Span<u32>, _ rootWords: Span<u32>, _ rootLen: u32, _ rootFlags: u32, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires rootCv.count >= 8 && rootWords.count >= 16 && out.count <= 1_000_000_000 } {
        var st = Span<u32>(stack: 16)
        var blkBytes = Span<u8>(stack: 64)
        var outPos: usize = 0
        var outCtr: u64 = 0
        while outPos < out.count limit (out.count - outPos) invariant outPos <= out.count {
            Blake3Core.compressNoDit(rootCv, rootWords, counter: outCtr, blockLen: rootLen, flags: rootFlags | 8, &st)
            for i in 0..16 { let _e: usize = Endian.storeLE32(&blkBytes, at: i *% 4, st[i]) }
            let rem: usize = out.count -% outPos
            let take: usize = rem < 64 ? rem : 64
            for i in 0..take { out[outPos +% i] = blkBytes[i] }
            outPos +%= take
            outCtr +%= 1
        }
        ConstantTime.wipe(&st)
        ConstantTime.wipe(&blkBytes)
    }

    pub fun finalizeDigest(state: Span<u32>, buf: Span<u8>) -> Digest32
    spec { effects constant_time, no_alloc, no_recursion; requires state.count >= 448 && buf.count >= 64 } {
        var out = Span<u8>(stack: 32)
        self.finalize(state: state, buf: buf, &out)
        let d: Digest32 = Digest32.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }
}

suite "Official BLAKE3 Test Vectors, 8-Chunk SIMD Parity & Streaming Equivalence" {
    test "BLAKE3 official test vectors for len = 0..5120 and 8K/16K/24K/64K streaming parity" {
        var buf = Span<u8>(heap: 65536)
        for i in 0..65536 { buf[i] = (i % 251) as u8 }
        let lens: Span<usize> = [0, 1, 63, 64, 65, 1023, 1024, 1025, 2048, 4096, 4097, 5120]
        let exp0: Span<u8> = [0xaf, 0x2d, 0xe9, 0x4e, 0xde, 0x10, 0x42, 0xd0, 0xe7, 0x01, 0x9b, 0x9c]
        let exp1: Span<u8> = [0x13, 0x3a, 0xbc, 0xed, 0x1e, 0x10, 0x21, 0x02, 0x76, 0x50, 0x40, 0xad]
        let exp30: Span<u8> = [0x32, 0xe2, 0xdb, 0x1b, 0x3d, 0xbd, 0x5a, 0x84, 0xa2, 0xe9, 0xb9, 0x58]
        let exp31: Span<u8> = [0x62, 0x13, 0x7b, 0x98, 0xee, 0x11, 0xf7, 0x44, 0x4a, 0x69, 0x95, 0x33]
        var out = Span<u8>(stack: 32)
        for k in 0..12 {
            Blake3.hash(buf[0..lens[k]], &out)
            expect(out[0] == exp0[k] && out[1] == exp1[k] && out[30] == exp30[k] && out[31] == exp31[k])
        }
        var state = Span<u32>(stack: 448)
        var sBuf = Span<u8>(stack: 64)
        var refOut = Span<u8>(stack: 32)
        for sz in [8192, 16384, 24576, 65536] {
            Blake3.hash(buf[0..sz], &out)
            var sh: Blake3Hasher = Blake3Hasher.create(&state)
            sh.update(buf[0..sz], state: &state, buf: &sBuf)
            sh.finalize(state: state, buf: sBuf, &refOut)
            expect(ConstantTime.equalBytes(out, refOut))
        }
    }

    test "BLAKE3 keyedHash, deriveKey & streaming Blake3Hasher match official vectors across chunk boundaries" {
        let key: Span<u8> = b"whats the Elvish word for friend"
        let ctx: Span<u8> = b"BLAKE3 2019-12-27 16:29:52 test vectors context"
        var buf = Span<u8>(heap: 4097)
        for i in 0..4097 { buf[i] = (i % 251) as u8 }
        let kl: Span<usize> = [0, 64, 4096]
        let k0: Span<u8> = [0x92, 0xba, 0xbe]
        let k31: Span<u8> = [0x26, 0xe6, 0xc0]
        let d0: Span<u8> = [0x2c, 0xa5, 0x1e]
        let d31: Span<u8> = [0x7d, 0x3e, 0xb9]
        var out = Span<u8>(stack: 32)
        for i in 0..3 {
            Blake3.keyedHash(key, buf[0..kl[i]], &out)
            expect(out[0] == k0[i] && out[31] == k31[i])
            Blake3.deriveKey(ctx, buf[0..kl[i]], &out)
            expect(out[0] == d0[i] && out[31] == d31[i])
        }
        var state = Span<u32>(stack: 448)
        var sBuf = Span<u8>(stack: 64)
        var h: Blake3Hasher = Blake3Hasher.create(&state)
        h.update(buf[0..17], state: &state, buf: &sBuf)
        h.update(buf[17..1040], state: &state, buf: &sBuf)
        h.update(buf[1040..4097], state: &state, buf: &sBuf)
        expect(h.finalizeDigest(state: state, buf: sBuf).constantTimeEquals(Blake3.hash(buf[0..4097])))
        var hk: Blake3Hasher = Blake3Hasher.createKeyed(key, state: &state)
        hk.update(buf[0..64], state: &state, buf: &sBuf)
        var hkOut = Span<u8>(stack: 32)
        hk.finalize(state: state, buf: sBuf, &hkOut)
        Blake3.keyedHash(key, buf[0..64], &out)
        expect(ConstantTime.equalBytes(hkOut, out))
        var hd: Blake3Hasher = Blake3Hasher.createDeriveKey(ctx, state: &state)
        hd.update(buf[0..64], state: &state, buf: &sBuf)
        hd.finalize(state: state, buf: sBuf, &hkOut)
        Blake3.deriveKey(ctx, buf[0..64], &out)
        expect(ConstantTime.equalBytes(hkOut, out))
    }
}
