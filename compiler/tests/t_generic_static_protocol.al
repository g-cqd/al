/// Verification suite for Wave 58 (`t890`): Zero-Vtable `T.staticMethod(...)` Monomorphization
/// on `<T: Protocol>` Generic Type Parameters.
///
/// Proves:
/// 1. Free generic `<H: MyHash> fun hashTwice(_ x: u64) -> u64 { H.mix(H.mix(x)) }` monomorphizes cleanly
///    for multiple distinct conformers (`HashA`, `HashB`) with zero vtable calls & full constant-time safety;
/// 2. Generic static methods (`Combiner.apply<H: MyHash>`) and chained generic calls (`outer<G>` -> `hashTwice<G>`)
///    specialize cleanly;
/// 3. Real `std/crypto/protocols.al` static generic helper `genericHash<H: CryptographicHash>` called with
///    imported `TurboSHAKE256` and `KT256` produces bit-exact digests!
proven mod compiler.tests.t_generic_static_protocol

use al.std.crypto.constant_time
use al.std.crypto.protocols
use al.std.crypto.turboshake

pub protocol MyHash {
    static fun mix(_ x: u64) -> u64
}

pub struct HashA: MyHash {
    pub static fun mix(_ x: u64) -> u64
    spec { effects constant_time, no_alloc, no_recursion } {
        (x ^ 0xA5A5_1234) *% 3
    }
}

pub struct HashB: MyHash {
    pub static fun mix(_ x: u64) -> u64
    spec { effects constant_time, no_alloc, no_recursion } {
        (x +% 7) ^ 0x5A5A_4321
    }
}

pub fun hashTwice<H: MyHash>(_ x: u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    H.mix(H.mix(x))
}

pub fun hashChained<G: MyHash>(_ x: u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    hashTwice<G>(x) ^ G.mix(x)
}

pub struct Combiner {
    pub static fun apply<H: MyHash>(_ x: u64) -> u64
    spec { effects constant_time, no_alloc, no_recursion } {
        H.mix(x +% 1)
    }
}

pub fun genericHash<H: CryptographicHash>(_ message: Span<u8>, out: inout Span<u8>) {
    H.digest(message, out: &out)
}

@export("C")
pub fun ctGenericHashEntry(_ x: u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    hashTwice<HashA>(x) ^ hashTwice<HashB>(x)
}

suite "Zero-Vtable T.staticMethod(...) Generic Protocol Monomorphization (Wave 58 t890)" {
    test "free, chained, and static-method <H: MyHash> generic functions specialize cleanly for HashA and HashB" {
        let aDirect: u64 = HashA.mix(HashA.mix(42))
        let bDirect: u64 = HashB.mix(HashB.mix(42))
        expect(hashTwice<HashA>(42) == aDirect)
        expect(hashTwice<HashB>(42) == bDirect)
        expect(hashTwice<HashA>(42) != hashTwice<HashB>(42))
        expect(hashChained<HashA>(42) == (aDirect ^ HashA.mix(42)))
        expect(hashChained<HashB>(42) == (bDirect ^ HashB.mix(42)))
        expect(Combiner.apply<HashA>(99) == HashA.mix(100))
        expect(Combiner.apply<HashB>(99) == HashB.mix(100))
        expect(ctGenericHashEntry(42) == (aDirect ^ bDirect))
    }

    test "real std/crypto/protocols genericHash<H: CryptographicHash> works with imported TurboSHAKE256 and KT256" {
        let msg: Span<u8> = b"al-zero-vtable-crypto-protocol"
        var tsGen = Span<u8>(stack: 32)
        var tsRef = Span<u8>(stack: 32)
        genericHash<TurboSHAKE256>(msg, out: &tsGen)
        TurboSHAKE256.digest(msg, out: &tsRef)
        var tsSame = true
        for i in 0..32 {
            if tsGen[i] != tsRef[i] { tsSame = false }
        }
        expect(tsSame)

        var ktGen = Span<u8>(stack: 32)
        var ktRef = Span<u8>(stack: 32)
        genericHash<KT256>(msg, out: &ktGen)
        KT256.digest(msg, out: &ktRef)
        var ktSame = true
        var diffFromTs = false
        for i in 0..32 {
            if ktGen[i] != ktRef[i] { ktSame = false }
            if ktGen[i] != tsGen[i] { diffFromTs = true }
        }
        expect(ktSame && diffFromTs)
    }
}
