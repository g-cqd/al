/// Differential Oracle Runner for `al.std.formal.diff_graph.DiffGraph` vs official Z3 5.3.1 (`QF_LIA`).
///
/// Stdin protocol:
///   Line 1: mode (`solve`, `bound`, `replay_path`, or `replay_cycle`)
///   Line 2: `<numNodes> <edgeCount> [fromNode toNode bound]`
///   Line 3: `<edgeCount>` space-separated `src` node IDs
///   Line 4: `<edgeCount>` space-separated `dst` node IDs
///   Line 5: `<edgeCount>` space-separated signed `i64` weights
///   Line 6 (for `replay_path` / `replay_cycle`): space-separated edge IDs to replay.
mod fixtures.verify.claims.diff_graph_oracle_runner

use al.std.formal.diff_graph
use al.std.io.stdio

private fun readStdinAll(buf: inout Span<u8>) -> usize {
    var total: usize = 0
    var chunk = Span<u8>(stack: 8192)
    for total < buf.count limit 65_536 {
        let rem: usize = buf.count -% total
        let want: usize = rem < 8192 ? rem : 8192
        let got: i64 = FDStream.readSome(fd: 0, &chunk, maxLen: want)
        if got <= 0 {
            break
        }
        let gn = got as usize
        for i in 0..gn {
            buf[total +% i] = chunk[i]
        }
        total +%= gn
    }
    total
}

private fun findNl(_ buf: Span<u8>, from pos: usize, end: usize) -> usize {
    var p: usize = pos
    for p < end && buf[p] != '\n' {
        p +%= 1
    }
    p
}

private fun parseI64Token(_ buf: Span<u8>, start: usize, end: usize, outVal: inout Span<i64>) -> usize {
    var i: usize = start
    var neg: bool = false
    if i < end && buf[i] == '-' {
        neg = true
        i +%= 1
    }
    var acc: u64 = 0
    for _d in 0..20 {
        if i >= end || buf[i] < '0' || buf[i] > '9' {
            break
        }
        acc = (acc *% 10) +% ((buf[i] -% '0') as u64)
        i +%= 1
    }
    let sv = acc as i64
    outVal[0] = neg ? (0 -% sv) : sv
    i
}

private fun parseI64List(_ buf: Span<u8>, start: usize, end: usize, out: inout Span<i64>) -> usize {
    var count: usize = 0
    var i: usize = start
    var tmp = Span<i64>(stack: 1)
    for i < end && count < out.count {
        let b: u8 = buf[i]
        if b == '-' || (b >= '0' && b <= '9') {
            i = parseI64Token(buf, start: i, end: end, &tmp)
            out[count] = tmp[0]
            count +%= 1
        } else {
            i +%= 1
        }
    }
    count
}

private fun parseU32List(_ buf: Span<u8>, start: usize, end: usize, out: inout Span<u32>) -> usize {
    var count: usize = 0
    var i: usize = start
    var tmp = Span<i64>(stack: 1)
    for i < end && count < out.count {
        let b: u8 = buf[i]
        if b >= '0' && b <= '9' {
            i = parseI64Token(buf, start: i, end: end, &tmp)
            out[count] = tmp[0] as u32
            count +%= 1
        } else {
            i +%= 1
        }
    }
    count
}

private fun runSolveMode(n: usize, e: usize, _ src: Span<u32>, _ dst: Span<u32>, _ wt: Span<i64>) -> i32 {
    var dist = Span<i64>(stack: 256)
    var pred = Span<u32>(stack: 256)
    var meta: Span<u32> = [0]
    let res: u32 = DiffGraph.solve(numNodes: n, edgeCount: e, src, dst, wt, &dist, &pred, &meta)
    if res == 0 {
        let ok: bool = DiffGraph.checkSatModel(numNodes: n, edgeCount: e, src, dst, wt, dist)
        Console.println(ok ? "SAT_VERIFIED" : "SAT_BAD_MODEL")
        return ok ? 0 : 1
    }
    if res == 1 {
        var cyc = Span<u32>(stack: 256)
        let cLen: usize = DiffGraph.extractNegCycle(
            numNodes: n, edgeCount: e, src, dst, wt, pred, seedNode: meta[0], &cyc
        )
        let ok: bool = cLen > 0 && DiffGraph.replayNegCycle(
            numNodes: n, edgeCount: e, src, dst, wt, cyc, cycleLen: cLen
        )
        Console.println(ok ? "UNSAT_VERIFIED" : "UNSAT_NO_CYCLE")
        return ok ? 0 : 1
    }
    Console.println("UNKNOWN")
    0
}

private fun runBoundMode(
    n: usize,
    e: usize,
    _ src: Span<u32>,
    _ dst: Span<u32>,
    _ wt: Span<i64>,
    _ hdr: Span<i64>
) -> i32 {
    var path = Span<u32>(stack: 256)
    let pLen: usize = DiffGraph.proveUpperBound(
        numNodes: n, edgeCount: e, src, dst, wt,
        fromNode: hdr[2] as u32, toNode: hdr[3] as u32, bound: hdr[4], &path
    )
    if pLen != 0xFFFF_FFFF {
        let ok: bool = DiffGraph.replayDiffPath(
            numNodes: n, edgeCount: e, src, dst, wt, path,
            pathLen: pLen, fromNode: hdr[2] as u32, toNode: hdr[3] as u32, bound: hdr[4]
        )
        Console.println(ok ? "PROVED" : "PROVED_BAD_WITNESS")
        return ok ? 0 : 1
    }
    Console.println("NOT_PROVED")
    0
}

private fun runReplayMode(
    mLen: usize,
    n: usize,
    e: usize,
    _ src: Span<u32>,
    _ dst: Span<u32>,
    _ wt: Span<i64>,
    _ hdr: Span<i64>,
    _ raw: Span<u8>,
    wStart: usize,
    wEnd: usize
) -> i32 {
    var wit = Span<u32>(capacity: 512)
    let wLen: usize = parseU32List(raw, start: wStart, end: wEnd, &wit)
    if mLen == 11 {
        let ok: bool = DiffGraph.replayDiffPath(
            numNodes: n, edgeCount: e, src, dst, wt, wit,
            pathLen: wLen, fromNode: hdr[2] as u32, toNode: hdr[3] as u32, bound: hdr[4]
        )
        Console.println(ok ? "ACCEPTED" : "REJECTED")
        return ok ? 0 : 1
    }
    if mLen == 12 {
        let ok: bool = DiffGraph.replayNegCycle(
            numNodes: n, edgeCount: e, src, dst, wt, wit, cycleLen: wLen
        )
        Console.println(ok ? "ACCEPTED" : "REJECTED")
        return ok ? 0 : 1
    }
    2
}

/// Entry point dispatching `solve`, `bound`, `replay_path`, or `replay_cycle` from stdin.
pub fun main() -> i32 {
    var raw = Span<u8>(capacity: 262_144)
    let total: usize = readStdinAll(&raw)
    if total < 4 {
        return 2
    }
    var lines = Span<usize>(stack: 12)
    var cur: usize = 0
    for idx in 0..6 {
        let nl: usize = findNl(raw, from: cur, end: total)
        lines[idx *% 2] = cur
        lines[idx *% 2 +% 1] = nl
        cur = nl < total ? (nl +% 1) : total
    }
    var hdr = Span<i64>(stack: 8)
    let _hn: usize = parseI64List(raw, start: lines[2], end: lines[3], &hdr)
    let n = hdr[0] as usize
    let e = hdr[1] as usize
    var src = Span<u32>(capacity: 1024)
    var dst = Span<u32>(capacity: 1024)
    var wt = Span<i64>(capacity: 1024)
    let _sn: usize = parseU32List(raw, start: lines[4], end: lines[5], &src)
    let _dn: usize = parseU32List(raw, start: lines[6], end: lines[7], &dst)
    let _wn: usize = parseI64List(raw, start: lines[8], end: lines[9], &wt)
    let mLen: usize = lines[1] -% lines[0]
    let m0: u8 = raw[0]
    if mLen == 5 && m0 == 's' {
        return runSolveMode(n: n, e: e, src, dst, wt)
    }
    if mLen == 5 && m0 == 'b' {
        return runBoundMode(n: n, e: e, src, dst, wt, hdr)
    }
    if m0 == 'r' {
        return runReplayMode(
            mLen: mLen, n: n, e: e, src, dst, wt, hdr, raw, wStart: lines[10], wEnd: lines[11]
        )
    }
    2
}
