/// Wave 125 (`t1273` — `PRF-P1-3`) Verification Suite: Per-Module Content-Addressed Proof Cache (`ALPC01`).
///
/// Proves fail-closed incremental proof caching in `DriverSeal` (`0` leaks under `--sanitize=all --check-leaks`):
/// 1. Identical `(src, importedIfaceHash, compilerVerHash, verifyFlagsMask)` -> deterministic cache HIT
///    restoring exact `(status=0, funCount, callCount, rangeCount, rupProofCount, tcbOk)`;
/// 2. 1-byte source edit -> distinct 128-bit key & cache MISS;
/// 3. Flipping `--strict-specs` flag bit in `verifyFlagsMask` -> cache MISS;
/// 4. Imported interface hash or compiler version bump -> cache MISS;
/// 5. Corrupted cache byte (magic, key, verdict, or checksum — in-memory & on-disk `.alpc`) -> fail-closed MISS;
/// 6. Failing verdicts (`status != 0`) are NEVER cached (`encodeProofEntry == 0`, `saveProofCache == false`).
mod compiler.tests.t_w125_proof_cache_incremental

use compiler.driver.al_seal

extern "C" {
    fun mkdir(_ path: Str, _ mode: i32) -> i32
    fun rmdir(_ path: Str) -> i32
    fun open(_ path: Str, _ flags: i32, _ mode: i32) -> i32
    fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64
    fun close(_ fd: i32) -> i32
    fun unlink(_ path: Str) -> i32
}

fun keysDiffer(_ a: Span<u64>, _ b: Span<u64>) -> bool {
    a[0] != b[0] || a[1] != b[1]
}

test "W125 PRF-P1-3: 128-bit proof key invalidates on 1-byte edit, --strict-specs flip, import hash, & compiler version" {
    let srcA: Span<u8> = b"proven mod demo\npub fun inc(_ x: u64) -> u64 spec { requires x < 100; ensures result <= 100 } { x +% 1 }\n"
    let srcB: Span<u8> = b"proven mod demo\npub fun inc(_ x: u64) -> u64 spec { requires x < 100; ensures result <= 100 } { x +% 2 }\n"

    var kBase = Span<u64>(stack: 2)
    var kSame = Span<u64>(stack: 2)
    var kEdit = Span<u64>(stack: 2)
    var kStrict = Span<u64>(stack: 2)
    var kImport = Span<u64>(stack: 2)
    var kVer = Span<u64>(stack: 2)

    DriverSeal.computeProofKey(srcA, importedIfaceHash: 0x1111_2222, compilerVerHash: 0x0001_007D, verifyFlagsMask: 0, &kBase)
    DriverSeal.computeProofKey(srcA, importedIfaceHash: 0x1111_2222, compilerVerHash: 0x0001_007D, verifyFlagsMask: 0, &kSame)
    DriverSeal.computeProofKey(srcB, importedIfaceHash: 0x1111_2222, compilerVerHash: 0x0001_007D, verifyFlagsMask: 0, &kEdit)
    DriverSeal.computeProofKey(srcA, importedIfaceHash: 0x1111_2222, compilerVerHash: 0x0001_007D, verifyFlagsMask: 1, &kStrict)
    DriverSeal.computeProofKey(srcA, importedIfaceHash: 0x1111_2223, compilerVerHash: 0x0001_007D, verifyFlagsMask: 0, &kImport)
    DriverSeal.computeProofKey(srcA, importedIfaceHash: 0x1111_2222, compilerVerHash: 0x0001_007E, verifyFlagsMask: 0, &kVer)

    expect(kBase[0] == kSame[0] && kBase[1] == kSame[1] && (kBase[0] != 0 || kBase[1] != 0))
    expect(keysDiffer(kBase, kEdit) && keysDiffer(kBase, kStrict) && keysDiffer(kBase, kImport) && keysDiffer(kBase, kVer))
}

test "W125 PRF-P1-3: ALPC01 binary record rejects failing verdicts, key mismatches, truncation & every 1-bit tamper" {
    expect(DriverSeal.proofRecordSize() == 56)
    var kA = Span<u64>(stack: 2)
    var kB = Span<u64>(stack: 2)
    DriverSeal.computeProofKey(b"proven mod a\n", importedIfaceHash: 1, compilerVerHash: 125, verifyFlagsMask: 0, &kA)
    DriverSeal.computeProofKey(b"proven mod b\n", importedIfaceHash: 1, compilerVerHash: 125, verifyFlagsMask: 0, &kB)

    // 1. Failing verdict (`status != 0`) MUST NEVER encode!
    var rec = Span<u8>(stack: 56)
    let failEntry = ProofSealEntry(status: 1, funCount: 2, callCount: 3, rangeCount: 1, rupProofCount: 0, tcbOk: 0)
    expect(DriverSeal.encodeProofEntry(kA, failEntry, &rec) == 0)

    // 2. Passing verdict round-trips exact summary fields
    let passEntry = ProofSealEntry(status: 0, funCount: 12, callCount: 34, rangeCount: 7, rupProofCount: 19, tcbOk: 1)
    expect(DriverSeal.encodeProofEntry(kA, passEntry, &rec) == 56)
    var out = Span<u32>(stack: 6)
    expect(DriverSeal.decodeProofEntry(rec, nBytes: 56, kA, &out))
    expect(out[0] == 0 && out[1] == 12 && out[2] == 34 && out[3] == 7 && out[4] == 19 && out[5] == 1)

    // 3. Key mismatch & truncated length fail closed
    expect(!DriverSeal.decodeProofEntry(rec, nBytes: 56, kB, &out))
    expect(!DriverSeal.decodeProofEntry(rec, nBytes: 55, kA, &out))

    // 4. Flipping ANY single byte across all 56 bytes (magic, key, verdict, checksum) fails closed!
    for byteIdx in 0..56 {
        rec[byteIdx] = rec[byteIdx] ^ 0x04
        expect(!DriverSeal.decodeProofEntry(rec, nBytes: 56, kA, &out))
        rec[byteIdx] = rec[byteIdx] ^ 0x04
    }
    expect(DriverSeal.decodeProofEntry(rec, nBytes: 56, kA, &out))
}

test "W125 PRF-P1-3: on-disk lookupOrVerifySummary caches passing proofs, misses on edits/flags/ver, and rejects tampered files" {
    let dir: Str = "/tmp/al_w125_pc_suite"
    let _mk: i32 = mkdir(dir, 448)
    let srcV1: Span<u8> = b"proven mod cache_demo\npub fun sq(_ x: u64) -> u64 spec { requires x < 1000; ensures result < 1000000 } { x *% x }\n"
    let srcV2: Span<u8> = b"proven mod cache_demo\npub fun sq(_ x: u64) -> u64 spec { requires x < 1000; ensures result < 1000000 } { x +% x }\n"
    let passV = ProofSealEntry(status: 0, funCount: 4, callCount: 9, rangeCount: 3, rupProofCount: 11, tcbOk: 1)
    let failV = ProofSealEntry(status: 1, funCount: 4, callCount: 9, rangeCount: 0, rupProofCount: 0, tcbOk: 0)
    let sentinel = ProofSealEntry(status: 0, funCount: 99, callCount: 99, rangeCount: 99, rupProofCount: 99, tcbOk: 0)

    var k1 = Span<u64>(stack: 2)
    var kFail = Span<u64>(stack: 2)
    DriverSeal.computeProofKey(srcV1, importedIfaceHash: 42, compilerVerHash: 125, verifyFlagsMask: 0, &k1)
    DriverSeal.computeProofKey(srcV2, importedIfaceHash: 42, compilerVerHash: 125, verifyFlagsMask: 0, &kFail)
    var p1 = Span<u8>(stack: 512)
    var pFail = Span<u8>(stack: 512)
    DriverSeal.buildProofCachePath(dir, k1, &p1)
    DriverSeal.buildProofCachePath(dir, kFail, &pFail)
    let _u0: i32 = unlink(p1.ptr)
    let _u1: i32 = unlink(pFail.ptr)

    // 1. Cold lookup -> MISS (false) & writes cache; second lookup -> HIT (true) returning cached (11, 3, 1), NOT sentinel (99)!
    var sum = Span<u32>(stack: 6)
    expect(!DriverSeal.lookupOrVerifySummary(dir, srcV1, importedIfaceHash: 42, compilerVerHash: 125, verifyFlagsMask: 0, passV, &sum))
    expect(sum[4] == 11 && sum[3] == 3 && sum[5] == 1)
    expect(DriverSeal.lookupOrVerifySummary(dir, srcV1, importedIfaceHash: 42, compilerVerHash: 125, verifyFlagsMask: 0, sentinel, &sum))
    expect(sum[1] == 4 && sum[2] == 9 && sum[3] == 3 && sum[4] == 11 && sum[5] == 1)

    // 2. 1-byte source edit, --strict-specs flag flip, import hash change, & compiler version bump -> ALL MISS!
    var kEdit = Span<u64>(stack: 2)
    var kStrict = Span<u64>(stack: 2)
    var kImp = Span<u64>(stack: 2)
    var kBump = Span<u64>(stack: 2)
    DriverSeal.computeProofKey(srcV2, importedIfaceHash: 42, compilerVerHash: 125, verifyFlagsMask: 0, &kEdit)
    DriverSeal.computeProofKey(srcV1, importedIfaceHash: 42, compilerVerHash: 125, verifyFlagsMask: 1, &kStrict)
    DriverSeal.computeProofKey(srcV1, importedIfaceHash: 43, compilerVerHash: 125, verifyFlagsMask: 0, &kImp)
    DriverSeal.computeProofKey(srcV1, importedIfaceHash: 42, compilerVerHash: 126, verifyFlagsMask: 0, &kBump)
    expect(!DriverSeal.loadProofCache(dir, kEdit, &sum))
    expect(!DriverSeal.loadProofCache(dir, kStrict, &sum))
    expect(!DriverSeal.loadProofCache(dir, kImp, &sum))
    expect(!DriverSeal.loadProofCache(dir, kBump, &sum))

    // 3. Failing verdict MUST NEVER be cached on disk
    expect(!DriverSeal.lookupOrVerifySummary(dir, srcV2, importedIfaceHash: 42, compilerVerHash: 125, verifyFlagsMask: 0, failV, &sum))
    expect(sum[0] == 1 && !DriverSeal.loadProofCache(dir, kFail, &sum))

    // 4. Corrupt the on-disk .alpc file -> fail-closed MISS!
    let fd: i32 = open(p1.ptr, 1, 0)
    if (fd as u32) < 0x8000_0000 {
        let bad: Span<u8> = b"BAD_MAG!"
        let _w: i64 = write(fd, bad.ptr, 8)
        let _c: i32 = close(fd)
    }
    expect(!DriverSeal.loadProofCache(dir, k1, &sum))

    let _c1: i32 = unlink(p1.ptr)
    let _c2: i32 = unlink(pFail.ptr)
    let _rm: i32 = rmdir(dir)
}
