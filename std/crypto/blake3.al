/// Official BLAKE3 cryptographic hash function (`proven`, `constant_time`, zero heap, single-proxy
/// `@target(neon|avx2|avx512|scalar)` 4-chunk parallel `Simd4<u32>` SOA compression).
///
/// Supports default hashing (`hash`, `digest`, arbitrary XOF output lengths), keyed MAC (`keyedHash`),
/// domain-separated key derivation (`deriveKey`), and zero-allocation streaming (`Blake3Hasher`).
///
/// ```al
/// var out = Span<u8>(stack: 32)
/// Blake3.hash(b"", &out)
/// expect(out[0] == 0xaf && out[1] == 0x13 && out[31] == 0x62)
/// ```
proven mod al.std.crypto.blake3

use al.std.core.endian
use al.std.crypto.blake3_simd
use al.std.crypto.constant_time
use al.std.crypto.protocols
use al.std.crypto.sha256

/// Official BLAKE3 cryptographic hash, keyed MAC, KDF, and XOF (`effects constant_time, no_alloc, no_recursion`).
pub struct Blake3: CryptographicHash, Sendable {
    /// Default BLAKE3 digest length (`32` bytes = 256 bits).
    pub static var digestByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// BLAKE3 compression block length (`64` bytes).
    pub static var blockByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    /// BLAKE3 Merkle tree leaf chunk length (`1024` bytes = 16 blocks).
    pub static var chunkByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 1024 } { 1024 }
    /// Required word count for caller-owned `Blake3Hasher` state (`448` `u32`s = key[8] + chunkCV[8] + stack[54*8]).
    pub static var hasherStateWords: usize spec { effects no_alloc, no_recursion; ensures result == 448 } { 448 }

    /// Core BLAKE3 7-round compression producing 16 output words in `outState[0..16)`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun compress(
        _ cv: Span<u32>, _ blockWords: Span<u32>, counter: u64, blockLen: u32, flags: u32, outState: inout Span<u32>
    )
    spec { effects constant_time, no_alloc, no_recursion; requires cv.count >= 8 && blockWords.count >= 16 && outState.count >= 16 } {
        Blake3Core.compress(cv, blockWords, counter: counter, blockLen: blockLen, flags: flags, &outState)
    }

    /// Portable scalar 4-chunk compression reference (also used for differential verification).
    pub static fun compress4xScalar(
        _ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, baseCounter: u64, flags: u32, cvsOut: inout Span<u32>
    )
    spec { effects constant_time, no_alloc, no_recursion; requires keyWords.count >= 8 && cvsOut.count >= 32 && startOff <= 1_000_000_000 && startOff + 4096 <= data.count } {
        Blake3Core.compress4xScalar(keyWords, data, at: startOff, baseCounter: baseCounter, flags: flags, &cvsOut)
    }

    /// Single-proxy ARM64 NEON 4-chunk parallel BLAKE3 compression (`Simd4<u32>` SOA).
    pub @target(neon) static fun compress4x(
        _ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, baseCounter: u64, flags: u32, cvsOut: inout Span<u32>
    )
    spec { effects constant_time, no_alloc, no_recursion; requires keyWords.count >= 8 && cvsOut.count >= 32 && startOff <= 1_000_000_000 && startOff + 4096 <= data.count } {
        Blake3Core.compress4xSimd4(keyWords, data, at: startOff, baseCounter: baseCounter, flags: flags, &cvsOut)
    }

    /// Single-proxy x86-64 AVX2 4-chunk parallel BLAKE3 compression (`Simd4<u32>` SOA).
    pub @target(avx2) static fun compress4x(
        _ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, baseCounter: u64, flags: u32, cvsOut: inout Span<u32>
    )
    spec { effects constant_time, no_alloc, no_recursion; requires keyWords.count >= 8 && cvsOut.count >= 32 && startOff <= 1_000_000_000 && startOff + 4096 <= data.count } {
        Blake3Core.compress4xSimd4(keyWords, data, at: startOff, baseCounter: baseCounter, flags: flags, &cvsOut)
    }

    /// Single-proxy x86-64 AVX-512 4-chunk parallel BLAKE3 compression (`Simd4<u32>` SOA).
    pub @target(avx512) static fun compress4x(
        _ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, baseCounter: u64, flags: u32, cvsOut: inout Span<u32>
    )
    spec { effects constant_time, no_alloc, no_recursion; requires keyWords.count >= 8 && cvsOut.count >= 32 && startOff <= 1_000_000_000 && startOff + 4096 <= data.count } {
        Blake3Core.compress4xSimd4(keyWords, data, at: startOff, baseCounter: baseCounter, flags: flags, &cvsOut)
    }

    /// Single-proxy portable scalar fallback for 4-chunk BLAKE3 compression.
    pub @target(scalar) static fun compress4x(
        _ keyWords: Span<u32>, _ data: Span<u8>, at startOff: usize, baseCounter: u64, flags: u32, cvsOut: inout Span<u32>
    )
    spec { effects constant_time, no_alloc, no_recursion; requires keyWords.count >= 8 && cvsOut.count >= 32 && startOff <= 1_000_000_000 && startOff + 4096 <= data.count } {
        Blake3Core.compress4xScalar(keyWords, data, at: startOff, baseCounter: baseCounter, flags: flags, &cvsOut)
    }

    private static fun hashInternal(_ keyWords: Span<u32>, flags: u32, _ data: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires keyWords.count >= 8 && data.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        var state = Span<u32>(stack: 448)
        var buf = Span<u8>(stack: 64)
        for i in 0..8 {
            state[i] = keyWords[i]
            state[8 +% i] = keyWords[i]
        }
        var h = Blake3Hasher(chunkCounter: 0, flags: flags, cvStackLen: 0, blocksCompressed: 0, bufLen: 0)
        h.update(data, state: &state, buf: &buf)
        h.finalize(state: state, buf: buf, &out)
        ConstantTime.wipe(&state)
        ConstantTime.wipe(&buf)
    }

    /// Computes official BLAKE3 hash/XOF of `data` into `out[0..out.count)` (`32` bytes default, arbitrary XOF length).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hash(_ data: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires data.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        var ivWords = Span<u32>(stack: 8)
        for i in 0..8 { ivWords[i] = Blake3Core.iv(i) }
        Blake3.hashInternal(ivWords, flags: 0, data, &out)
    }

    /// Buffer-free official BLAKE3-256 returning a 32-byte `Digest32` value struct (0 heap allocs!).
    /// Enables 1-line chained `Blake3.hashDigest(b"abc").toHexString()`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hashDigest(_ msg: Span<u8>) -> Digest32
    spec { effects constant_time, no_alloc, no_recursion; requires msg.count <= 1_000_000_000 } {
        var out = Span<u8>(stack: 32)
        Blake3.hash(msg, &out)
        let d: Digest32 = Digest32.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }

    /// Buffer-free official BLAKE3-256 alias returning a 32-byte `Digest32` value struct (0 heap allocs!).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hash(_ data: Span<u8>) -> Digest32
    spec { effects constant_time, no_alloc, no_recursion; requires data.count <= 1_000_000_000 } {
        Blake3.hashDigest(data)
    }

    /// `CryptographicHash.digest`: official BLAKE3-256 32-byte digest (`out.count >= 32`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun digest(_ message: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires message.count <= 1_000_000_000 && out.count >= 32 } {
        var out32 = Span<u8>(stack: 32)
        Blake3.hash(message, &out32)
        for i in 0..32 { out[i] = out32[i] }
        ConstantTime.wipe(&out32)
    }

    /// Official BLAKE3 keyed MAC (`key32.count >= 32`) into `out[0..out.count)`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun keyedHash(_ key32: Span<u8>, _ data: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires key32.count >= 32 && data.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        var keyWords = Span<u32>(stack: 8)
        for i in 0..8 { keyWords[i] = Endian.loadLE32(key32, at: i *% 4) }
        Blake3.hashInternal(keyWords, flags: 16, data, &out)
        ConstantTime.wipe(&keyWords)
    }

    /// Buffer-free official BLAKE3-256 keyed MAC (`key.count >= 32`) returning a 32-byte `Digest32` value struct (0 heap allocs!).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun keyedHashDigest(key: Span<u8>, _ msg: Span<u8>) -> Digest32
    spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && msg.count <= 1_000_000_000 } {
        var out = Span<u8>(stack: 32)
        Blake3.keyedHash(key, msg, &out)
        let d: Digest32 = Digest32.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }

    /// Official BLAKE3 key derivation (`deriveKey(context, keyMaterial)`) into `out[0..out.count)`.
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

    /// Initializes a default BLAKE3 streaming hasher in `state[0..448)`.
    pub static fun create(state: inout Span<u32>) -> Blake3Hasher
    spec { effects constant_time, no_alloc, no_recursion; requires state.count >= 448 } {
        for i in 0..8 {
            let v: u32 = Blake3Core.iv(i)
            state[i] = v
            state[8 +% i] = v
        }
        Blake3Hasher(chunkCounter: 0, flags: 0, cvStackLen: 0, blocksCompressed: 0, bufLen: 0)
    }

    /// Initializes a keyed BLAKE3 streaming hasher (`key32.count >= 32`) in `state[0..448)`.
    pub static fun createKeyed(_ key32: Span<u8>, state: inout Span<u32>) -> Blake3Hasher
    spec { effects constant_time, no_alloc, no_recursion; requires key32.count >= 32 && state.count >= 448 } {
        for i in 0..8 {
            let v: u32 = Endian.loadLE32(key32, at: i *% 4)
            state[i] = v
            state[8 +% i] = v
        }
        Blake3Hasher(chunkCounter: 0, flags: 16, cvStackLen: 0, blocksCompressed: 0, bufLen: 0)
    }

    /// Initializes a derive-key BLAKE3 streaming hasher for `context` in `state[0..448)`.
    pub static fun createDeriveKey(_ context: Span<u8>, state: inout Span<u32>) -> Blake3Hasher
    spec { effects constant_time, no_alloc, no_recursion; requires context.count <= 1_000_000_000 && state.count >= 448 } {
        var ctxOut = Span<u8>(stack: 32)
        var cHasher: Blake3Hasher = Blake3Hasher.create(&state)
        cHasher.flags = 32
        var cBuf = Span<u8>(stack: 64)
        cHasher.update(context, state: &state, buf: &cBuf)
        cHasher.finalize(state: state, buf: cBuf, &ctxOut)
        for i in 0..8 {
            let v: u32 = Endian.loadLE32(ctxOut, at: i *% 4)
            state[i] = v
            state[8 +% i] = v
        }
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
        for i in 0..8 {
            cur[i] = cv[i]
            keyW[i] = state[i]
        }
        var tc: u64 = self.chunkCounter
        while (tc & 1) == 0 && self.cvStackLen > 0 limit 54 {
            self.cvStackLen -%= 1
            let base: usize = 16 +% self.cvStackLen *% 8
            for i in 0..8 {
                pair[i] = state[base +% i]
                pair[8 +% i] = cur[i]
            }
            Blake3.compress(keyW, pair, counter: 0, blockLen: 64, flags: self.flags | 4, &st)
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

    private mutating fun flushFullChunk(
        _ keyW: Span<u32>, state: inout Span<u32>, _ buf: Span<u8>,
        words: inout Span<u32>, st: inout Span<u32>, curCv: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires keyW.count >= 8 && state.count >= 448 && buf.count >= 64 && words.count >= 16 && st.count >= 16 && curCv.count >= 8 } {
        for i in 0..8 { curCv[i] = state[8 +% i] }
        for i in 0..16 { words[i] = Endian.loadLE32(buf, at: i *% 4) }
        Blake3.compress(curCv, words, counter: self.chunkCounter, blockLen: 64, flags: self.flags | 2, &st)
        for i in 0..8 { curCv[i] = st[i] }
        self.chunkCounter +%= 1
        self.pushCv(curCv, state: &state)
        for i in 0..8 { state[8 +% i] = keyW[i] }
        self.blocksCompressed = 0
        self.bufLen = 0
    }

    private mutating fun compress4Chunks(
        _ keyW: Span<u32>, _ input: Span<u8>, at pos: usize, state: inout Span<u32>,
        cvs4: inout Span<u32>, curCv: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires keyW.count >= 8 && state.count >= 448 && cvs4.count >= 32 && curCv.count >= 8 && pos <= 1_000_000_000 && pos + 4096 <= input.count } {
        Blake3.compress4x(keyW, input, at: pos, baseCounter: self.chunkCounter, flags: self.flags, &cvs4)
        for k in 0..4 {
            self.chunkCounter +%= 1
            for i in 0..8 { curCv[i] = cvs4[k *% 8 +% i] }
            self.pushCv(curCv, state: &state)
        }
    }

    private mutating fun flushPendingBlock(
        state: inout Span<u32>, _ buf: Span<u8>,
        words: inout Span<u32>, st: inout Span<u32>, curCv: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires state.count >= 448 && buf.count >= 64 && words.count >= 16 && st.count >= 16 && curCv.count >= 8 } {
        for i in 0..8 { curCv[i] = state[8 +% i] }
        for i in 0..16 { words[i] = Endian.loadLE32(buf, at: i *% 4) }
        let bf: u32 = self.flags | (self.blocksCompressed == 0 ? 1 : 0)
        Blake3.compress(curCv, words, counter: self.chunkCounter, blockLen: 64, flags: bf, &st)
        for i in 0..8 { state[8 +% i] = st[i] }
        self.blocksCompressed +%= 1
        self.bufLen = 0
    }

    /// Streams arbitrary-length `input` bytes into this hasher (uses 4-chunk `Blake3.compress4x` when aligned).
    pub mutating fun update(_ input: Span<u8>, state: inout Span<u32>, buf: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires state.count >= 448 && buf.count >= 64 && input.count <= 1_000_000_000 } {
        var pos: usize = 0
        let n: usize = input.count
        var words = Span<u32>(stack: 16)
        var st = Span<u32>(stack: 16)
        var curCv = Span<u32>(stack: 8)
        var keyW = Span<u32>(stack: 8)
        var cvs4 = Span<u32>(stack: 32)
        for i in 0..8 { keyW[i] = state[i] }
        while pos < n limit n invariant pos <= n {
            if self.blocksCompressed == 15 && self.bufLen == 64 {
                self.flushFullChunk(keyW, state: &state, buf, &words, &st, &curCv)
            }
            if self.blocksCompressed == 0 && self.bufLen == 0 && (n -% pos) > 4096 {
                self.compress4Chunks(keyW, input, at: pos, state: &state, &cvs4, &curCv)
                pos +%= 4096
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

    private fun finalizeMergeParents(
        _ keyW: Span<u32>, _ state: Span<u32>,
        curCv: inout Span<u32>, words: inout Span<u32>, st: inout Span<u32>, out: inout Span<u8>
    )
    spec { effects no_alloc, no_recursion; requires keyW.count >= 8 && state.count >= 448 && curCv.count >= 8 && words.count >= 16 && st.count >= 16 && out.count <= 1_000_000_000 } {
        var idx: usize = self.cvStackLen
        while idx > 1 limit 54 {
            idx -%= 1
            let base: usize = 16 +% idx *% 8
            for i in 0..8 {
                words[i] = state[base +% i]
                words[8 +% i] = curCv[i]
            }
            Blake3.compress(keyW, words, counter: 0, blockLen: 64, flags: self.flags | 4, &st)
            for i in 0..8 { curCv[i] = st[i] }
        }
        for i in 0..8 {
            words[i] = state[16 +% i]
            words[8 +% i] = curCv[i]
        }
        Blake3Hasher.squeeze(keyW, words, 64, self.flags | 4, &out)
    }

    /// Finalizes the streaming hasher without mutating its state, writing `out.count` XOF/digest bytes.
    pub fun finalize(state: Span<u32>, buf: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires state.count >= 448 && buf.count >= 64 && out.count <= 1_000_000_000 } {
        var words = Span<u32>(stack: 16)
        var padded = Span<u8>(stack: 64)
        var keyW = Span<u32>(stack: 8)
        var curCv = Span<u32>(stack: 8)
        var st = Span<u32>(stack: 16)
        for i in 0..8 {
            keyW[i] = state[i]
            curCv[i] = state[8 +% i]
        }
        let bl: usize = self.bufLen <= 64 ? self.bufLen : 64
        for i in 0..bl { padded[i] = buf[i] }
        for i in bl..64 { padded[i] = 0 }
        for i in 0..16 { words[i] = Endian.loadLE32(padded, at: i *% 4) }
        let leafFlags: u32 = self.flags | (self.blocksCompressed == 0 ? 1 : 0) | 2
        if self.cvStackLen == 0 {
            Blake3Hasher.squeeze(curCv, words, bl as u32, leafFlags, &out)
        } else {
            Blake3.compress(curCv, words, counter: self.chunkCounter, blockLen: bl as u32, flags: leafFlags, &st)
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
            Blake3.compress(rootCv, rootWords, counter: outCtr, blockLen: rootLen, flags: rootFlags | 8, &st)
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

    /// Finalizes the streaming hasher into a 32-byte `Digest32` value struct (0 heap allocs!).
    pub fun finalizeDigest(state: Span<u32>, buf: Span<u8>) -> Digest32
    spec { effects constant_time, no_alloc, no_recursion; requires state.count >= 448 && buf.count >= 64 } {
        var out = Span<u8>(stack: 32)
        self.finalize(state: state, buf: buf, &out)
        let d: Digest32 = Digest32.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }
}

suite "Official BLAKE3 Test Vectors, 4-Chunk SIMD Parity & Streaming Equivalence" {
    test "BLAKE3 official test vectors for len = 0, 1, 63, 64, 65, 1023, 1024, 1025, 2048, 4096, 4097, 5120" {
        var buf = Span<u8>(heap: 5120)
        for i in 0..5120 { buf[i] = (i % 251) as u8 }
        var out = Span<u8>(stack: 32)
        Blake3.hash(buf[0..0], &out)
        expect(out[0] == 0xaf && out[1] == 0x13 && out[2] == 0x49 && out[3] == 0xb9 && out[30] == 0x32 && out[31] == 0x62)
        Blake3.hash(buf[0..1], &out)
        expect(out[0] == 0x2d && out[1] == 0x3a && out[2] == 0xde && out[3] == 0xdf && out[30] == 0xe2 && out[31] == 0x13)
        Blake3.hash(buf[0..63], &out)
        expect(out[0] == 0xe9 && out[1] == 0xbc && out[2] == 0x37 && out[3] == 0xa5 && out[30] == 0xdb && out[31] == 0x7b)
        Blake3.hash(buf[0..64], &out)
        expect(out[0] == 0x4e && out[1] == 0xed && out[2] == 0x71 && out[3] == 0x41 && out[30] == 0x1b && out[31] == 0x98)
        Blake3.hash(buf[0..65], &out)
        expect(out[0] == 0xde && out[1] == 0x1e && out[2] == 0x5f && out[3] == 0xa0 && out[30] == 0x3d && out[31] == 0xee)
        Blake3.hash(buf[0..1023], &out)
        expect(out[0] == 0x10 && out[1] == 0x10 && out[2] == 0x89 && out[3] == 0x70 && out[30] == 0xbd && out[31] == 0x11)
        Blake3.hash(buf[0..1024], &out)
        expect(out[0] == 0x42 && out[1] == 0x21 && out[2] == 0x47 && out[3] == 0x39 && out[30] == 0x5a && out[31] == 0xf7)
        Blake3.hash(buf[0..1025], &out)
        expect(out[0] == 0xd0 && out[1] == 0x02 && out[2] == 0x78 && out[3] == 0xae && out[30] == 0x84 && out[31] == 0x44)
        Blake3.hash(buf[0..2048], &out)
        expect(out[0] == 0xe7 && out[1] == 0x76 && out[2] == 0xb6 && out[3] == 0x02 && out[30] == 0xa2 && out[31] == 0x4a)
        Blake3.hash(buf[0..4096], &out)
        expect(out[0] == 0x01 && out[1] == 0x50 && out[2] == 0x94 && out[3] == 0x01 && out[30] == 0xe9 && out[31] == 0x69)
        Blake3.hash(buf[0..4097], &out)
        expect(out[0] == 0x9b && out[1] == 0x40 && out[2] == 0x52 && out[3] == 0xb3 && out[30] == 0xb9 && out[31] == 0x95)
        Blake3.hash(buf[0..5120], &out)
        expect(out[0] == 0x9c && out[1] == 0xad && out[2] == 0xc1 && out[3] == 0x5f && out[30] == 0x58 && out[31] == 0x33)
        var keyW = Span<u32>(stack: 8)
        for i in 0..8 { keyW[i] = Blake3Core.iv(i) }
        var cvsSimd = Span<u32>(stack: 32)
        var cvsRef = Span<u32>(stack: 32)
        Blake3.compress4x(keyW, buf, at: 0, baseCounter: 0, flags: 0, &cvsSimd)
        Blake3.compress4xScalar(keyW, buf, at: 0, baseCounter: 0, flags: 0, &cvsRef)
        for i in 0..32 { expect(cvsSimd[i] == cvsRef[i]) }
    }

    test "BLAKE3 keyedHash, deriveKey & streaming Blake3Hasher match official vectors across chunk boundaries" {
        let key: Span<u8> = b"whats the Elvish word for friend"
        let ctx: Span<u8> = b"BLAKE3 2019-12-27 16:29:52 test vectors context"
        var buf = Span<u8>(heap: 4097)
        for i in 0..4097 { buf[i] = (i % 251) as u8 }
        var out = Span<u8>(stack: 32)
        Blake3.keyedHash(key, buf[0..0], &out)
        expect(out[0] == 0x92 && out[1] == 0xb2 && out[30] == 0x0d && out[31] == 0x26)
        Blake3.keyedHash(key, buf[0..64], &out)
        expect(out[0] == 0xba && out[1] == 0x8c && out[30] == 0xb7 && out[31] == 0xe6)
        Blake3.keyedHash(key, buf[0..4096], &out)
        expect(out[0] == 0xbe && out[1] == 0xfc && out[30] == 0xbf && out[31] == 0xc0)
        Blake3.deriveKey(ctx, buf[0..0], &out)
        expect(out[0] == 0x2c && out[1] == 0xc3 && out[30] == 0x0d && out[31] == 0x7d)
        Blake3.deriveKey(ctx, buf[0..64], &out)
        expect(out[0] == 0xa5 && out[1] == 0xc4 && out[30] == 0xf7 && out[31] == 0x3e)
        Blake3.deriveKey(ctx, buf[0..4096], &out)
        expect(out[0] == 0x1e && out[1] == 0x0d && out[30] == 0x25 && out[31] == 0xb9)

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
        var hdOut = Span<u8>(stack: 32)
        hd.finalize(state: state, buf: sBuf, &hdOut)
        Blake3.deriveKey(ctx, buf[0..64], &out)
        expect(ConstantTime.equalBytes(hdOut, out))
    }
}
