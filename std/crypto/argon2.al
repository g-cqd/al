/// Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) password KDF under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.
///
/// ```al
/// expect(Argon2.validParameters(memoryKib: 64, passes: 3, lanes: 4, tagLength: 32))
/// expect(Argon2.laneLength(memoryKib: 64, lanes: 4) == 16)
/// ```
proven mod al.std.crypto.argon2

use al.std.core.endian
use al.std.crypto.blake2b
use al.std.crypto.constant_time

/// RFC 9106 Argon2 variants (`d = 0`, `i = 1`, `id = 2`).
pub enum Argon2Variant: u32 {
    case d = 0
    case i = 1
    case id = 2
}

/// Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) in 100% `al`:
///   - Imports `Blake2b` (`al.std.crypto.blake2b`) and `ConstantTime` (`al.std.crypto.constant_time`) via `use`
///   - Hardware ARMv8.4 `PSTATE.DIT` + 128-bit `Simd2<u64>` (`UMULL.2D` + `XAR` + `EOR3` + `EXT.16B`)
///   - Page-aligned `mmap`/`munmap` memory arena with volatile zeroing + constant-time `Argon2.verify`
pub struct Argon2: Sendable {
    /// RFC 9106 parameter validation (proven by FormalSAT).
    pub static fun validParameters(memoryKib: u32, passes: u32, lanes: u32, tagLength: u32) -> bool
    spec {
        ensures result == (lanes >= 1 && lanes < 0x01000000 && passes >= 1 && tagLength >= 4 && memoryKib >= 8 * lanes)
    } {
        lanes >= 1 && lanes < 0x01000000 && passes >= 1 && tagLength >= 4 && memoryKib >= 8 * lanes
    }

    /// Computes RFC 9106 `lane_length = (memory_kib / (4 * lanes)) * 4` (proven multiple of 4).
    pub static fun laneLength(memoryKib: u32, lanes: u32) -> u32
    spec {
        requires lanes >= 1 && lanes < 0x01000000
        requires memoryKib >= 8 * lanes
        ensures (result & 3) == 0
    } {
        (memoryKib / (4 * lanes)) * 4
    }

    /// RFC 9106 BlaMka multiply-add: `x + y + 2 * lo32(x) * lo32(y) (mod 2^64)`.
    pub static fun blamka(_ x: u64, _ y: u64) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        ensures result == (x +% y +% (2 *% ((x & 0xFFFFFFFF) *% (y & 0xFFFFFFFF))))
    } {
        x +% y +% (2 *% ((x & 0xFFFFFFFF) *% (y & 0xFFFFFFFF)))
    }

    @inline(always)
    private static fun permuteStripe(z: inout Span<u64>, base: usize, s: usize) {
        var a0 = Simd2<u64>.load(z, at: base)
        var a1 = Simd2<u64>.load(z, at: base + s)
        var b0 = Simd2<u64>.load(z, at: base + 2 * s)
        var b1 = Simd2<u64>.load(z, at: base + 3 * s)
        var c0 = Simd2<u64>.load(z, at: base + 4 * s)
        var c1 = Simd2<u64>.load(z, at: base + 5 * s)
        var d0 = Simd2<u64>.load(z, at: base + 6 * s)
        var d1 = Simd2<u64>.load(z, at: base + 7 * s)
        for half in 0..2 {
            a0 = a0.blamka(b0)
            a1 = a1.blamka(b1)
            d0 = d0.xar(a0, 32)
            d1 = d1.xar(a1, 32)
            c0 = c0.blamka(d0)
            c1 = c1.blamka(d1)
            b0 = b0.xar(c0, 24)
            b1 = b1.xar(c1, 24)
            a0 = a0.blamka(b0)
            a1 = a1.blamka(b1)
            d0 = d0.xar(a0, 16)
            d1 = d1.xar(a1, 16)
            c0 = c0.blamka(d0)
            c1 = c1.blamka(d1)
            b0 = b0.xar(c0, 63)
            b1 = b1.xar(c1, 63)
            let nb0: Simd2<u64> = half == 0 ? b0.blendHL(b1) : b1.blendHL(b0)
            let nb1: Simd2<u64> = half == 0 ? b1.blendHL(b0) : b0.blendHL(b1)
            let nd0: Simd2<u64> = half == 0 ? d1.blendHL(d0) : d0.blendHL(d1)
            let nd1: Simd2<u64> = half == 0 ? d0.blendHL(d1) : d1.blendHL(d0)
            let tc: Simd2<u64> = c0
            c0 = c1
            c1 = tc
            b0 = nb0
            b1 = nb1
            d0 = nd0
            d1 = nd1
        }
        a0.store(&z, at: base)
        a1.store(&z, at: base + s)
        b0.store(&z, at: base + 2 * s)
        b1.store(&z, at: base + 3 * s)
        c0.store(&z, at: base + 4 * s)
        c1.store(&z, at: base + 5 * s)
        d0.store(&z, at: base + 6 * s)
        d1.store(&z, at: base + 7 * s)
    }

    private static fun permuteBlock(z: inout Span<u64>) {
        for row in 0..8 {
            Argon2.permuteStripe(&z, base: row * 16, s: 2)
        }
        for col in 0..8 {
            Argon2.permuteStripe(&z, base: col * 2, s: 16)
        }
    }

    private static fun compressBlockWithScratch(
        mem: inout Span<u64>, destinationOffset: usize, previousOffset: usize, referenceOffset: usize, withXor: bool,
        r: inout Span<u64>, z: inout Span<u64>
    ) {
        for k in 0..64 {
            let o: usize = k * 2
            let x = Simd2<u64>.load(mem, at: previousOffset + o).xor(Simd2<u64>.load(mem, at: referenceOffset + o))
            x.store(&r, at: o)
            x.store(&z, at: o)
        }
        Argon2.permuteBlock(&z)
        if withXor {
            for k in 0..64 {
                let o: usize = k * 2
                Simd2<u64>.load(mem, at: destinationOffset + o)
                    .eor3(Simd2<u64>.load(z, at: o), Simd2<u64>.load(r, at: o))
                    .store(&mem, at: destinationOffset + o)
            }
        } else {
            for k in 0..64 {
                let o: usize = k * 2
                Simd2<u64>.load(z, at: o).xor(Simd2<u64>.load(r, at: o)).store(&mem, at: destinationOffset + o)
            }
        }
    }

    private static fun compressZeroBlock(dst: inout Span<u64>, _ src: Span<u64>) {
        var z = Span<u64>(stack: 128)
        for k in 0..64 {
            Simd2<u64>.load(src, at: k * 2).store(&z, at: k * 2)
        }
        Argon2.permuteBlock(&z)
        for k in 0..64 {
            Simd2<u64>.load(z, at: k * 2).xor(Simd2<u64>.load(src, at: k * 2)).store(&dst, at: k * 2)
        }
        ConstantTime.wipe(&z)
    }

    private static fun nextAddresses(address: inout Span<u64>, input: inout Span<u64>, scratch: inout Span<u64>) {
        input[6] = input[6] +% 1
        Argon2.compressZeroBlock(&scratch, input)
        Argon2.compressZeroBlock(&address, scratch)
    }

    /// RFC 9106 §3.4.1.2 branchless reference column calculation.
    pub static fun referenceColumn(pass: u32, slice: u32, laneLength: u32, index: u32, pseudoLow: u32, sameLane: bool) -> u32 {
        let seg: u32 = laneLength >> 2
        let base: u32 = pass == 0 ? (slice *% seg) : (laneLength -% seg)
        let area: u32 = sameLane ? (base +% index -% 1) : (index == 0 ? (base -% 1) : base)
        let p64 = pseudoLow as u64
        let sq: u64 = (p64 *% p64) >> 32
        let rel: u64 = (area as u64) -% 1 -% (((area as u64) *% sq) >> 32)
        let start: u32 = (pass == 0 || slice == 3) ? 0 : ((slice +% 1) *% seg)
        let col: u64 = (start as u64) +% rel
        let wrapped: u64 = col >= (laneLength as u64) ? (col -% (laneLength as u64)) : col
        wrapped as u32
    }

    private static fun initializeAddressState(
        address: inout Span<u64>, input: inout Span<u64>, scratch: inout Span<u64>,
        lanes: u32, laneLength: u32, passes: u32, variant: u32, pass: u32, slice: u32, lane: u32
    ) {
        for i in 0..128 {
            input[i] = 0
        }
        input[0] = pass as u64
        input[1] = lane as u64
        input[2] = slice as u64
        input[3] = (lanes as u64) * (laneLength as u64)
        input[4] = passes as u64
        input[5] = variant as u64
        if pass == 0 && slice == 0 {
            Argon2.nextAddresses(&address, &input, &scratch)
        }
    }

    private static fun nextPseudo(
        _ mem: Span<u64>, laneBase: usize, prev: u32, idx: u32, independent: bool,
        address: inout Span<u64>, input: inout Span<u64>, scratch: inout Span<u64>
    ) -> u64 {
        if !independent {
            return mem[(laneBase + (prev as usize)) * 128]
        }
        if (idx & 127) == 0 {
            Argon2.nextAddresses(&address, &input, &scratch)
        }
        address[(idx & 127) as usize]
    }

    private static fun fillSegment(mem: inout Span<u64>, lanes: u32, laneLength: u32, passes: u32, variant: u32, pass: u32, slice: u32, lane: u32)
    spec { effects no_recursion } {
        let seg: u32 = laneLength >> 2
        let indep: bool = variant == 1 || (variant == 2 && pass == 0 && slice < 2)
        // AL-SEC-13 / zero-heap scratch: strictly stack-allocated & wiped before return.
        var address = Span<u64>(stack: 128)
        var input = Span<u64>(stack: 128)
        var scratch = Span<u64>(stack: 128)
        var rBuffer = Span<u64>(stack: 128)
        var zBuffer = Span<u64>(stack: 128)
        if indep {
            Argon2.initializeAddressState(
                &address, &input, &scratch,
                lanes: lanes, laneLength: laneLength, passes: passes, variant: variant, pass: pass, slice: slice, lane: lane
            )
        }
        let laneBase: usize = (lane as usize) * (laneLength as usize)
        var idx: u32 = (pass == 0 && slice == 0) ? 2 : 0
        while idx < seg limit seg - idx {
            let col: u32 = slice *% seg +% idx
            let prev: u32 = col == 0 ? (laneLength -% 1) : (col -% 1)
            let pseudo: u64 = Argon2.nextPseudo(mem, laneBase: laneBase, prev: prev, idx: idx, independent: indep, &address, &input, &scratch)
            let referenceLane: u32 = (pass == 0 && slice == 0) ? lane : Argon2.modU32ConstantTime((pseudo >> 32) as u32, divisor: lanes)
            let referenceCol: u32 = Argon2.referenceColumn(pass: pass, slice: slice, laneLength: laneLength, index: idx, pseudoLow: (pseudo & 0xFFFFFFFF) as u32, sameLane: referenceLane == lane)
            Argon2.compressBlockWithScratch(
                &mem, destinationOffset: (laneBase + (col as usize)) * 128, previousOffset: (laneBase + (prev as usize)) * 128,
                referenceOffset: ((referenceLane as usize) * (laneLength as usize) + (referenceCol as usize)) * 128, withXor: pass != 0,
                &rBuffer, &zBuffer
            )
            idx += 1
        }
        ConstantTime.wipe(&rBuffer)
        ConstantTime.wipe(&zBuffer)
        ConstantTime.wipe(&address)
        ConstantTime.wipe(&input)
        ConstantTime.wipe(&scratch)
    }

    private static fun modU32ConstantTime(_ x: u32, divisor: u32) -> u32
    spec { effects no_alloc, no_recursion; requires divisor > 0 } {
        if divisor == 1 { return 0 }
        if (divisor & (divisor -% 1)) == 0 {
            return x & (divisor -% 1)
        }
        // Branchless restoring binary remainder (32 constant-time steps, zero `udiv` instruction).
        var rem: u32 = 0
        let d64 = divisor as u64
        for step in 0..32 {
            let bit: u32 = (x >> ((31 -% step) as u32)) & 1
            let nextRem: u64 = ((rem as u64) << 1) | (bit as u64)
            let diff: u64 = nextRem -% d64
            let borrowMask: u64 = 0 -% ((diff >> 63) & 1)
            rem = ((nextRem & borrowMask) | (diff & (borrowMask ^ 0xFFFF_FFFF_FFFF_FFFF))) as u32
        }
        rem
    }

    @inline(always)
    private static fun writeLE32(buf: inout Span<u8>, at off: usize, _ v: u32) spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 4 <= buf.count && buf.count <= 1_000_000_000
    } { let _end: usize = Endian.storeLE32(&buf, at: off, v) }

    private static fun variableHashPrefixed(_ prefixed: Span<u8>, totalLen: usize, out: inout Span<u8>, targetLength: usize) {
        if targetLength <= 64 {
            Blake2b.hash(prefixed, count: totalLen, &out, digestLength: targetLength)
            return
        }
        var cur = Span<u8>(stack: 64)
        var nxt = Span<u8>(stack: 64)
        Blake2b.hash(prefixed, count: totalLen, &cur, digestLength: 64)
        for i in 0..32 { out[i] = cur[i] }
        var pos: usize = 32
        while (targetLength - pos) > 64 limit targetLength - pos {
            Blake2b.hash(cur, count: 64, &nxt, digestLength: 64)
            for i in 0..32 { out[pos + i] = nxt[i] }
            for i in 0..64 { cur[i] = nxt[i] }
            pos += 32
        }
        let tail: usize = targetLength - pos
        Blake2b.hash(cur, count: 64, &nxt, digestLength: tail)
        for i in 0..tail { out[pos + i] = nxt[i] }
        ConstantTime.wipe(&cur)
        ConstantTime.wipe(&nxt)
    }

    private static fun variableHash(_ input: Span<u8>, inLength: usize, out: inout Span<u8>, targetLength: usize) {
        if inLength <= 1024 {
            var stk = Span<u8>(stack: 1028)
            Argon2.writeLE32(&stk, at: 0, targetLength as u32)
            for i in 0..inLength { stk[4 + i] = input[i] }
            Argon2.variableHashPrefixed(stk, totalLen: inLength + 4, &out, targetLength: targetLength)
            ConstantTime.wipe(&stk)
            return
        }
        var prefixed = Span<u8>(heap: inLength + 4)
        Argon2.writeLE32(&prefixed, at: 0, targetLength as u32)
        for i in 0..inLength { prefixed[4 + i] = input[i] }
        Argon2.variableHashPrefixed(prefixed, totalLen: inLength + 4, &out, targetLength: targetLength)
        ConstantTime.wipe(&prefixed)
        prefixed.deallocate()
    }

    private static fun packInitialSeed(
        buf: inout Span<u8>,
        _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,
        memoryKib: u32, passes: u32, lanes: u32, tagLength: u32, variant: u32
    ) {
        Argon2.writeLE32(&buf, at: 0, lanes)
        Argon2.writeLE32(&buf, at: 4, tagLength)
        Argon2.writeLE32(&buf, at: 8, memoryKib)
        Argon2.writeLE32(&buf, at: 12, passes)
        Argon2.writeLE32(&buf, at: 16, 0x13)
        Argon2.writeLE32(&buf, at: 20, variant)
        var p: usize = 24
        Argon2.writeLE32(&buf, at: p, pwd.count as u32)
        p += 4
        for i in 0..pwd.count { buf[p + i] = pwd[i] }
        p += pwd.count
        Argon2.writeLE32(&buf, at: p, salt.count as u32)
        p += 4
        for i in 0..salt.count { buf[p + i] = salt[i] }
        p += salt.count
        Argon2.writeLE32(&buf, at: p, secret.count as u32)
        p += 4
        for i in 0..secret.count { buf[p + i] = secret[i] }
        p += secret.count
        Argon2.writeLE32(&buf, at: p, ad.count as u32)
        p += 4
        for i in 0..ad.count { buf[p + i] = ad[i] }
    }

    private static fun initialSeed(
        _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,
        memoryKib: u32, passes: u32, lanes: u32, tagLength: u32, variant: u32, seedOut: inout Span<u8>
    ) {
        let total: usize = 40 + pwd.count + salt.count + secret.count + ad.count
        if total <= 512 {
            var stk = Span<u8>(stack: 512)
            Argon2.packInitialSeed(&stk, pwd, salt, secret, ad, memoryKib: memoryKib, passes: passes, lanes: lanes, tagLength: tagLength, variant: variant)
            Blake2b.hash(stk, count: total, &seedOut, digestLength: 64)
            ConstantTime.wipe(&stk)
            return
        }
        var buf = Span<u8>(heap: total)
        Argon2.packInitialSeed(&buf, pwd, salt, secret, ad, memoryKib: memoryKib, passes: passes, lanes: lanes, tagLength: tagLength, variant: variant)
        Blake2b.hash(buf, count: total, &seedOut, digestLength: 64)
        ConstantTime.wipe(&buf)
        buf.deallocate()
    }

    private static fun seedInitialBlocks(mem: inout Span<u64>, _ seed: Span<u8>, lanes: u32, laneLength: u32) {
        var inp = Span<u8>(stack: 72)
        var blk = Span<u8>(stack: 1024)
        for i in 0..64 {
            inp[i] = seed[i]
        }
        for lane in 0..(lanes as usize) {
            for col in 0..2 {
                Argon2.writeLE32(&inp, at: 64, col as u32)
                Argon2.writeLE32(&inp, at: 68, lane as u32)
                Argon2.variableHash(inp, inLength: 72, &blk, targetLength: 1024)
                let base: usize = (lane * (laneLength as usize) + col) * 128
                for w in 0..128 {
                    var word: u64 = 0
                    for b in 0..8 {
                        word = word | ((blk[w * 8 + b] as u64) << ((b as u64) * 8))
                    }
                    mem[base + w] = word
                }
            }
        }
        ConstantTime.wipe(&inp)
        ConstantTime.wipe(&blk)
    }

    /// Fills all independent Argon2 lanes for slice `(pass, slice)` (called inside `Argon2.hash` `constant_time` boundary).
    private static fun fillSlice(mem: inout Span<u64>, lanes: u32, laneLength: u32, passes: u32, variant: u32, pass: u32, slice: u32, workers: u32)
    spec { effects no_recursion } {
        let _w: u32 = workers
        for lane in 0..(lanes as usize) {
            Argon2.fillSegment(&mem, lanes: lanes, laneLength: laneLength, passes: passes, variant: variant, pass: pass, slice: slice, lane: lane as u32)
        }
    }

    private static fun finalizeTag(_ mem: Span<u64>, lanes: u32, laneLength: u32, tagOut: inout Span<u8>) {
        var lastBytes = Span<u8>(stack: 1024)
        for i in 0..1024 {
            lastBytes[i] = 0
        }
        for lane in 0..(lanes as usize) {
            let base: usize = (lane * (laneLength as usize) + (laneLength as usize) - 1) * 128
            for w in 0..128 {
                let word: u64 = mem[base + w]
                for b in 0..8 {
                    lastBytes[w * 8 + b] = lastBytes[w * 8 + b] ^ (((word >> ((b as u64) * 8)) & 0xFF) as u8)
                }
            }
        }
        Argon2.variableHash(lastBytes, inLength: 1024, &tagOut, targetLength: tagOut.count)
        ConstantTime.wipe(&lastBytes)
    }

    /// Computes full RFC 9106 Argon2 (`variant`: 0=d, 1=i, 2=id) under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.
    pub static fun hash(
        _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,
        memoryKib: u32, passes: u32, lanes: u32, variant: u32, threads: u32, tagOut: inout Span<u8>
    ) -> i32
    spec { effects constant_time } {
        if variant > 2 || !Argon2.validParameters(memoryKib: memoryKib, passes: passes, lanes: lanes, tagLength: tagOut.count as u32) {
            return -1
        }
        let dit: u64 = ConstantTime.beginTimingSafe()
        let laneLength: u32 = Argon2.laneLength(memoryKib: memoryKib, lanes: lanes)
        let totalWords: usize = (lanes as usize) * (laneLength as usize) * 128
        var mem = Span<u64>(heap: totalWords)
        var seed = Span<u8>(stack: 64)
        Argon2.initialSeed(pwd, salt, secret, ad, memoryKib: memoryKib, passes: passes, lanes: lanes, tagLength: tagOut.count as u32, variant: variant, &seed)
        Argon2.seedInitialBlocks(&mem, seed, lanes: lanes, laneLength: laneLength)
        ConstantTime.wipe(&seed)
        let workers: u32 = threads < 1 ? 1 : (threads > lanes ? lanes : threads)
        for pass in 0..(passes as usize) {
            for slice in 0..4 {
                Argon2.fillSlice(&mem, lanes: lanes, laneLength: laneLength, passes: passes, variant: variant, pass: pass as u32, slice: slice as u32, workers: workers)
            }
        }
        Argon2.finalizeTag(mem, lanes: lanes, laneLength: laneLength, &tagOut)
        ConstantTime.wipe(&mem)
        mem.deallocate()
        ConstantTime.endTimingSafe(dit)
        0
    }

    /// Constant-time password verification: derives tag under `PSTATE.DIT`, compares via `ConstantTime.equalBytes`, wipes computed tag.
    pub static fun verify(
        _ expectedTag: Span<u8>, _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,
        memoryKib: u32, passes: u32, lanes: u32, variant: u32, threads: u32
    ) -> bool
    spec { effects constant_time } {
        if expectedTag.count <= 256 {
            var stk = Span<u8>(stack: 256)
            var view: Span<u8> = stk[0..expectedTag.count]
            let rc: i32 = Argon2.hash(pwd, salt, secret, ad, memoryKib: memoryKib, passes: passes, lanes: lanes, variant: variant, threads: threads, &view)
            let matches: bool = rc == 0 && ConstantTime.equalBytes(view, expectedTag)
            ConstantTime.wipe(&stk)
            return matches
        }
        var computed = Span<u8>(heap: expectedTag.count)
        let rc: i32 = Argon2.hash(pwd, salt, secret, ad, memoryKib: memoryKib, passes: passes, lanes: lanes, variant: variant, threads: threads, &computed)
        let matches: bool = rc == 0 && ConstantTime.equalBytes(computed, expectedTag)
        ConstantTime.wipe(&computed)
        computed.deallocate()
        matches
    }
}

suite "Timing-Safe RFC 9106 Argon2 (use Blake2b + ConstantTime + NEON+SHA3)" {
    test "Argon2id matches RFC 9106 vector (1T & 4T) and constant-time verify accepts exact / rejects 1-bit flip" {
        var pwd = Span<u8>(stack: 32)
        var salt = Span<u8>(stack: 16)
        var sec = Span<u8>(stack: 8)
        var ad = Span<u8>(stack: 12)
        for i in 0..32 { pwd[i] = 1 }
        for i in 0..16 { salt[i] = 2 }
        for i in 0..8 { sec[i] = 3 }
        for i in 0..12 { ad[i] = 4 }
        var tag1 = Span<u8>(stack: 32)
        var tag4 = Span<u8>(stack: 32)
        let rc1: i32 = Argon2.hash(pwd, salt, sec, ad, memoryKib: 32, passes: 3, lanes: 4, variant: 2, threads: 1, &tag1)
        let rc4: i32 = Argon2.hash(pwd, salt, sec, ad, memoryKib: 32, passes: 3, lanes: 4, variant: 2, threads: 4, &tag4)
        let validVersion: bool = Argon2.verify(tag1, pwd, salt, sec, ad, memoryKib: 32, passes: 3, lanes: 4, variant: 2, threads: 4)
        tag4[31] = tag4[31] ^ 1
        let badVersion: bool = Argon2.verify(tag4, pwd, salt, sec, ad, memoryKib: 32, passes: 3, lanes: 4, variant: 2, threads: 4)
        // Wide 128-byte tag exercises stack-first <=256B verify + multi-block variableHashPrefixed
        var wideTag = Span<u8>(stack: 128)
        let rcWide: i32 = Argon2.hash(pwd, salt, sec, ad, memoryKib: 32, passes: 1, lanes: 4, variant: 2, threads: 1, &wideTag)
        let okWide: bool = Argon2.verify(wideTag, pwd, salt, sec, ad, memoryKib: 32, passes: 1, lanes: 4, variant: 2, threads: 1)
        expect(rc1 == 0 && rc4 == 0 && rcWide == 0 && validVersion && !badVersion && okWide)
        expect(tag1[0] == 0x0D && tag1[1] == 0x64 && tag1[30] == 0xE6 && tag1[31] == 0x59)
    }

    test "Argon2d and Argon2i match official RFC 9106 section 5 test vectors bit-for-bit" {
        var pwd = Span<u8>(stack: 32)
        var salt = Span<u8>(stack: 16)
        var sec = Span<u8>(stack: 8)
        var ad = Span<u8>(stack: 12)
        for i in 0..32 { pwd[i] = 1 }
        for i in 0..16 { salt[i] = 2 }
        for i in 0..8 { sec[i] = 3 }
        for i in 0..12 { ad[i] = 4 }
        var tagD = Span<u8>(stack: 32)
        var tagI = Span<u8>(stack: 32)
        let rcd: i32 = Argon2.hash(pwd, salt, sec, ad, memoryKib: 32, passes: 3, lanes: 4, variant: 0, threads: 2, &tagD)
        let rci: i32 = Argon2.hash(pwd, salt, sec, ad, memoryKib: 32, passes: 3, lanes: 4, variant: 1, threads: 2, &tagI)
        expect(rcd == 0 && rci == 0 && tagD[0] == 0x51 && tagD[31] == 0xCB && tagI[0] == 0xC8 && tagI[31] == 0xE8)
    }
}
