/// Differential Oracle Runner for `al.std.formal.octagon.Octagon` (`±x ± y <= c`) vs Z3 5.3.1
/// AND randomized fuzz parity of `al.std.text.json_simd.JsonBitmaskScanner` vs `scanScalarRef`.
///
/// Stdin protocol:
///   Mode 1 (`oct`):
///     Line 1: `oct`
///     Line 2: `<numVars> <numConstraints> <queryKind: 0=diff(v-u<=b), 1=sum(u+v<=b), 2=upper(v<=b)> <argA> <argB> <bound>`
///     Lines 3..: `<kind: 0=diff(v-u<=c), 1=sumLe(u+v<=c), 2=sumGe(u+v>=c), 3=upper(v<=c), 4=lower(v>=c)> <a> <b> <c>`
///   Mode 2 (`json_fuzz`):
///     Line 1: `json_fuzz` -> runs 500 deterministic SplitMix64 adversarial escaped-JSON buffers (up to 256B each)
///     against `scanScalarRef` and prints `JSON_FUZZ_PASS_500`.
mod fixtures.verify.claims.octagon_json_oracle_runner

use al.std.formal.octagon
use al.std.io.stdio
use al.std.testing.property
use al.std.text.json_simd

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

private fun parseI64Tok(_ buf: Span<u8>, start: usize, end: usize, outVal: inout Span<i64>) -> usize {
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

private fun parseI64Line(_ buf: Span<u8>, start: usize, end: usize, out: inout Span<i64>) -> usize {
    var count: usize = 0
    var i: usize = start
    var tmp = Span<i64>(stack: 1)
    for i < end && count < out.count {
        let b: u8 = buf[i]
        if b == '-' || (b >= '0' && b <= '9') {
            i = parseI64Tok(buf, start: i, end: end, &tmp)
            out[count] = tmp[0]
            count +%= 1
        } else {
            i +%= 1
        }
    }
    count
}

private fun addConstraint(
    _ row: Span<i64>,
    src: inout Span<u32>,
    dst: inout Span<u32>,
    wt: inout Span<i64>,
    ec: inout Span<usize>
) -> bool {
    let k: i64 = row[0]
    let a = row[1] as u32
    let b = row[2] as u32
    let c: i64 = row[3]
    if k == 0 {
        return Octagon.addDiffLe(v: a, u: b, c: c, &src, &dst, &wt, &ec)
    }
    if k == 1 {
        return Octagon.addSumLe(u: a, v: b, bound: c, &src, &dst, &wt, &ec)
    }
    if k == 2 {
        return Octagon.addSumGe(u: a, v: b, lo: c, &src, &dst, &wt, &ec)
    }
    if k == 3 {
        return Octagon.addUpper(v: a, hi: c, &src, &dst, &wt, &ec)
    }
    if k == 4 {
        return Octagon.addLower(v: a, lo: c, &src, &dst, &wt, &ec)
    }
    false
}

private fun runOctMode(_ raw: Span<u8>, p2: usize, total: usize) -> i32 {
    let nl2: usize = findNl(raw, from: p2, end: total)
    var hdr = Span<i64>(stack: 8)
    let _hn: usize = parseI64Line(raw, start: p2, end: nl2, &hdr)
    let numVars = hdr[0] as usize
    let numCons = hdr[1] as usize
    let qKind: i64 = hdr[2]
    let qA = hdr[3] as u32
    let qB = hdr[4] as u32
    let qBound: i64 = hdr[5]
    var src = Span<u32>(stack: 512)
    var dst = Span<u32>(stack: 512)
    var wt = Span<i64>(stack: 512)
    var ec: Span<usize> = [0]
    var cur: usize = nl2 < total ? (nl2 +% 1) : total
    var row = Span<i64>(stack: 4)
    for _c in 0..numCons {
        let nl: usize = findNl(raw, from: cur, end: total)
        let _rn: usize = parseI64Line(raw, start: cur, end: nl, &row)
        if !addConstraint(row, &src, &dst, &wt, &ec) {
            Console.println("ERR")
            return 1
        }
        cur = nl < total ? (nl +% 1) : total
    }
    var path = Span<u32>(stack: 256)
    var pLen: usize = 0xFFFF_FFFF
    if qKind == 0 {
        pLen = Octagon.proveDiff(numVars: numVars, edgeCount: ec[0], src, dst, wt, v: qA, u: qB, bound: qBound, &path)
    } else if qKind == 1 {
        pLen = Octagon.proveSum(numVars: numVars, edgeCount: ec[0], src, dst, wt, u: qA, v: qB, bound: qBound, &path)
    } else if qKind == 2 {
        pLen = Octagon.proveUpper(numVars: numVars, edgeCount: ec[0], src, dst, wt, v: qA, bound: qBound, &path)
    }
    Console.println(pLen != 0xFFFF_FFFF ? "PROVED" : "NOT_PROVED")
    0
}

private fun pickJsonByte(_ r: u64) -> u8 {
    let m: u64 = r & 15
    if m == 0 { return '"' }
    if m == 1 { return '\\' }
    if m == 2 { return '{' }
    if m == 3 { return '}' }
    if m == 4 { return '[' }
    if m == 5 { return ']' }
    if m == 6 { return ':' }
    if m == 7 { return ',' }
    'x'
}

private fun runJsonFuzzMode() -> i32 {
    var rng = SplitMix64(seed: 0x3131_BEEF)
    var buf = Span<u8>(stack: 256)
    for trial in 0..500 {
        let len: usize = 1 +% ((rng.next() as usize) % 255)
        for i in 0..len {
            buf[i] = pickJsonByte(rng.next())
        }
        // Build exact-length slice view using heap span so buf.count == len
        var sub = Span<u8>(capacity: len)
        for i in 0..len {
            sub[i] = buf[i]
        }
        let salt: u64 = (trial as u64) *% 17 +% 3
        let rFast: u64 = JsonBitmaskScanner.scanBitmask64(sub, salt: salt)
        let rRef: u64 = JsonBitmaskScanner.scanScalarRef(sub, salt: salt)
        if rFast != rRef {
            Console.println("JSON_FUZZ_MISMATCH")
            return 1
        }
    }
    Console.println("JSON_FUZZ_PASS_500")
    0
}

/// Entry point dispatching `oct` (Z3 Octagon differential) or `json_fuzz` (500-case escape bitmask parity).
pub fun main() -> i32 {
    var raw = Span<u8>(capacity: 65_536)
    let total: usize = readStdinAll(&raw)
    if total < 3 {
        return 2
    }
    let nl1: usize = findNl(raw, from: 0, end: total)
    let p2: usize = nl1 < total ? (nl1 +% 1) : total
    if nl1 == 3 && raw[0] == 'o' {
        return runOctMode(raw, p2: p2, total: total)
    }
    if nl1 == 9 && raw[0] == 'j' {
        return runJsonFuzzMode()
    }
    2
}
