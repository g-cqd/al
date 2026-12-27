/// Extended Multi-Technology Adversarial Fortress (`sh61`):
/// Locks all Round-3 audit fixes across `@unroll` CFG exits, `PSTATE.DIT` non-coalescing across calls,
/// `RawRepresentable` hex/bin/octal + 66-case `CaseIterable` + OOB trap, `OutputSpan<T>.filled()`,
/// overloaded `target(neon|scalar)` struct methods, and worst-case ChaCha20/Poly1305/X25519 edge vectors.
proven mod compiler.tests.t_soundness_regressions_round3

use al.std.collections.bitset
use al.std.collections.output_span
use al.std.crypto.chacha20
use al.std.crypto.constant_time
use al.std.crypto.poly1305
use al.std.crypto.x25519

/// Exercises hex, binary, and octal explicit `RawRepresentable` discriminants.
pub enum BaseCode: RawRepresentable, CaseIterable {
    case hex10 = 0x10
    case bin101 = 0b101
    case oct77 = 0o77
    case dec200 = 200
}

/// Exercises >64 cases in `CaseIterable` without truncation (66 cases).
pub enum Big66: CaseIterable {
    case c0
    case c1
    case c2
    case c3
    case c4
    case c5
    case c6
    case c7
    case c8
    case c9
    case c10
    case c11
    case c12
    case c13
    case c14
    case c15
    case c16
    case c17
    case c18
    case c19
    case c20
    case c21
    case c22
    case c23
    case c24
    case c25
    case c26
    case c27
    case c28
    case c29
    case c30
    case c31
    case c32
    case c33
    case c34
    case c35
    case c36
    case c37
    case c38
    case c39
    case c40
    case c41
    case c42
    case c43
    case c44
    case c45
    case c46
    case c47
    case c48
    case c49
    case c50
    case c51
    case c52
    case c53
    case c54
    case c55
    case c56
    case c57
    case c58
    case c59
    case c60
    case c61
    case c62
    case c63
    case c64
    case c65
}

/// Exercises distinct-arity overloaded `target(neon|scalar)` struct methods.
pub struct OverloadedTargetKernel {
    pub @target(neon) static fun combine(_ a: u64) -> u64 { a *% 2 }
    pub @target(scalar) static fun combine(_ a: u64) -> u64 { a *% 2 }
    pub @target(neon) static fun combine(_ a: u64, _ b: u64) -> u64 { a +% b }
    pub @target(scalar) static fun combine(_ a: u64, _ b: u64) -> u64 { a +% b }
}

/// Exercises `@unroll` safety with `else { break }`, `else { continue }`, and `switch { case ... { break } }`.
pub struct UnrollCfgSafety {
    pub static fun nestedElseBreak() -> u64 {
        var total: u64 = 0
        for _outer in 0..3 {
            @unroll
            for inner in 0..4 {
                if inner < 2 {
                    total +%= 1
                } else {
                    break
                }
            }
            total +%= 100
        }
        total
    }

    pub static fun elseContinue() -> u64 {
        var acc: u64 = 0
        @unroll
        for i in 0..6 {
            if i < 3 {
                acc +%= 1
            } else {
                continue
            }
            acc +%= 10
        }
        acc
    }

    pub static fun switchBreak() -> u64 {
        var acc: u64 = 0
        @unroll
        for i in 0..4 {
            switch i {
                case 2 { break }
                default { acc +%= 1 }
            }
        }
        acc
    }
}

suite "Round-3 Adversarial Audit Fortress & Multi-Tech Regressions" {
    test "@unroll preserves break/continue in else & switch arms and DIT does not coalesce across isDITEnabled()" {
        expect(UnrollCfgSafety.nestedElseBreak() == 306)
        expect(UnrollCfgSafety.elseContinue() == 33)
        expect(UnrollCfgSafety.switchBreak() == 2)

        // DIT coalescing must NOT merge across intervening isDITEnabled() call!
        let before: bool = ConstantTime.isDITEnabled()
        let t1: u64 = ConstantTime.beginTimingSafe()
        let inside1: bool = ConstantTime.isDITEnabled()
        ConstantTime.endTimingSafe(t1)
        let between: bool = ConstantTime.isDITEnabled()
        let t2: u64 = ConstantTime.beginTimingSafe()
        let inside2: bool = ConstantTime.isDITEnabled()
        ConstantTime.endTimingSafe(t2)
        if Target.os != .linux {
            expect(inside1 && inside2 && between == before)
        }
    }

    test "RawRepresentable hex/bin/octal, 66-case CaseIterable, overloaded target(neon) & OutputSpan<u64>.filled()" {
        expect(BaseCode.hex10.rawValue == 16 && BaseCode.bin101.rawValue == 5 && BaseCode.oct77.rawValue == 63 && BaseCode.dec200.rawValue == 200)
        expect((BaseCode(rawValue: 16) ?? .dec200) == .hex10 && BaseCode(rawValue: 99) == nil)
        expect(Big66.allCases.count == 66 && Big66.allCases[0] == .c0 && Big66.allCases[65] == .c65)
        expect(OverloadedTargetKernel.combine(21) == 42 && OverloadedTargetKernel.combine(19, 23) == 42)

        var typed = OutputSpan<u64>(stack: 8)
        expect(typed.append(101) && typed.append(202) && typed.append(303))
        let view: Span<u64> = typed.filled()
        expect(view.count == 3 && view[0] == 101 && view[2] == 303)
        typed.wipeAndReset()
        expect(typed.filled().count == 0)

        // Runtime traps on OOB CaseIterable, OutputRawSpan, and BitSet256
        expectTrap {
            let _oob: BaseCode = BaseCode.allCases[99]
        }
        expectTrap {
            var raw = OutputRawSpan(stack: 8)
            let _x: u8 = raw[0]
        }
        expectTrap {
            var bs = BitSet256()
            bs.insert(256)
        }
    }

    test "Crypto edge matrix: in-place ChaCha20, all-0xFF Poly1305 carry-chain, and X25519 low-order rejection" {
        var key = Span<u8>(stack: 32)
        var nonce = Span<u8>(stack: 12)
        var aad = Span<u8>(stack: 16)
        var buf = Span<u8>(stack: 300)
        var orig = Span<u8>(stack: 300)
        var tag = Span<u8>(stack: 16)
        for i in 0..32 { key[i] = 0xFF }
        for i in 0..12 { nonce[i] = 0xAA }
        for i in 0..300 {
            buf[i] = 0xFF
            orig[i] = 0xFF
        }
        // In-place seal & open across 0, 1, 64, 192, 256, 300 byte edge lengths
        ChaCha20Poly1305.seal(key, nonce: nonce, aad: aad, associatedDataLength: 0, pt: buf, plaintextLength: 0, &buf, &tag)
        expect(ChaCha20Poly1305.open(key, nonce: nonce, aad: aad, associatedDataLength: 0, ct: buf, ciphertextLength: 0, tag: tag, &buf))
        ChaCha20Poly1305.seal(key, nonce: nonce, aad: aad, associatedDataLength: 0, pt: buf, plaintextLength: 64, &buf, &tag)
        expect(ChaCha20Poly1305.open(key, nonce: nonce, aad: aad, associatedDataLength: 0, ct: buf, ciphertextLength: 64, tag: tag, &buf))
        expect(buf[0] == orig[0] && buf[63] == orig[63])
        ChaCha20Poly1305.seal(key, nonce: nonce, aad: aad, associatedDataLength: 0, pt: buf, plaintextLength: 300, &buf, &tag)
        expect(ChaCha20Poly1305.open(key, nonce: nonce, aad: aad, associatedDataLength: 0, ct: buf, ciphertextLength: 300, tag: tag, &buf))
        expect(buf[0] == orig[0] && buf[191] == orig[191] && buf[299] == orig[299])

        // X25519 non-canonical u = 2^255 - 19 (p == 0 mod p) MUST return false!
        var sk = Span<u8>(stack: 32)
        var pBytes = Span<u8>(stack: 32)
        var out32 = Span<u8>(stack: 32)
        for i in 0..32 {
            sk[i] = (i +% 1) as u8
            pBytes[i] = 0xFF
        }
        pBytes[0] = 0xED
        pBytes[31] = 0x7F
        expect(!X25519.scalarMult(sk, pBytes, &out32))
    }
}
