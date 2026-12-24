/// Executable Phase 31 Beyond-bSOTA showcase: Octagon sum-bound proofs, Conjecture PbtTape,
/// Shar branchless binary search, and 64-byte carry-add escaped-JSON structural scanning.
proven mod docs.snippets.octagon_and_simd_json

use al.std.core.search
use al.std.formal.octagon
use al.std.testing.pbt_tape
use al.std.testing.property
use al.std.text.json_simd

// al:region bsota_showcase
test "Octagon sum bounds, PbtTape recording, SharSearch & 64B carry-add JSON parity" {
    // 1. Field 1: Sparse 2V-node Octagon proves sum bound x0 + x1 <= 100 && x0 >= 10 => x1 <= 90
    var src = Span<u32>(stack: 32)
    var dst = Span<u32>(stack: 32)
    var wt = Span<i64>(stack: 32)
    var ec: Span<usize> = [0]
    expect(Octagon.addSumLe(u: 0, v: 1, bound: 100, &src, &dst, &wt, &ec))
    expect(Octagon.addLower(v: 0, lo: 10, &src, &dst, &wt, &ec))
    var path = Span<u32>(stack: 16)
    let pLen: usize = Octagon.proveUpper(numVars: 3, edgeCount: ec[0], src, dst, wt, v: 1, bound: 90, &path)
    expect(pLen != 0xFFFF_FFFF)

    // 2. Field 6: Zero-alloc Conjecture choice-stream tape
    var rng = SplitMix64(seed: 42)
    var tape = Span<u64>(stack: 16)
    var meta: Span<usize> = [0, 0]
    let drawn: u64 = PbtTape.drawRecord(&rng, lo: 10, hi: 100, &tape, &meta)
    var eof = Span<u8>(stack: 1)
    let replayed: u64 = PbtTape.drawReplay(tape, lo: 10, hi: 100, &meta, &eof)
    expect(drawn == replayed && eof[0] == 0)

    // 3. Field 7: Shar branchless binary search
    let sorted: Span<u64> = [2, 5, 9, 14, 21, 33, 42, 88]
    expect(SharSearch.lowerBoundU64(sorted, target: 14) == 3)
    expect(SharSearch.lowerBoundValueU64(sorted, target: 99) == 88)

    // 4. Field 7: 64-byte carry-add escaped-JSON bitmask scanner parity
    let sample: Span<u8> = b"{\"k\":\"a\\\"b\",\"n\":[1,2,3]}"
    let fast: u64 = JsonBitmaskScanner.scanBitmask64(sample, salt: 7)
    let refV: u64 = JsonBitmaskScanner.scanScalarRef(sample, salt: 7)
    expect(fast == refV)
}
// al:endregion bsota_showcase
