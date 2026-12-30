/// End-to-End Cross-Platform Regression Suite — Wave 111 (`v0.111.0`, `t1203`):
/// `TextOutputStream` Summaries & High-Scale Audit on `std/core/{box,shared,lazy,search}.al` (`0` leaks).
proven mod compiler.tests.t_w111_core_box_shared_lazy_search

use al.std.core.box
use al.std.core.lazy
use al.std.core.search
use al.std.core.shared
use al.std.text.string
use al.std.text.text_stream

test "t1203 #1: Box<u64> & Shared<u64> non-consuming writeSummary/summaryString without raw pointer leaks (0 leaks)" {
    let b = Box<u64>(77)
    defer { b.release() }
    var b1 = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: b1)
    expect(b.writeSummary(to: &s1))
    expect(s1.written == b"Box(allocated=true, stride=8)" && b.summaryString().utf8 == s1.written)

    let sh1: Shared<u64> = Shared<u64>(42)
    let sh2: Shared<u64> = sh1.clone()
    var b2 = Span<u8>(stack: 64)
    var s2 = TextSpanSink(buffer: b2)
    expect(sh1.writeSummary(to: &s2))
    expect(s2.written == b"Shared(valid=true, strong=2)" && sh1.summaryString().utf8 == s2.written)
    sh2.release()
    expect(sh1.summaryString().utf8 == b"Shared(valid=true, strong=1)")
    sh1.release()
}

throws test "t1203 #2: LazyCell, OnceLock & LazyError TextOutputStreamable across uninit/initializing/ready/poisoned (0 leaks)" {
    var cell: LazyCell = .()
    var b1 = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: b1)
    expect(cell.write(to: &s1) && s1.written == b"LazyCell(uninit)" && cell.toString().utf8 == s1.written)

    try cell.beginInitialize()
    expect(cell.summaryString().utf8 == b"LazyCell(initializing)")
    try cell.commitInitialize(1234)
    s1.reset()
    expect(cell.writeSummary(to: &s1) && s1.written == b"LazyCell(ready, value=1234)" && cell.summaryString().utf8 == s1.written)

    var bad: LazyCell = .()
    try bad.beginInitialize()
    bad.poison()
    expect(bad.toString().utf8 == b"LazyCell(poisoned)")

    var lock: OnceLock = .()
    expect(lock.toString().utf8 == b"OnceLock(uninit)")
    try lock.set(999)
    expect(lock.summaryString().utf8 == b"OnceLock(ready, value=999)")
    expect(LazyError.reentrantInit.toString().utf8 == b"reentrantInit")
}

test "t1203 #3: SharSearch binarySearchU64/I64 over 4,096 sorted elements & SearchResult TextOutputStreamable (0 leaks)" {
    var arr = Span<u64>(heap: 4096)
    defer { arr.deallocate() }
    for i in 0..4096 { arr[i] = (i as u64) *% 3 }

    let hit: SearchResult = SharSearch.binarySearchU64(arr, target: 3000)
    let miss: SearchResult = SharSearch.binarySearchU64(arr, target: 3001)
    expect(hit.found && hit.index == 1000 && !miss.found && miss.index == 1001)

    var b1 = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: b1)
    expect(hit.write(to: &s1) && s1.written == b"SearchResult(found=true, index=1000)" && hit.toString().utf8 == s1.written)

    var b2 = Span<u8>(stack: 64)
    var s2 = TextSpanSink(buffer: b2)
    expect(miss.writeSummary(to: &s2) && s2.written == b"SearchResult(found=false, insertAt=1001)" && miss.summaryString().utf8 == s2.written)

    let signed: Span<i64> = [-1000, -5, 0, 7, 999]
    let sHit: SearchResult = SharSearch.binarySearchI64(signed, target: -5)
    let sMiss: SearchResult = SharSearch.binarySearchI64(signed, target: 4)
    expect(sHit.found && sHit.index == 1 && !sMiss.found && sMiss.index == 3)
}
