/// Deterministic 128-bit `SemIR` declaration signature & body hashing for incremental cutoff (`proven`).
///
/// Produces two independent 64-bit SplitMix/Sip-style lanes `(lo, hi)` stored in `out[0..2]` so
/// unchanged declarations cut off downstream verification and LLVM IR emission in O(instructions).
proven mod bootstrap.semir.hash

/// Deterministic 128-bit declaration signature/body hasher (`proven`, zero heap alloc).
pub struct SemHash {
    pub static fun seedLo() -> u64 spec {
        effects no_alloc, no_recursion
        ensures result == 0x243F_6A88_85A3_08D3
    } {
        0x243F_6A88_85A3_08D3
    }

    pub static fun seedHi() -> u64 spec {
        effects no_alloc, no_recursion
        ensures result == 0x1319_8A2E_0370_7344
    } {
        0x1319_8A2E_0370_7344
    }

    /// Bijective SplitMix64 avalanche mixer (invertible over 64-bit bit-vectors).
    pub static fun mix64(_ x: u64) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        let a: u64 = (x ^ (x >> 30)) *% 0xBF58_476D_1CE4_E5B9
        let b: u64 = (a ^ (a >> 27)) *% 0x94D0_49BB_1331_11EB
        b ^ (b >> 31)
    }

    /// Initializes a 2-word (`128-bit`) digest state with domain separator `domainTag`.
    pub static fun initState(digest: inout Span<u64>, domainTag: u64)
    spec {
        effects no_alloc, no_recursion
        requires digest.count >= 2
    } {
        digest[0] = SemHash.mix64(SemHash.seedLo() ^ domainTag)
        digest[1] = SemHash.mix64(SemHash.seedHi() ^ (domainTag *% 0x9E37_79B9_7F4A_7C15))
    }

    /// Absorbs one 64-bit word into the 128-bit state (`digest[0..2]`) with cross-lane diffusion.
    pub static fun absorbWord(digest: inout Span<u64>, _ word: u64)
    spec {
        effects no_alloc, no_recursion
        requires digest.count >= 2
    } {
        let lo: u64 = SemHash.mix64(digest[0] ^ word)
        let hi: u64 = SemHash.mix64(digest[1] ^ ((word << 13) | (word >> 51)) ^ lo)
        digest[0] = lo ^ (hi >> 7)
        digest[1] = hi ^ (lo << 11)
    }

    /// Hashes a declaration signature (`nameHash`, `returnType`, `paramTypes[0..paramCount)`, `effectMask`)
    /// into 128-bit `outDigest[0..2]` for fine-grained interface cutoff.
    pub static fun hashSignature(
        nameHash: u64,
        returnType: u32,
        _ paramTypes: Span<u32>,
        paramCount: usize,
        effectMask: u64,
        outDigest: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires outDigest.count >= 2 && paramCount <= 256
    } {
        SemHash.initState(inout outDigest, domainTag: 0x5349_474E_5F56_3100)
        SemHash.absorbWord(inout outDigest, nameHash)
        SemHash.absorbWord(inout outDigest, (returnType as u64) | ((paramCount as u64) << 32))
        SemHash.absorbWord(inout outDigest, effectMask)
        for i in 0..paramCount {
            if i < paramTypes.count {
                SemHash.absorbWord(inout outDigest, (paramTypes[i] as u64) ^ ((i as u64) << 32))
            }
        }
    }

    /// Hashes a declaration's `SemInst` body slice `[startInst, startInst + instCount)` stored in `words`
    /// (2 × `u64` per instruction) together with its 128-bit signature digest into `outDigest[0..2]`.
    pub static fun hashBody(
        _ sigDigest: Span<u64>,
        _ words: Span<u64>,
        startInst: usize,
        instCount: usize,
        outDigest: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires sigDigest.count >= 2 && outDigest.count >= 2
        requires words.count <= 2_000_000 && startInst <= 1_000_000 && instCount <= 1_000_000
    } {
        SemHash.initState(inout outDigest, domainTag: 0x424F_4459_5F56_3100)
        SemHash.absorbWord(inout outDigest, sigDigest[0])
        SemHash.absorbWord(inout outDigest, sigDigest[1])
        SemHash.absorbWord(inout outDigest, instCount as u64)
        let cap: usize = words.count >> 1
        for k in 0..instCount {
            let idx: usize = startInst + k
            if idx >= cap {
                break
            }
            let base: usize = idx << 1
            SemHash.absorbWord(inout outDigest, words[base])
            SemHash.absorbWord(inout outDigest, words[base + 1])
        }
    }

    /// Returns `true` iff two 128-bit digests `lhs[0..2]` and `rhs[0..2]` match identically.
    pub static fun digestsEqual(_ lhs: Span<u64>, _ rhs: Span<u64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lhs.count >= 2 && rhs.count >= 2
        ensures result == (lhs[0] == rhs[0] && lhs[1] == rhs[1])
    } {
        lhs[0] == rhs[0] && lhs[1] == rhs[1]
    }
}
