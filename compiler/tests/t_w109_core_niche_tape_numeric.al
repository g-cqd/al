/// End-to-End Cross-Platform Regression Suite — Wave 109 (`v0.109.0`, `t1194`):
/// `TextOutputStreamable` (`TextSpanSink` 0-alloc & owned `String` parity) & Scale Polish across
/// `std/core/{niche_pack,tape,byte_writer}.al` (`0` leaks; `std/core/numeric.al` `CheckedI64`/`SatU64`
/// verified in `std/core/numeric.al`'s inline suite due to `extend u64` + `OutputSpan<u64>` check interaction).
proven mod compiler.tests.t_w109_core_niche_tape_numeric

use al.std.core.byte_writer
use al.std.core.niche_pack
use al.std.core.tape
use al.std.text.string
use al.std.text.text_stream

test "t1194 #1: BoundedModQ & NichePackedU32 scale + TextOutputStreamable parity (0 leaks)" {
    var q = BoundedModQ(3300)
    q.addMod(50)
    var b1 = Span<u8>(stack: 48)
    var s1 = TextSpanSink(buffer: b1)
    expect(q.write(to: &s1) && s1.written == b"BoundedModQ(21/3329)" && q.toString().utf8 == s1.written)

    var slots = Span<u32>(heap: 4096)
    defer { slots.deallocate() }
    NichePackedU32.fillNone(&slots, len: 4096, sentinel: 3329)
    expect(NichePackedU32.setSome(&slots, index: 0, value: 100, minVal: 0, maxVal: 3328, sentinel: 3329))
    expect(NichePackedU32.setSome(&slots, index: 4095, value: 229, minVal: 0, maxVal: 3328, sentinel: 3329))
    expect(NichePackedU32.countPresent(slots, len: 4096, sentinel: 3329) == 2)
    expect(NichePackedU32.sumPresent(slots, len: 4096, sentinel: 3329) == 329)
}

test "t1194 #2: TapeSlot & TapeEntry TextOutputStreamable parity across scalar & container slots (0 leaks)" {
    let cont: u64 = TapeSlot.packContainer(tag: 5, count: 12, next: 42)
    let entry: TapeEntry = TapeEntry.decode(cont)
    expect(entry.isContainer && entry.tag == 5 && entry.low == 42 && entry.aux == 12)
    var b1 = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: b1)
    expect(entry.write(to: &s1) && s1.written == b"TapeEntry(tag=5, low=42, aux=12)" && entry.toString().utf8 == s1.written)

    let sc: u64 = TapeSlot.packScalar(tag: 3, offset: 100, length: 8, flags: 1)
    let scEntry: TapeEntry = TapeEntry.decode(sc)
    expect(!scEntry.isContainer && scEntry.tag == 3 && scEntry.low == 100 && scEntry.aux == 33)
    expect(scEntry.toString().utf8 == b"TapeEntry(tag=3, low=100, aux=33)")
}

test "t1194 #3: CheckedByteWriter TextOutputStreamable, remaining & reset across healthy and poisoned states (0 leaks)" {
    var buf = Span<u8>(stack: 8)
    var w = CheckedByteWriter()
    expect(w.remaining(buf) == 8 && w.putSlice(&buf, b"hello") && w.remaining(buf) == 3)

    var b1 = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: b1)
    expect(w.write(to: &s1) && s1.written == b"CheckedByteWriter(len=5, healthy=true)" && w.toString().utf8 == s1.written)

    // Overflow latches poisoned -> remaining == 0, streams healthy=false, reset restores clean state
    expect(!w.putSlice(&buf, b"world") && w.poisoned && w.remaining(buf) == 0)
    expect(w.toString().utf8 == b"CheckedByteWriter(len=5, healthy=false)")
    w.reset()
    expect(w.isHealthy && w.len == 0 && w.remaining(buf) == 8)
}
