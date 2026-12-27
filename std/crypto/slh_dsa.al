/// NIST FIPS 205 `SLH-DSA-SHAKE-128s` Stateless Hash-Based Digital Signatures (`proven`, zero heap, zero recursion).
///
/// Relies strictly on SHAKE256 hash preimage/collision resistance (zero lattice or elliptic-curve assumptions).
/// Parameters (FIPS 205 Table 2, `SLH-DSA-SHAKE-128s`): `n = 16`, `h = 63`, `d = 7`, `h' = 9`, `a = 12`, `k = 14`,
/// `w = 16`, `len = 35`, `m = 30`, `pk = 32 B`, `sk = 64 B`, `sig = 7,856 B`.
///
/// ```al
/// expect(SLHDSA128s.publicKeyBytes == 32 && SLHDSA128s.secretKeyBytes == 64 && SLHDSA128s.signatureBytes == 7856)
/// ```
proven mod al.std.crypto.slh_dsa

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.crypto.keccak
use al.std.crypto.protocols

/// FIPS 205 `SLH-DSA-SHAKE-128s` 32-byte ADRS, tweakable SHAKE256 hashes, WOTS+ (`w = 16, len = 35`) & iterative treehash.
struct SLHDSA128sCore: Sendable {
    static fun setLayer(adrs: inout Span<u8>, _ layer: u32) spec { effects no_alloc, no_recursion; requires adrs.count >= 32 } { let _e: usize = Endian.storeBE32(&adrs, at: 0, layer) }
    static fun setTree(adrs: inout Span<u8>, _ tree: u64) spec { effects no_alloc, no_recursion; requires adrs.count >= 32 } {
        for i in 4..8 { adrs[i] = 0 }
        let _e: usize = Endian.storeBE64(&adrs, at: 8, tree)
    }
    static fun setTypeAndClear(adrs: inout Span<u8>, _ ty: u32) spec { effects no_alloc, no_recursion; requires adrs.count >= 32 } {
        let _e: usize = Endian.storeBE32(&adrs, at: 16, ty)
        for i in 20..32 { adrs[i] = 0 }
    }
    static fun setField(adrs: inout Span<u8>, at off: usize, _ val: u32) spec { effects no_alloc, no_recursion; requires adrs.count >= 32 && (off == 20 || off == 24 || off == 28) } { let _e: usize = Endian.storeBE32(&adrs, at: off, val) }
    static fun tweakHash(_ pkSeed: Span<u8>, _ adrs: Span<u8>, _ inp: Span<u8>, out16: inout Span<u8>) spec { effects no_alloc, no_recursion; requires pkSeed.count >= 16 && adrs.count >= 32 && inp.count <= 1024 && out16.count >= 16 } {
        var st = Span<u64>(stack: 25)
        for i in 0..25 { st[i] = 0 }
        var pos: usize = 0
        Keccak.absorb(&st, &pos, rate: 136, pkSeed, len: 16)
        Keccak.absorb(&st, &pos, rate: 136, adrs, len: 32)
        Keccak.absorb(&st, &pos, rate: 136, inp, len: inp.count)
        Keccak.finalizeSponge(&st, pos: pos, rate: 136, pad: 0x1f)
        var spos: usize = 0
        Keccak.squeeze(&st, &spos, rate: 136, &out16, outputLength: 16)
        ConstantTime.wipe(&st)
    }
    static fun wotsChain(_ pkSeed: Span<u8>, adrs: inout Span<u8>, start: u32, steps: u32, buf16: inout Span<u8>) spec { effects no_alloc, no_recursion; requires pkSeed.count >= 16 && adrs.count >= 32 && buf16.count >= 16 && start + steps <= 15 } {
        var nxt = Span<u8>(stack: 16)
        for s in 0..(steps as usize) {
            SLHDSA128sCore.setField(&adrs, at: 28, start +% (s as u32))
            SLHDSA128sCore.tweakHash(pkSeed, adrs, buf16[0..16], &nxt)
            for i in 0..16 { buf16[i] = nxt[i] }
        }
        ConstantTime.wipe(&nxt)
    }
    static fun wotsMessageDigits(_ msg16: Span<u8>, digits35: inout Span<u32>) spec { effects no_alloc, no_recursion; requires msg16.count >= 16 && digits35.count >= 35 } {
        var csum: u32 = 0
        for i in 0..16 {
            let hi = ((msg16[i] >> 4) & 0x0F) as u32
            let lo = (msg16[i] & 0x0F) as u32
            digits35[i * 2] = hi
            digits35[i * 2 + 1] = lo
            csum = csum +% (15 -% hi) +% (15 -% lo)
        }
        digits35[32] = (csum >> 8) & 0x0F
        digits35[33] = (csum >> 4) & 0x0F
        digits35[34] = csum & 0x0F
    }

    private static fun wotsCore(
        _ skSeed: Span<u8>, _ pkSeed: Span<u8>, _ baseAdrs: Span<u8>, _ digits: Span<u32>,
        isSign: bool, outBuf: inout Span<u8>, at outOff: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires skSeed.count >= 16 && pkSeed.count >= 16 && baseAdrs.count >= 32 && digits.count >= 35
        requires outOff <= 8000 && outOff + 560 <= outBuf.count
    } {
        let kp: u32 = Endian.loadBE32(baseAdrs, at: 20)
        var adrs = Span<u8>(stack: 32)
        var prfAdrs = Span<u8>(stack: 32)
        for i in 0..16 {
            adrs[i] = baseAdrs[i]
            prfAdrs[i] = baseAdrs[i]
        }
        SLHDSA128sCore.setTypeAndClear(&adrs, 0)
        SLHDSA128sCore.setField(&adrs, at: 20, kp)
        SLHDSA128sCore.setTypeAndClear(&prfAdrs, 5)
        SLHDSA128sCore.setField(&prfAdrs, at: 20, kp)
        var tmp = Span<u8>(stack: 16)
        for c in 0..35 {
            SLHDSA128sCore.setField(&prfAdrs, at: 24, c as u32)
            SLHDSA128sCore.tweakHash(pkSeed, prfAdrs, skSeed[0..16], &tmp)
            SLHDSA128sCore.setField(&adrs, at: 24, c as u32)
            SLHDSA128sCore.wotsChain(pkSeed, &adrs, start: 0, steps: isSign ? digits[c] : 15, &tmp)
            for j in 0..16 { outBuf[outOff + c * 16 + j] = tmp[j] }
        }
        ConstantTime.wipe(&tmp)
    }

    static fun wotsPkGen(_ skSeed: Span<u8>, _ pkSeed: Span<u8>, _ baseAdrs: Span<u8>, kpIdx: u32, out16: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires skSeed.count >= 16 && pkSeed.count >= 16 && baseAdrs.count >= 32 && out16.count >= 16 } {
        var adrs = Span<u8>(stack: 32)
        for i in 0..16 { adrs[i] = baseAdrs[i] }
        SLHDSA128sCore.setTypeAndClear(&adrs, 0)
        SLHDSA128sCore.setField(&adrs, at: 20, kpIdx)
        var pkBuf = Span<u8>(stack: 560)
        var dummyDigits = Span<u32>(stack: 35)
        SLHDSA128sCore.wotsCore(skSeed, pkSeed, adrs, dummyDigits, isSign: false, &pkBuf, at: 0)
        SLHDSA128sCore.setTypeAndClear(&adrs, 1)
        SLHDSA128sCore.setField(&adrs, at: 20, kpIdx)
        SLHDSA128sCore.tweakHash(pkSeed, adrs, pkBuf, &out16)
        ConstantTime.wipe(&pkBuf)
    }

    static fun wotsSign(
        _ skSeed: Span<u8>, _ pkSeed: Span<u8>, _ baseAdrs: Span<u8>, _ msg16: Span<u8>,
        sigOut: inout Span<u8>, at sigOff: usize
    )
    spec { effects no_alloc, no_recursion; requires skSeed.count >= 16 && pkSeed.count >= 16 && baseAdrs.count >= 32 && msg16.count >= 16 && sigOff <= 8000 && sigOff + 560 <= sigOut.count } {
        var digits = Span<u32>(stack: 35)
        SLHDSA128sCore.wotsMessageDigits(msg16, &digits)
        SLHDSA128sCore.wotsCore(skSeed, pkSeed, baseAdrs, digits, isSign: true, &sigOut, at: sigOff)
    }

    static fun wotsPkFromSig(
        _ pkSeed: Span<u8>, _ baseAdrs: Span<u8>, _ msg16: Span<u8>,
        _ sig: Span<u8>, at sigOff: usize, out16: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires pkSeed.count >= 16 && baseAdrs.count >= 32 && msg16.count >= 16
        requires sigOff <= 8000 && sigOff + 560 <= sig.count && out16.count >= 16
    } {
        var digits = Span<u32>(stack: 35)
        SLHDSA128sCore.wotsMessageDigits(msg16, &digits)
        let kp: u32 = Endian.loadBE32(baseAdrs, at: 20)
        var adrs = Span<u8>(stack: 32)
        for i in 0..16 { adrs[i] = baseAdrs[i] }
        SLHDSA128sCore.setTypeAndClear(&adrs, 0)
        SLHDSA128sCore.setField(&adrs, at: 20, kp)
        var pkBuf = Span<u8>(stack: 560)
        var tmp = Span<u8>(stack: 16)
        for c in 0..35 {
            for j in 0..16 { tmp[j] = sig[sigOff + c * 16 + j] }
            SLHDSA128sCore.setField(&adrs, at: 24, c as u32)
            SLHDSA128sCore.wotsChain(pkSeed, &adrs, start: digits[c], steps: 15 -% digits[c], &tmp)
            for j in 0..16 { pkBuf[c * 16 + j] = tmp[j] }
        }
        SLHDSA128sCore.setTypeAndClear(&adrs, 1)
        SLHDSA128sCore.setField(&adrs, at: 20, kp)
        SLHDSA128sCore.tweakHash(pkSeed, adrs, pkBuf, &out16)
    }

    private static fun computeLeaf(
        _ skSeed: Span<u8>, _ pkSeed: Span<u8>, _ baseAdrs: Span<u8>,
        isFors: bool, globalLeaf: u32, out16: inout Span<u8>
    )
    spec { effects no_alloc, no_recursion; requires skSeed.count >= 16 && pkSeed.count >= 16 && baseAdrs.count >= 32 && out16.count >= 16 } {
        if !isFors {
            SLHDSA128sCore.wotsPkGen(skSeed, pkSeed, baseAdrs, kpIdx: globalLeaf, &out16)
            return
        }
        let kp: u32 = Endian.loadBE32(baseAdrs, at: 20)
        var adrs = Span<u8>(stack: 32)
        for i in 0..16 { adrs[i] = baseAdrs[i] }
        SLHDSA128sCore.setTypeAndClear(&adrs, 6)
        SLHDSA128sCore.setField(&adrs, at: 20, kp)
        SLHDSA128sCore.setField(&adrs, at: 28, globalLeaf)
        SLHDSA128sCore.tweakHash(pkSeed, adrs, skSeed[0..16], &out16)
        SLHDSA128sCore.setTypeAndClear(&adrs, 3)
        SLHDSA128sCore.setField(&adrs, at: 20, kp)
        SLHDSA128sCore.setField(&adrs, at: 28, globalLeaf)
        SLHDSA128sCore.tweakHash(pkSeed, adrs, out16[0..16], &out16)
    }

    private static fun maybeStoreAuth(
        wantAuth: bool, matchCond: bool, authOff: usize, curH: usize,
        _ cur16: Span<u8>, authOut: inout Span<u8>
    )
    spec { effects no_alloc, no_recursion; requires cur16.count >= 16 && curH < 12 && authOff <= 8000 && (!wantAuth || authOff + curH * 16 + 16 <= authOut.count) } {
        if wantAuth && matchCond {
            for j in 0..16 { authOut[authOff + curH * 16 + j] = cur16[j] }
        }
    }

    private static fun setNodeAdrs(nodeAdrs: inout Span<u8>, isFors: bool, kp: u32, curH: u32, nodeIdx: u32)
    spec { effects no_alloc, no_recursion; requires nodeAdrs.count >= 32 } {
        SLHDSA128sCore.setTypeAndClear(&nodeAdrs, isFors ? 3 : 2)
        if isFors { SLHDSA128sCore.setField(&nodeAdrs, at: 20, kp) }
        SLHDSA128sCore.setField(&nodeAdrs, at: 24, curH)
        SLHDSA128sCore.setField(&nodeAdrs, at: 28, nodeIdx)
    }

    /// Iterative zero-recursion Merkle treehash for XMSS (`height = 9`) or FORS (`height = 12`).
    static fun merkleTreeHash(
        _ skSeed: Span<u8>, _ pkSeed: Span<u8>, _ baseAdrs: Span<u8>,
        meta: Span<u32>, authOut: inout Span<u8>, rootOut16: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires skSeed.count >= 16 && pkSeed.count >= 16 && baseAdrs.count >= 32 && meta.count >= 6
        requires (meta[0] == 9 || meta[0] == 12) && rootOut16.count >= 16
        requires (meta[4] as usize) <= 8000 && (meta[3] == 0 || (meta[4] as usize) + (meta[0] as usize) * 16 <= authOut.count)
    } {
        let height = meta[0] as usize
        let isFors: bool = meta[1] != 0
        let targetIdx: u32 = meta[2]
        let wantAuth: bool = meta[3] != 0
        let authOff = meta[4] as usize
        let forsOffset: u32 = isFors ? (meta[5] *% 4096) : 0
        let leafCount: usize = (1 as usize) << height
        let kp: u32 = Endian.loadBE32(baseAdrs, at: 20)
        var stackNodes = Span<u8>(stack: 208)
        var stackHeights = Span<usize>(stack: 13)
        var sp: usize = 0
        var cur = Span<u8>(stack: 16)
        var pair = Span<u8>(stack: 32)
        var nodeAdrs = Span<u8>(stack: 32)
        for i in 0..16 { nodeAdrs[i] = baseAdrs[i] }
        for leaf in 0..leafCount {
            SLHDSA128sCore.computeLeaf(skSeed, pkSeed, baseAdrs, isFors: isFors, globalLeaf: forsOffset +% (leaf as u32), &cur)
            var curH: usize = 0
            var curIdx = leaf as u32
            SLHDSA128sCore.maybeStoreAuth(wantAuth, matchCond: curIdx == (targetIdx ^ 1), authOff: authOff, curH: 0, cur, &authOut)
            while sp > 0 && stackHeights[sp - 1] == curH limit 13 invariant sp <= 13 && curH <= height {
                sp -= 1
                for j in 0..16 { pair[j] = stackNodes[sp * 16 + j] }
                for j in 0..16 { pair[16 + j] = cur[j] }
                curH += 1
                curIdx = curIdx >> 1
                SLHDSA128sCore.setNodeAdrs(&nodeAdrs, isFors: isFors, kp: kp, curH: curH as u32, nodeIdx: (forsOffset >> (curH as u32)) +% curIdx)
                SLHDSA128sCore.tweakHash(pkSeed, nodeAdrs, pair, &cur)
                if curH < height {
                    SLHDSA128sCore.maybeStoreAuth(wantAuth, matchCond: curIdx == ((targetIdx >> (curH as u32)) ^ 1), authOff: authOff, curH: curH, cur, &authOut)
                }
            }
            for j in 0..16 { stackNodes[sp * 16 + j] = cur[j] }
            stackHeights[sp] = curH
            sp += 1
        }
        for j in 0..16 { rootOut16[j] = stackNodes[j] }
        ConstantTime.wipe(&stackNodes)
        ConstantTime.wipe(&cur)
        ConstantTime.wipe(&pair)
    }

    /// Climbs a Merkle auth path (`height` nodes at `auth[authOff .. +height*16)`) from `leaf16` to `rootOut16`.
    static fun climbAuthPath(
        _ pkSeed: Span<u8>, _ baseAdrs: Span<u8>, _ leaf16: Span<u8>,
        meta: Span<u32>, _ auth: Span<u8>, rootOut16: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires pkSeed.count >= 16 && baseAdrs.count >= 32 && leaf16.count >= 16 && meta.count >= 5
        requires (meta[0] == 9 || meta[0] == 12) && rootOut16.count >= 16
        requires (meta[3] as usize) <= 8000 && (meta[3] as usize) + (meta[0] as usize) * 16 <= auth.count
    } {
        let height = meta[0] as usize
        let isFors: bool = meta[1] != 0
        var idx: u32 = meta[2]
        let authOff = meta[3] as usize
        let forsOffset: u32 = isFors ? (meta[4] *% 4096) : 0
        var adrs = Span<u8>(stack: 32)
        for i in 0..16 { adrs[i] = baseAdrs[i] }
        SLHDSA128sCore.setTypeAndClear(&adrs, isFors ? 3 : 2)
        if isFors { SLHDSA128sCore.setField(&adrs, at: 20, Endian.loadBE32(baseAdrs, at: 20)) }
        var cur = Span<u8>(stack: 16)
        var pair = Span<u8>(stack: 32)
        for i in 0..16 { cur[i] = leaf16[i] }
        for h in 0..height {
            let sibOff: usize = authOff + h * 16
            let rightBit = (idx & 1) as usize
            for j in 0..16 {
                pair[rightBit * 16 + j] = cur[j]
                pair[(1 - rightBit) * 16 + j] = auth[sibOff + j]
            }
            idx = idx >> 1
            SLHDSA128sCore.setField(&adrs, at: 24, (h + 1) as u32)
            SLHDSA128sCore.setField(&adrs, at: 28, isFors ? ((forsOffset >> ((h + 1) as u32)) +% idx) : idx)
            SLHDSA128sCore.tweakHash(pkSeed, adrs, pair, &cur)
        }
        for i in 0..16 { rootOut16[i] = cur[i] }
    }
}

/// Complete NIST FIPS 205 `SLH-DSA-SHAKE-128s` Stateless Hash-Based Digital Signature (`DigitalSignature`, zero heap).
pub struct SLHDSA128s: DigitalSignature, Sendable {
    /// Public key size (`32` bytes = `PK.seed[16] || PK.root[16]`).
    pub static var publicKeyBytes: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Secret key size (`64` bytes = `SK.seed[16] || SK.prf[16] || PK.seed[16] || PK.root[16]`).
    pub static var secretKeyBytes: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    /// Signature size (`7,856` bytes = `16` R + `2,912` FORS + `4,928` hypertree).
    pub static var signatureBytes: usize spec { effects no_alloc, no_recursion; ensures result == 7856 } { 7856 }

    private static fun hashMessage(
        _ r16: Span<u8>, _ pk32: Span<u8>, _ context: Span<u8>, _ msg: Span<u8>, out30: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires r16.count >= 16 && pk32.count >= 32 && context.count <= 255
        requires msg.count <= 1_000_000_000 && out30.count >= 30
    } {
        var st = Span<u64>(stack: 25)
        for i in 0..25 { st[i] = 0 }
        var pos: usize = 0
        var dom = Span<u8>(stack: 2)
        dom[0] = 0
        dom[1] = context.count as u8
        Keccak.absorb(&st, &pos, rate: 136, r16, len: 16)
        Keccak.absorb(&st, &pos, rate: 136, pk32, len: 32)
        Keccak.absorb(&st, &pos, rate: 136, dom, len: 2)
        if context.count > 0 { Keccak.absorb(&st, &pos, rate: 136, context, len: context.count) }
        Keccak.absorb(&st, &pos, rate: 136, msg, len: msg.count)
        Keccak.finalizeSponge(&st, pos: pos, rate: 136, pad: 0x1f)
        var spos: usize = 0
        Keccak.squeeze(&st, &spos, rate: 136, &out30, outputLength: 30)
        ConstantTime.wipe(&st)
    }

    private static fun parseTreeAndLeaf(_ d30: Span<u8>, out2: inout Span<u64>) spec { effects no_alloc, no_recursion; requires d30.count >= 30 && out2.count >= 2 } {
        var tree: u64 = 0
        for i in 0..7 { tree = (tree << 8) | (d30[21 + i] as u64) }
        out2[0] = tree & 0x003F_FFFF_FFFF_FFFF
        out2[1] = (((d30[28] as u64) << 8) | (d30[29] as u64)) & 0x01FF
    }
    private static fun forsIndex(_ md: Span<u8>, tree t: usize) -> u32 spec { effects no_alloc, no_recursion; requires md.count >= 21 && t < 14 } {
        let bitOff: usize = t * 12
        let byteOff: usize = bitOff >> 3
        (bitOff & 7) == 0 ? (((md[byteOff] as u32) << 4) | (((md[byteOff + 1] >> 4) & 0x0F) as u32)) : ((((md[byteOff] & 0x0F) as u32) << 8) | (md[byteOff + 1] as u32))
    }

    /// `DigitalSignature.keyGen`: FIPS 205 Algorithm 18 `SLH-DSA-SHAKE-128s` keygen from 48-byte `seed`. @req(FIPS-205)
    pub static fun keyGen(_ seed: Span<u8>, pkOut: inout Span<u8>, skOut: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires seed.count >= 48 && pkOut.count >= 32 && skOut.count >= 64 } {
        ConstantTime.specBarrier()
        var adrs = Span<u8>(stack: 32)
        for i in 0..32 { adrs[i] = 0 }
        SLHDSA128sCore.setLayer(&adrs, 6)
        SLHDSA128sCore.setTree(&adrs, 0)
        var root = Span<u8>(stack: 16)
        var dummy = Span<u8>(stack: 1)
        let meta: Span<u32> = [9, 0, 0, 0, 0, 0]
        SLHDSA128sCore.merkleTreeHash(seed[0..16], seed[32..48], adrs, meta, &dummy, &root)
        for i in 0..16 {
            pkOut[i] = seed[32 + i]
            pkOut[16 + i] = root[i]
            skOut[i] = seed[i]
            skOut[16 + i] = seed[16 + i]
            skOut[32 + i] = seed[32 + i]
            skOut[48 + i] = root[i]
        }
        ConstantTime.wipe(&root)
    }

    /// FIPS 205 §10.2 pure `SLH-DSA-SHAKE-128s` signing with context string (`context.count <= 255`) and `optRand16`
    /// (`sk[32..48]` for deterministic mode, or 16 bytes of CSPRNG entropy for hedged fault-resistant mode). @req(FIPS-205)
    pub static fun signWithContext(
        _ sk: Span<u8>, _ message: Span<u8>, context: Span<u8>, optRand16: Span<u8>, sigOut: inout Span<u8>
    ) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires sk.count >= 64 && message.count <= 1_000_000_000 && context.count <= 255
        requires optRand16.count >= 16 && sigOut.count >= 7856
        ensures result == 7856
    } {
        ConstantTime.specBarrier()
        var rSt = Span<u64>(stack: 25)
        for i in 0..25 { rSt[i] = 0 }
        var rPos: usize = 0
        var dom = Span<u8>(stack: 2)
        dom[0] = 0
        dom[1] = context.count as u8
        Keccak.absorb(&rSt, &rPos, rate: 136, sk[16..32], len: 16)
        Keccak.absorb(&rSt, &rPos, rate: 136, optRand16[0..16], len: 16)
        Keccak.absorb(&rSt, &rPos, rate: 136, dom, len: 2)
        if context.count > 0 { Keccak.absorb(&rSt, &rPos, rate: 136, context, len: context.count) }
        Keccak.absorb(&rSt, &rPos, rate: 136, message, len: message.count)
        Keccak.finalizeSponge(&rSt, pos: rPos, rate: 136, pad: 0x1f)
        var rSpos: usize = 0
        var r16 = Span<u8>(stack: 16)
        Keccak.squeeze(&rSt, &rSpos, rate: 136, &r16, outputLength: 16)
        for i in 0..16 { sigOut[i] = r16[i] }
        var d30 = Span<u8>(stack: 30)
        SLHDSA128s.hashMessage(r16, sk[32..64], context, message, &d30)
        var tl = Span<u64>(stack: 2)
        SLHDSA128s.parseTreeAndLeaf(d30, &tl)
        var idxTree: u64 = tl[0]
        var idxLeaf = tl[1] as u32
        var adrs = Span<u8>(stack: 32)
        for i in 0..32 { adrs[i] = 0 }
        SLHDSA128sCore.setTree(&adrs, idxTree)
        var forsRoots = Span<u8>(stack: 224)
        var tmpRoot = Span<u8>(stack: 16)
        var skTmp = Span<u8>(stack: 16)
        for t in 0..14 {
            let fIdx: u32 = SLHDSA128s.forsIndex(d30, tree: t)
            let fOff: usize = 16 + t * 208
            SLHDSA128sCore.setTypeAndClear(&adrs, 6)
            SLHDSA128sCore.setField(&adrs, at: 20, idxLeaf)
            SLHDSA128sCore.setField(&adrs, at: 28, ((t as u32) *% 4096) +% fIdx)
            SLHDSA128sCore.tweakHash(sk[32..48], adrs, sk[0..16], &skTmp)
            for j in 0..16 { sigOut[fOff + j] = skTmp[j] }
            let fMeta: Span<u32> = [12, 1, fIdx, 1, (fOff + 16) as u32, t as u32]
            SLHDSA128sCore.merkleTreeHash(sk[0..16], sk[32..48], adrs, fMeta, &sigOut, &tmpRoot)
            for j in 0..16 { forsRoots[t * 16 + j] = tmpRoot[j] }
        }
        SLHDSA128sCore.setTypeAndClear(&adrs, 4)
        SLHDSA128sCore.setField(&adrs, at: 20, idxLeaf)
        var curMsg = Span<u8>(stack: 16)
        SLHDSA128sCore.tweakHash(sk[32..48], adrs, forsRoots, &curMsg)
        for layer in 0..7 {
            let htOff: usize = 2928 + layer * 704
            SLHDSA128sCore.setLayer(&adrs, layer as u32)
            SLHDSA128sCore.setTree(&adrs, idxTree)
            SLHDSA128sCore.setTypeAndClear(&adrs, 0)
            SLHDSA128sCore.setField(&adrs, at: 20, idxLeaf)
            SLHDSA128sCore.wotsSign(sk[0..16], sk[32..48], adrs, curMsg, &sigOut, at: htOff)
            let xMeta: Span<u32> = [9, 0, idxLeaf, 1, (htOff + 560) as u32, 0]
            SLHDSA128sCore.merkleTreeHash(sk[0..16], sk[32..48], adrs, xMeta, &sigOut, &curMsg)
            idxLeaf = (idxTree & 0x01FF) as u32
            idxTree = idxTree >> 9
        }
        ConstantTime.wipe(&rSt)
        ConstantTime.wipe(&skTmp)
        ConstantTime.wipe(&forsRoots)
        ConstantTime.wipe(&curMsg)
        7856
    }
    /// `DigitalSignature.sign`: deterministic pure FIPS 205 `SLH-DSA-SHAKE-128s` signature (empty context, `7,856` B). @req(FIPS-205)
    pub static fun sign(_ sk: Span<u8>, _ message: Span<u8>, sigOut: inout Span<u8>) -> usize
    spec { effects constant_time, no_alloc, no_recursion; requires sk.count >= 64 && message.count <= 1_000_000_000 && sigOut.count >= 7856; ensures result == 7856 } {
        var empty = Span<u8>(stack: 1)
        SLHDSA128s.signWithContext(sk, message, context: empty[0..0], optRand16: sk[32..48], &sigOut)
    }
    /// FIPS 205 §10.2 pure `SLH-DSA-SHAKE-128s` verification with context string (`context.count <= 255`). @req(FIPS-205)
    pub static fun verifyWithContext(_ pk: Span<u8>, _ message: Span<u8>, context: Span<u8>, _ sig: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires pk.count >= 32 && message.count <= 1_000_000_000 && context.count <= 255 && sig.count >= 7856 } {
        var d30 = Span<u8>(stack: 30)
        SLHDSA128s.hashMessage(sig[0..16], pk[0..32], context, message, &d30)
        var tl = Span<u64>(stack: 2)
        SLHDSA128s.parseTreeAndLeaf(d30, &tl)
        var idxTree: u64 = tl[0]
        var idxLeaf = tl[1] as u32
        var adrs = Span<u8>(stack: 32)
        for i in 0..32 { adrs[i] = 0 }
        SLHDSA128sCore.setTree(&adrs, idxTree)
        var forsRoots = Span<u8>(stack: 224)
        var leaf = Span<u8>(stack: 16)
        var root = Span<u8>(stack: 16)
        for t in 0..14 {
            let fIdx: u32 = SLHDSA128s.forsIndex(d30, tree: t)
            let fOff: usize = 16 + t * 208
            SLHDSA128sCore.setTypeAndClear(&adrs, 3)
            SLHDSA128sCore.setField(&adrs, at: 20, idxLeaf)
            SLHDSA128sCore.setField(&adrs, at: 28, ((t as u32) *% 4096) +% fIdx)
            SLHDSA128sCore.tweakHash(pk[0..16], adrs, sig[fOff..fOff + 16], &leaf)
            let cMeta: Span<u32> = [12, 1, fIdx, (fOff + 16) as u32, t as u32]
            SLHDSA128sCore.climbAuthPath(pk[0..16], adrs, leaf, cMeta, sig, &root)
            for j in 0..16 { forsRoots[t * 16 + j] = root[j] }
        }
        SLHDSA128sCore.setTypeAndClear(&adrs, 4)
        SLHDSA128sCore.setField(&adrs, at: 20, idxLeaf)
        var cur = Span<u8>(stack: 16)
        SLHDSA128sCore.tweakHash(pk[0..16], adrs, forsRoots, &cur)
        for layer in 0..7 {
            let htOff: usize = 2928 + layer * 704
            SLHDSA128sCore.setLayer(&adrs, layer as u32)
            SLHDSA128sCore.setTree(&adrs, idxTree)
            SLHDSA128sCore.setTypeAndClear(&adrs, 0)
            SLHDSA128sCore.setField(&adrs, at: 20, idxLeaf)
            SLHDSA128sCore.wotsPkFromSig(pk[0..16], adrs, cur, sig, at: htOff, &leaf)
            let xMeta: Span<u32> = [9, 0, idxLeaf, (htOff + 560) as u32, 0]
            SLHDSA128sCore.climbAuthPath(pk[0..16], adrs, leaf, xMeta, sig, &cur)
            idxLeaf = (idxTree & 0x01FF) as u32
            idxTree = idxTree >> 9
        }
        ConstantTime.equalBytes(cur, pk[16..32])
    }

    /// `DigitalSignature.verify`: pure FIPS 205 `SLH-DSA-SHAKE-128s` verification (empty context). @req(FIPS-205)
    pub static fun verify(_ pk: Span<u8>, _ message: Span<u8>, _ sig: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires pk.count >= 32 && message.count <= 1_000_000_000 && sig.count >= 7856 } {
        var empty = Span<u8>(stack: 1)
        SLHDSA128s.verifyWithContext(pk, message, context: empty[0..0], sig)
    }
}
suite "NIST FIPS 205 SLH-DSA-SHAKE-128s Stateless Hash-Based Signatures (slh_dsa)" {
    test "SLHDSA128s keyGen/sign/verify roundtrip & 1-bit message/signature tamper rejection" {
        var seed = Span<u8>(stack: 48)
        for i in 0..48 { seed[i] = (i *% 13 +% 7) as u8 }
        var pk = Span<u8>(stack: 32)
        var sk = Span<u8>(stack: 64)
        var sig = Span<u8>(stack: 7856)
        SLHDSA128s.keyGen(seed, &pk, &sk)
        expect(SLHDSA128s.sign(sk, b"FIPS 205 SLH-DSA hash-only root", &sig) == 7856)
        expect(SLHDSA128s.verify(pk, b"FIPS 205 SLH-DSA hash-only root", sig))
        expect(!SLHDSA128s.verify(pk, b"FIPS 205 SLH-DSA hash-only rooT", sig))
        sig[4000] = sig[4000] ^ 0x01
        expect(!SLHDSA128s.verify(pk, b"FIPS 205 SLH-DSA hash-only root", sig))
    }
}
