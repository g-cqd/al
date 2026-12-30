/// End-to-End Cross-Platform Regression Suite — Wave 112 (`v0.112.0`, `t1208`):
/// `TextOutputStreamable` (`TextSpanSink` 0-alloc & owned `String` parity) & High-Scale Route Audit on
/// `std/concurrency/{atomic,parallel,thread}.al` & `std/net/lpm_poptrie.al` (`0` leaks, macOS + Linux + Wasm).
proven mod compiler.tests.t_w112_concurrency_poptrie_stream

use al.std.concurrency.atomic
use al.std.concurrency.parallel
use al.std.concurrency.thread
use al.std.net.lpm
use al.std.net.lpm_poptrie
use al.std.text.string
use al.std.text.text_stream

test "t1208 #1: MemoryOrder, ChunkRange & ThreadTopology TextOutputStreamable parity (0 leaks)" {
    let ord: MemoryOrder = .acquireRelease
    var b1 = Span<u8>(stack: 32)
    var s1 = TextSpanSink(buffer: b1)
    var str1 = String(capacity: 24)
    expect(ord.write(to: &s1) && ord.write(to: &str1) && s1.written == b"acquireRelease" && str1.utf8 == s1.written)
    var strSc = String(capacity: 24)
    expect(MemoryOrder.sequentialConsistent.write(to: &strSc) && strSc.utf8 == b"sequentialConsistent")

    let ch: ChunkRange = Parallel.workerRange(workerId: 1, totalLength: 1000, workers: 4)
    expect(!ch.isEmpty && ch.start == 256 && ch.end == 512 && ch.count == 256)
    var b2 = Span<u8>(stack: 64)
    var s2 = TextSpanSink(buffer: b2)
    expect(ch.write(to: &s2))
    expect(s2.written == b"ChunkRange(worker=1, range=256..512, count=256)" && ch.toString().utf8 == s2.written)

    let topo: ThreadTopology = ThreadTopology.fromCoreCount(12, cachelineBytes: 128)
    var b3 = Span<u8>(stack: 64)
    var s3 = TextSpanSink(buffer: b3)
    expect(topo.write(to: &s3))
    expect(s3.written == b"ThreadTopology(cpus=12, workers=12, cacheline=128)" && topo.toString().utf8 == s3.written)
    expect(WorkStealingDeque<u64>.stealVictim(3, attempt: 400, workers: 512) == 403)
}

test "t1208 #2: PoptrieIPv4 320-route high-scale table (>256 old cap) + PoptrieRouteResult TextOutputStreamable (0 leaks)" {
    var tbl = Span<u64>(heap: 640)
    var nodes = Span<u64>(heap: 4096)
    var leaves = Span<i32>(heap: 16_384)
    var ok = Span<u8>(stack: 1)
    defer {
        tbl.deallocate()
        nodes.deallocate()
        leaves.deallocate()
    }
    let m24 = CryptoKeyRouter.ipv4Mask(prefixLen: 24) as u64
    for i in 0..320 {
        let net: u32 = 0x0A00_0000 | ((i as u32) << 8)
        tbl[i *% 2] = ((net as u64) << 32) | m24
        tbl[i *% 2 +% 1] = (24 << 32) | ((i +% 1) as u64)
    }

    let pt: PoptrieIPv4 = PoptrieIPv4.buildFromTable(tbl, entryCount: 320, &nodes, &leaves, &ok)
    expect(ok[0] == 1 && pt.nodeCount > 1 && pt.leafCount >= 320 && pt.footprintBytes > 1000)

    var pBuf = Span<u8>(stack: 96)
    var pSink = TextSpanSink(buffer: pBuf)
    expect(pt.write(to: &pSink) && pt.toString().utf8 == pSink.written)

    let hit: PoptrieRouteResult = pt.lookupResult(0x0A01_3F05, nodes, leaves)
    let miss: PoptrieRouteResult = pt.lookupResult(0x0B00_0001, nodes, leaves)
    expect(hit.matched && hit.peerId == 320 && !miss.matched && miss.peerId == -1)

    var rBuf1 = Span<u8>(stack: 64)
    var rSink1 = TextSpanSink(buffer: rBuf1)
    expect(hit.write(to: &rSink1))
    expect(rSink1.written == b"PoptrieRouteResult(matched=true, peer=320)" && hit.toString().utf8 == rSink1.written)

    var rBuf2 = Span<u8>(stack: 64)
    var rSink2 = TextSpanSink(buffer: rBuf2)
    expect(miss.write(to: &rSink2))
    expect(rSink2.written == b"PoptrieRouteResult(matched=false)" && miss.toString().utf8 == rSink2.written)
}
