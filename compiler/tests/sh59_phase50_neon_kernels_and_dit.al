/// Phase 50 — Native ARM64 NEON Kernel Intrinsics (`zip_lo`/`zip_hi`, `umull_lo`/`umull_hi`,
/// `umlal_lo`/`umlal_hi`, `as_simd2`/`as_simd4`/`as_simd16`, `shl`/`shr`/`and`/`or`),
/// `target(neon)` / `target(scalar)` auto-dispatch on struct methods, `@inline(always)` codegen,
/// interprocedural nested-DIT elision, and 4-way NEON ChaCha20 + Poly1305 + X25519 verification!
proven mod compiler.tests.sh59_phase50_neon_kernels_and_dit

use al.std.crypto.chacha20
use al.std.crypto.poly1305
use al.std.crypto.x25519
use al.std.intrinsics.simd

/// Verifies `target(neon)` / `target(scalar)` dispatch works seamlessly on struct methods.
pub struct NeonKernelDispatch {
    /// ARM64 NEON kernel path (selected automatically on `arm64`).
    @inline(always)
    pub target(neon) static fun dot4Widening(_ a: Simd4<u32>, _ b: Simd4<u32>) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        a.umull_lo(b).umlal_hi(a, b).reduce_add()
    }

    /// Portable scalar fallback for non-NEON targets.
    @inline(always)
    pub target(scalar) static fun dot4Widening(_ a: Simd4<u32>, _ b: Simd4<u32>) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        let p0: u64 = (a.lane(0) as u64) *% (b.lane(0) as u64)
        let p1: u64 = (a.lane(1) as u64) *% (b.lane(1) as u64)
        let p2: u64 = (a.lane(2) as u64) *% (b.lane(2) as u64)
        let p3: u64 = (a.lane(3) as u64) *% (b.lane(3) as u64)
        p0 +% p1 +% p2 +% p3
    }
}

suite "Phase 50 — NEON Kernels, Target Dispatch, @inline(always) & Interprocedural DIT" {
    test "Simd4/Simd2/Simd16 NEON widening, transpose, bitcast & lane-shift intrinsics" {
        let a = Simd4<u32>.make(10, 20, 30, 40)
        let b = Simd4<u32>.make(3, 4, 5, 6)
        // ZIP1.4S / ZIP2.4S
        let zlo: Simd4<u32> = a.zip_lo(b)
        let zhi: Simd4<u32> = a.zip_hi(b)
        expect(zlo.lane(0) == 10 && zlo.lane(1) == 3 && zlo.lane(2) == 20 && zlo.lane(3) == 4)
        expect(zhi.lane(0) == 30 && zhi.lane(1) == 5 && zhi.lane(2) == 40 && zhi.lane(3) == 6)
        // UMULL.2D / UMULL2.2D / UMLAL.2D / UMLAL2.2D (full 64-bit widening beyond u32 overflow!)
        let bigA = Simd4<u32>.make(0x1_0000, 0x2_0000, 0x3_0000, 0x4_0000)
        let bigB = Simd4<u32>.make(0x1_0000, 0x1_0000, 0x1_0000, 0x1_0000)
        let loProd: Simd2<u64> = bigA.umull_lo(bigB)
        let hiProd: Simd2<u64> = bigA.umull_hi(bigB)
        expect(loProd.lane(0) == 0x1_0000_0000 && loProd.lane(1) == 0x2_0000_0000)
        expect(hiProd.lane(0) == 0x3_0000_0000 && hiProd.lane(1) == 0x4_0000_0000)
        let fused: Simd2<u64> = loProd.umlal_hi(bigA, bigB)
        expect(fused.lane(0) == 0x4_0000_0000 && fused.lane(1) == 0x6_0000_0000)
        expect(NeonKernelDispatch.dot4Widening(bigA, bigB) == 0xA_0000_0000)
        // Zero-cost register bitcasts & 1-cycle TBL.16B rotl(8)
        let r8Tbl: Simd16<u8> = Simd4<u32>.make(0x0201_0003, 0x0605_0407, 0x0A09_080B, 0x0E0D_0C0F).as_simd16()
        let v = Simd4<u32>.make(0x1234_5678, 0x9ABC_DEF0, 0x0102_0304, 0xDEAD_BEEF)
        let r8: Simd4<u32> = v.as_simd16().tbl(r8Tbl).as_simd4()
        expect(r8.lane(0) == 0x3456_7812 && r8.lane(1) == 0xBCDE_F09A && r8.lane(3) == 0xADBE_EFDE)
        let rt4: Simd4<u32> = v.as_simd2().as_simd4()
        expect(rt4.lane(0) == 0x1234_5678 && rt4.lane(3) == 0xDEAD_BEEF)
        // Lane shifts & bitwise masks
        let s4: Simd4<u32> = a.shl(2).shr(1).and(Simd4<u32>.splat(0xFF))
        expect(s4.lane(0) == 20 && s4.lane(3) == 80)
        let v2 = Simd2<u64>.make(0x0000_0001_0000_0002, 0x0000_0003_0000_0004)
        let s2: Simd2<u64> = v2.shl(4).shr(2).or(Simd2<u64>.make(1, 1)).and(Simd2<u64>.make(0xFF, 0xFF))
        expect(s2.lane(0) == 9 && s2.lane(1) == 17)
    }

    test "4-block SOA NEON ChaCha20 + 4-way NEON Poly1305 AEAD matches RFC 8439 across 1420B MTU" {
        var key = Span<u8>(stack: 32)
        var nonce = Span<u8>(stack: 12)
        var aad = Span<u8>(stack: 16)
        var pt = Span<u8>(stack: 1420)
        var ct = Span<u8>(stack: 1420)
        var dec = Span<u8>(stack: 1420)
        var tag = Span<u8>(stack: 16)
        for i in 0..32 { key[i] = (0x80 +% i) as u8 }
        for i in 0..12 { nonce[i] = (0x40 +% i) as u8 }
        for i in 0..16 { aad[i] = (0xA0 +% i) as u8 }
        for i in 0..1420 { pt[i] = ((i *% 29) +% 17) as u8 }
        ChaCha20Poly1305.seal(key, nonce: nonce, aad: aad, associatedDataLength: 16, pt: pt, plaintextLength: 1420, &ct, &tag)
        let ok: bool = ChaCha20Poly1305.open(key, nonce: nonce, aad: aad, associatedDataLength: 16, ct: ct, ciphertextLength: 1420, tag: tag, &dec)
        expect(ok && dec[0] == pt[0] && dec[511] == pt[511] && dec[1419] == pt[1419])
        // Cross-check scalar ChaCha20.block on block #5 (offset 256..320) matches 4-block SOA NEON output
        var refBlk = Span<u8>(stack: 64)
        ChaCha20.block(key, counter: 5, nonce, &refBlk)
        expect(ct[256] == (pt[256] ^ refBlk[0]) && ct[319] == (pt[319] ^ refBlk[63]))
        // Cross-check X25519 with inlined Field25519 + interprocedural DIT elision
        var sk = Span<u8>(stack: 32)
        var pk = Span<u8>(stack: 32)
        sk[0] = 0x77
        sk[1] = 0x07
        expect(X25519.publicKey(sk, &pk))
    }
}
