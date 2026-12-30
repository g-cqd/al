/// Wave 124 (`t1263` — `PRF-P1-2` + `P1-3`): SwissTable `Dictionary` `Simd16<u8>` Control-Byte Probing
/// + Tier-1/2 RUP-Certified `ensures` Contracts Across `Dictionary`, `MLKEM`/`MLKEM1024`, `TLS13Schedule`, & `QUICWire`.
proven mod compiler.tests.t_w124_stdlib_specs_and_hashmap_simd

use al.std.collections.dictionary
use al.std.crypto.ml_kem
use al.std.net.quic.quic
use al.std.net.tls.tls13

suite "Wave 124 (t1263) — SwissTable Simd16 Probing & High-Assurance Stdlib Tier-1/2 RUP Contracts" {
    test "SwissTable Dictionary 16-way Simd16 tag/empty/avail masks & 0..512 insert/rehash/remove/collision parity (0 leaks)" {
        // 1. Direct Simd16<u8> control-byte matching helpers
        var ctrlBytes = Span<u8>(stack: 16)
        for i in 0..16 { ctrlBytes[i] = 0x80 }
        ctrlBytes[0] = 0x2A
        ctrlBytes[3] = 0xFE
        ctrlBytes[7] = 0x2A
        ctrlBytes[15] = 0x11
        let ctrl: Simd16<u8> = Simd16<u8>.load(ctrlBytes, at: 0)
        let tagMask: u32 = Dictionary<u64, u64>.matchTagMask(ctrl, tag: 0x2A)
        let emptyMask: u32 = Dictionary<u64, u64>.matchEmptyMask(ctrl)
        let availMask: u32 = Dictionary<u64, u64>.matchAvailableMask(ctrl)
        expect(tagMask == ((1 << 0) | (1 << 7)))
        expect((emptyMask & (1 << 1)) != 0 && (emptyMask & (1 << 0)) == 0 && (emptyMask & (1 << 3)) == 0)
        expect((availMask & (1 << 3)) != 0 && (availMask & (1 << 1)) != 0 && (availMask & (1 << 15)) == 0)

        // 2. Proved growth & probe-step helpers
        expect(Dictionary<u64, u64>.shouldGrow(occupied: 0, bucketCount: 0))
        expect(!Dictionary<u64, u64>.shouldGrow(occupied: 10, bucketCount: 16))
        expect(Dictionary<u64, u64>.shouldGrow(occupied: 13, bucketCount: 16))
        expect(Dictionary<u64, u64>.nextGrowthCapacity(oldCapacity: 0, liveCount: 0) == 16)
        expect(Dictionary<u64, u64>.nextGrowthCapacity(oldCapacity: 64, liveCount: 10) == 64)
        expect(Dictionary<u64, u64>.nextGrowthCapacity(oldCapacity: 64, liveCount: 40) == 128)
        expect(Dictionary<u64, u64>.nextGroupOffset(group: 60, nextJump: 16, mask: 63) == 12)

        // 3. Full 0..512 insert -> lookup -> delete evens -> tombstone-reclaim reinsert -> verify all 512 keys
        var d = Dictionary<u64, u64>(capacity: 16, k0: 0x0123_4567_89AB_CDEF, k1: 0xFEDC_BA98_7654_3210)
        defer { d.release() }
        expect(d.count == 0 && d.isEmpty && d.loadFactorPercent == 0)
        for i in 0..512 {
            let k: u64 = (i as u64) *% 2654435761 +% 1
            d.set(k, (i as u64) *% 17 +% 3)
        }
        expect(d.count == 512 && !d.isEmpty && d.capacity >= 512 && d.loadFactorPercent <= 88)
        for i in 0..512 {
            let k: u64 = (i as u64) *% 2654435761 +% 1
            expect(d.getOr(k, fallback: 0) == (i as u64) *% 17 +% 3)
        }
        // Delete all even indices (256 tombstones)
        for i in 0..256 {
            let k: u64 = ((i *% 2) as u64) *% 2654435761 +% 1
            let prev: u64? = d.remove(k)
            expect((prev ?? 0) == ((i *% 2) as u64) *% 17 +% 3)
        }
        expect(d.count == 256)
        // Re-insert evicted keys with updated values + verify odd keys untouched
        for i in 0..256 {
            let kEven: u64 = ((i *% 2) as u64) *% 2654435761 +% 1
            let kOdd: u64 = ((i *% 2 +% 1) as u64) *% 2654435761 +% 1
            d.set(kEven, ((i *% 2) as u64) *% 23 +% 9)
            expect(d.getOr(kOdd, fallback: 0) == ((i *% 2 +% 1) as u64) *% 17 +% 3)
        }
        expect(d.count == 512)
        for i in 0..256 {
            let kEven: u64 = ((i *% 2) as u64) *% 2654435761 +% 1
            expect(d.getOr(kEven, fallback: 0) == ((i *% 2) as u64) *% 23 +% 9)
        }
    }

    test "MLKEM/MLKEM1024, TLS13Schedule, & QUICWire Tier-1/2 RUP-certified helpers match RFC/FIPS specs" {
        // ML-KEM FIPS 203 exact modular & compression domain contracts
        expect(MLKEM.addModuloQ(3328, 1) == 0 && MLKEM.addModuloQ(100, 200) == 300)
        expect(MLKEM.subtractModuloQ(0, 1) == 3328 && MLKEM.subtractModuloQ(300, 100) == 200)
        expect(MLKEM1024.compressedDomain(bits: 5) == 32 && MLKEM1024.compressedDomain(bits: 11) == 2048)
        expect(MLKEM1024.compressedPolyBytes(bits: 5) == 160 && MLKEM1024.compressedPolyBytes(bits: 11) == 352)
        expect(MLKEM1024.compress5(3328) < 32 && MLKEM1024.compress11(3328) < 2048)
        var shortPk = Span<u8>(stack: 16)
        expect(!MLKEM1024.validatePublicKey(shortPk) && !MLKEM1024.validateSecretKey(shortPk))

        // TLS 1.3 RFC 8446 record limits & ciphertext expansion contracts
        expect(TLS13Schedule.recordLimit(isAESGCM: true) == 23_726_566)
        expect(TLS13Schedule.recordLimit(isAESGCM: false) == 4_611_686_018_427_387_903)
        expect(TLS13Schedule.remainingRecords(seq: 23_726_500, isAESGCM: true) == 66)
        expect(TLS13Schedule.remainingRecords(seq: 23_726_566, isAESGCM: true) == 0)
        expect(TLS13Schedule.maxCiphertextLength(plaintextLength: 0) == 17)
        expect(TLS13Schedule.maxCiphertextLength(plaintextLength: 16_384) == 16_401)

        // QUIC RFC 9000/9001 exact varint length, tag decode & packet-limit contracts
        expect(QUICWire.encodedLength(0) == 1 && QUICWire.encodedLength(63) == 1)
        expect(QUICWire.encodedLength(64) == 2 && QUICWire.encodedLength(16_383) == 2)
        expect(QUICWire.encodedLength(16_384) == 4 && QUICWire.encodedLength(1_073_741_823) == 4)
        expect(QUICWire.encodedLength(1_073_741_824) == 8)
        expect(QUICWire.wireLengthFromTag(0) == 1 && QUICWire.wireLengthFromTag(1) == 2)
        expect(QUICWire.wireLengthFromTag(2) == 4 && QUICWire.wireLengthFromTag(3) == 8)
        expect(QUICWire.remainingPackets(packetsEncrypted: 8_388_600, isAESGCM: true) == 8)
        expect(QUICWire.remainingPackets(packetsEncrypted: 8_388_608, isAESGCM: true) == 0)
    }
}
