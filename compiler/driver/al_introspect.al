/// Agent Introspection & Self-Profile Chrome-Trace CLI (`compiler/driver/al_introspect.al`, `t653`).
///
/// Implements:
/// - `al map --sig [--json] <file.al>` (structured JSON / signature map of all declarations)
/// - `al show --callers|--callees|--obligations [--json] <sym> <file.al>`
/// - `al doc --symbols [--json] <file.al>` (public API symbol index with `///` summaries)
/// - `al <cmd> --self-profile --trace <out.json> ...` (Chrome Trace Event JSON emitter)
mod compiler.driver.al_introspect

use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_project

/// Zero-bloat C11-seed-safe agent introspection & Chrome Trace JSON CLI driver.
pub struct DriverIntrospect {
    private static fun lineEnd(_ s: Span<u8>, from p0: usize) -> usize spec { effects no_alloc, no_recursion } {
        var i: usize = p0
        while i < s.count && s[i] != 10 limit 16_384 { i +%= 1 }
        i
    }
    private static fun skipWs(_ s: Span<u8>, from p0: usize, to hi: usize) -> usize spec { effects no_alloc, no_recursion } {
        var i: usize = p0
        while i < hi && (s[i] == 32 || s[i] == 9 || s[i] == 13) limit 2048 { i +%= 1 }
        i
    }
    private static fun isIdent(_ b: u8) -> bool spec { effects no_alloc, no_recursion } {
        (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57) || b == 95
    }
    private static fun matchAt(_ s: Span<u8>, at p: usize, hi: usize, _ lit: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        if p > hi || hi > s.count || lit.count > hi -% p { return false }
        for k in 0..lit.count { if s[p +% k] != lit[k] { return false } }
        true
    }
    private static fun pushB(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if pos[0] < out.count { out[pos[0]] = b
            pos[0] +%= 1 }
    }
    private static fun pushLit(_ lit: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        for i in 0..lit.count { DriverIntrospect.pushB(lit[i], &out, &pos) }
    }
    private static fun pushRawStr(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let end: usize = hi <= s.count ? hi : s.count
        var i: usize = lo
        while i < end limit 16_384 {
            if s[i] >= 32 { DriverIntrospect.pushB(s[i], &out, &pos) }
            i +%= 1
        }
    }
    private static fun pushJsonStr(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let end: usize = hi <= s.count ? hi : s.count
        var i: usize = lo
        while i < end limit 16_384 {
            let b: u8 = s[i]
            if b == 34 { DriverIntrospect.pushLit(b"\\\"", &out, &pos) }
            else if b == 92 { DriverIntrospect.pushLit(b"\\\\", &out, &pos) }
            else if b == 10 { DriverIntrospect.pushLit(b"\\n", &out, &pos) }
            else if b >= 32 { DriverIntrospect.pushB(b, &out, &pos) }
            i +%= 1
        }
    }
    private static fun pushU64(_ v0: u64, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if v0 == 0 { DriverIntrospect.pushB(48, &out, &pos)
            return
        }
        var tmp = Span<u8>(stack: 24)
        var dn: usize = 0
        var v: u64 = v0
        for _s in 0..20 {
            if v == 0 { break }
            if dn < 24 {
                tmp[dn] = 48 +% ((v % 10) as u8)
                dn +%= 1
            }
            v = v / 10
        }
        var k: usize = dn
        for _s in 0..20 {
            if k == 0 { break }
            k -%= 1
            if k < 24 { DriverIntrospect.pushB(tmp[k], &out, &pos) }
        }
    }
    private static fun findWord(_ s: Span<u8>, from lo: usize, to hi: usize, _ kw: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = lo
        while i < hi limit 2048 {
            if DriverIntrospect.matchAt(s, at: i, hi: hi, kw) {
                let lb: bool = i == lo || !DriverIntrospect.isIdent(s[i -% 1])
                let rb: bool = i +% kw.count >= hi || !DriverIntrospect.isIdent(s[i +% kw.count])
                if lb && rb { return i }
            }
            i +%= 1
        }
        hi
    }
    private static fun setKw(_ p: usize, _ l: usize, _ kind: u32, outKw: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires outKw.count >= 2 } {
        outKw[0] = p
        outKw[1] = l
        kind
    }
    private static fun matchDeclKw(_ s: Span<u8>, from p: usize, to hi: usize, outKw: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires outKw.count >= 2 } {
        let fP: usize = DriverIntrospect.findWord(s, from: p, to: hi, b"fun")
        if fP < hi { return DriverIntrospect.setKw(fP, 3, 4, &outKw) }
        let sP: usize = DriverIntrospect.findWord(s, from: p, to: hi, b"struct")
        if sP < hi { return DriverIntrospect.setKw(sP, 6, 1, &outKw) }
        let eP: usize = DriverIntrospect.findWord(s, from: p, to: hi, b"enum")
        if eP < hi { return DriverIntrospect.setKw(eP, 4, 2, &outKw) }
        let pP: usize = DriverIntrospect.findWord(s, from: p, to: hi, b"protocol")
        if pP < hi { return DriverIntrospect.setKw(pP, 8, 3, &outKw) }
        let vP: usize = DriverIntrospect.findWord(s, from: p, to: hi, b"var")
        if vP < hi { return DriverIntrospect.setKw(vP, 3, 5, &outKw) }
        0
    }
    /// Detects a declaration on `s[lo..hi)`; returns kind (`1`=struct, `2`=enum, `3`=protocol, `4`=fun, `5`=var) and sets `outName=[ns, ne]`.
    private static fun detectDeclKind(_ s: Span<u8>, lo: usize, hi: usize, outName: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires outName.count >= 2 } {
        let p: usize = DriverIntrospect.skipWs(s, from: lo, to: hi)
        if p >= hi || (p +% 1 < hi && s[p] == 47 && s[p +% 1] == 47) { return 0 }
        var kw = Span<usize>(stack: 2)
        let kind: u32 = DriverIntrospect.matchDeclKw(s, from: p, to: hi, &kw)
        if kind == 0 { return 0 }
        let ns: usize = DriverIntrospect.skipWs(s, from: kw[0] +% kw[1], to: hi)
        var ne: usize = ns
        while ne < hi && DriverIntrospect.isIdent(s[ne]) limit 512 { ne +%= 1 }
        if ne <= ns { return 0 }
        outName[0] = ns
        outName[1] = ne
        kind
    }
    private static fun skipTestPrefix(_ s: Span<u8>, p: usize, hi: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if DriverIntrospect.matchAt(s, at: p, hi: hi, b"throws ") { return DriverIntrospect.skipWs(s, from: p +% 7, to: hi) }
        DriverIntrospect.matchAt(s, at: p, hi: hi, b"async ") ? DriverIntrospect.skipWs(s, from: p +% 6, to: hi) : p
    }
    private static fun scanQuotedEnd(_ s: Span<u8>, q0: usize, hi: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var q1: usize = q0 +% 1
        while q1 < hi && s[q1] != 34 limit 1024 { q1 +%= (s[q1] == 92 && q1 +% 1 < hi) ? 2 : 1 }
        q1
    }
    private static fun detectTestScope(_ s: Span<u8>, lo: usize, hi: usize, outSpan: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires outSpan.count >= 2 } {
        let p: usize = DriverIntrospect.skipWs(s, from: lo, to: hi)
        if p >= hi { return false }
        let tp: usize = DriverIntrospect.skipTestPrefix(s, p: p, hi: hi)
        if !DriverIntrospect.matchAt(s, at: tp, hi: hi, b"test") || (tp +% 4 < hi && DriverIntrospect.isIdent(s[tp +% 4])) { return false }
        let q0: usize = DriverIntrospect.skipWs(s, from: tp +% 4, to: hi)
        if q0 >= hi || s[q0] != 34 { return false }
        let q1: usize = DriverIntrospect.scanQuotedEnd(s, q0: q0, hi: hi)
        outSpan[0] = tp
        outSpan[1] = q1 < hi ? (q1 +% 1) : (tp +% 4)
        true
    }
    private static fun kindLabel(_ kind: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch kind { case 1 { b"struct" } case 2 { b"enum" } case 3 { b"protocol" } case 4 { b"fun" } default { b"var" } }
    }
    private static fun sigEnd(_ s: Span<u8>, lo: usize, hi: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var e: usize = lo
        while e < hi && s[e] != 123 limit 2048 { e +%= 1 }
        while e > lo && (s[e -% 1] == 32 || s[e -% 1] == 9 || s[e -% 1] == 13) limit 256 { e -%= 1 }
        e
    }
    private static fun emitMapSymbol(
        _ src: Span<u8>, kind: u32, _ nr: Span<usize>, lo: usize, se: usize, line: u64,
        isJson: bool, cnt: u32, out: inout Span<u8>, pos: inout Span<usize>
    )
    spec { effects no_alloc, no_recursion; requires nr.count >= 2 && pos.count >= 1 } {
        if isJson {
            if cnt > 0 { DriverIntrospect.pushB(44, &out, &pos) }
            DriverIntrospect.pushLit(b"{\"kind\":\"", &out, &pos)
            DriverIntrospect.pushLit(DriverIntrospect.kindLabel(kind), &out, &pos)
            DriverIntrospect.pushLit(b"\",\"name\":\"", &out, &pos)
            DriverIntrospect.pushJsonStr(src, lo: nr[0], hi: nr[1], &out, &pos)
            DriverIntrospect.pushLit(b"\",\"line\":", &out, &pos)
            DriverIntrospect.pushU64(line, &out, &pos)
            DriverIntrospect.pushLit(b",\"signature\":\"", &out, &pos)
            DriverIntrospect.pushJsonStr(src, lo: lo, hi: se, &out, &pos)
            DriverIntrospect.pushLit(b"\"}", &out, &pos)
            return
        }
        DriverIntrospect.pushB(76, &out, &pos)
        DriverIntrospect.pushU64(line, &out, &pos)
        DriverIntrospect.pushB(32, &out, &pos)
        DriverIntrospect.pushJsonStr(src, lo: lo, hi: se, &out, &pos)
        DriverIntrospect.pushB(10, &out, &pos)
    }
    /// Formats `al map --sig [--json]` or `al doc --symbols [--json]` output into `out[0..result)`.
    pub static fun renderSymbolMap(_ src: Span<u8>, _ path: Span<u8>, pubOnly: bool, isJson: bool, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos = Span<usize>(stack: 1)
        if isJson {
            DriverIntrospect.pushLit(pubOnly ? b"{\"schema\":\"al-doc-symbols-v1\",\"file\":\"" : b"{\"schema\":\"al-map-v1\",\"file\":\"", &out, &pos)
            DriverIntrospect.pushJsonStr(path, lo: 0, hi: path.count, &out, &pos)
            DriverIntrospect.pushLit(b"\",\"symbols\":[", &out, &pos)
        }
        var p: usize = 0
        var line: u64 = 1
        var cnt: u32 = 0
        var nr = Span<usize>(stack: 2)
        while p < src.count limit 262_144 {
            let le: usize = DriverIntrospect.lineEnd(src, from: p)
            let lo: usize = DriverIntrospect.skipWs(src, from: p, to: le)
            let isPub: bool = DriverIntrospect.matchAt(src, at: lo, hi: le, b"pub ")
            let k: u32 = DriverIntrospect.detectDeclKind(src, lo: lo, hi: le, &nr)
            let se: usize = DriverIntrospect.sigEnd(src, lo: lo, hi: le)
            if k != 0 && (!pubOnly || isPub) && (k != 5 || se < le) {
                DriverIntrospect.emitMapSymbol(src, kind: k, nr, lo: lo, se: se, line: line, isJson: isJson, cnt: cnt, &out, &pos)
                cnt +%= 1
            }
            p = le < src.count ? (le +% 1) : src.count
            line +%= 1
        }
        if isJson { DriverIntrospect.pushLit(b"]}\n", &out, &pos) }
        pos[0]
    }
    private static fun emitItem(_ tag: Span<u8>, _ s: Span<u8>, lo: usize, hi: usize, line: u64, isJson: bool, idx: u32, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if isJson {
            if idx > 0 { DriverIntrospect.pushB(44, &out, &pos) }
            DriverIntrospect.pushLit(b"{\"kind\":\"", &out, &pos)
            DriverIntrospect.pushLit(tag, &out, &pos)
            DriverIntrospect.pushLit(b"\",\"line\":", &out, &pos)
            DriverIntrospect.pushU64(line, &out, &pos)
            DriverIntrospect.pushLit(b",\"text\":\"", &out, &pos)
            DriverIntrospect.pushJsonStr(s, lo: lo, hi: hi, &out, &pos)
            DriverIntrospect.pushLit(b"\"}", &out, &pos)
            return
        }
        DriverIntrospect.pushB(76, &out, &pos)
        DriverIntrospect.pushU64(line, &out, &pos)
        DriverIntrospect.pushLit(b": ", &out, &pos)
        DriverIntrospect.pushRawStr(s, lo: lo, hi: hi, &out, &pos)
        DriverIntrospect.pushB(10, &out, &pos)
    }
    private static fun isCallTargetLine(_ src: Span<u8>, lo: usize, hi: usize, _ sym: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        let hit: usize = DriverIntrospect.findWord(src, from: lo, to: hi, sym)
        hit < hi && hit +% sym.count < hi && src[hit +% sym.count] == 40
    }
    private static fun scanCalleesOnLine(_ src: Span<u8>, lo: usize, hi: usize, line: u64, isJson: bool, cnt: inout Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires cnt.count >= 1 && pos.count >= 1 } {
        var i: usize = lo
        while i < hi limit 2048 {
            if src[i] == 40 && i > lo && DriverIntrospect.isIdent(src[i -% 1]) {
                var s: usize = i
                while s > lo && DriverIntrospect.isIdent(src[s -% 1]) limit 256 { s -%= 1 }
                if s < i && !DriverIntrospect.matchAt(src, at: s, hi: i, b"if") && !DriverIntrospect.matchAt(src, at: s, hi: i, b"for") {
                    DriverIntrospect.emitItem(b"callee", src, lo: s, hi: i, line: line, isJson: isJson, idx: cnt[0], &out, &pos)
                    cnt[0] +%= 1
                }
            }
            i +%= 1
        }
    }
    private static fun updateBraceDepth(_ src: Span<u8>, lo: usize, hi: usize, depth: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires depth.count >= 1 } {
        for i in lo..hi {
            if src[i] == 123 { depth[0] +%= 1 }
            else if src[i] == 125 && depth[0] > 0 { depth[0] -%= 1 }
        }
    }
    private static fun isObligationLine(_ src: Span<u8>, lo: usize, hi: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        DriverIntrospect.findWord(src, from: lo, to: hi, b"requires") < hi
            || DriverIntrospect.findWord(src, from: lo, to: hi, b"ensures") < hi
            || DriverIntrospect.findWord(src, from: lo, to: hi, b"effects") < hi
            || DriverIntrospect.findWord(src, from: lo, to: hi, b"invariant") < hi
    }
    private static fun enterSymDecl(_ src: Span<u8>, _ sym: Span<u8>, lo: usize, le: usize, st: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires st.count >= 3 } {
        var nr = Span<usize>(stack: 2)
        if DriverIntrospect.detectDeclKind(src, lo: lo, hi: le, &nr) != 4 || nr[1] -% nr[0] != sym.count { return }
        if !DriverIntrospect.matchAt(src, at: nr[0], hi: nr[1], sym) { return }
        var d = Span<u32>(stack: 1)
        d[0] = st[2]
        DriverIntrospect.updateBraceDepth(src, lo: lo, hi: le, &d)
        st[1] = (d[0] > 0 && DriverIntrospect.findWord(src, from: lo, to: le, b"spec") >= le) ? 2 : 1
        st[2] = d[0]
    }
    private static fun stepShowBody(
        _ src: Span<u8>, lo: usize, le: usize, line: u64,
        mode: u32, isJson: bool, st: inout Span<u32>, out: inout Span<u8>, pos: inout Span<usize>
    )
    spec { effects no_alloc, no_recursion; requires st.count >= 3 && pos.count >= 1 } {
        if mode == 3 && DriverIntrospect.isObligationLine(src, lo: lo, hi: le) {
            DriverIntrospect.emitItem(b"obligation", src, lo: lo, hi: le, line: line, isJson: isJson, idx: st[0], &out, &pos)
            st[0] +%= 1
        } else if mode == 2 && st[1] == 2 {
            DriverIntrospect.scanCalleesOnLine(src, lo: lo, hi: le, line: line, isJson: isJson, &st, &out, &pos)
        }
        let hadSpec: bool = DriverIntrospect.findWord(src, from: lo, to: le, b"spec") < le
        var d = Span<u32>(stack: 1)
        d[0] = st[2]
        DriverIntrospect.updateBraceDepth(src, lo: lo, hi: le, &d)
        st[2] = d[0]
        if st[1] == 1 && d[0] > 0 && !hadSpec { st[1] = 2 }
        else if st[1] == 2 && d[0] == 0 { st[1] = 0 }
    }
    private static fun stepShowCaller(
        _ src: Span<u8>, _ sym: Span<u8>, lo: usize, le: usize, line: u64,
        isJson: bool, st: inout Span<u32>, out: inout Span<u8>, pos: inout Span<usize>
    ) spec { effects no_alloc, no_recursion; requires st.count >= 3 && pos.count >= 1 } {
        if lo +% 1 < le && src[lo] == 47 && src[lo +% 1] == 47 { return }
        var nr = Span<usize>(stack: 2)
        if DriverIntrospect.detectDeclKind(src, lo: lo, hi: le, &nr) == 4 || DriverIntrospect.detectTestScope(src, lo: lo, hi: le, &nr) {
            st[1] = nr[0] as u32
            st[2] = nr[1] as u32
            return
        }
        if DriverIntrospect.isCallTargetLine(src, lo: lo, hi: le, sym) {
            let sLo: usize = st[2] > st[1] ? (st[1] as usize) : lo
            let sHi: usize = st[2] > st[1] ? (st[2] as usize) : le
            DriverIntrospect.emitItem(b"caller", src, lo: sLo, hi: sHi, line: line, isJson: isJson, idx: st[0], &out, &pos)
            st[0] +%= 1
        }
    }
    private static fun stepShowLine(
        _ src: Span<u8>, _ sym: Span<u8>, lo: usize, le: usize, line: u64,
        mode: u32, isJson: bool, st: inout Span<u32>, out: inout Span<u8>, pos: inout Span<usize>
    ) spec { effects no_alloc, no_recursion; requires st.count >= 3 && pos.count >= 1 } {
        if mode == 1 {
            DriverIntrospect.stepShowCaller(src, sym, lo: lo, le: le, line: line, isJson: isJson, &st, &out, &pos)
        } else if st[1] == 0 {
            DriverIntrospect.enterSymDecl(src, sym, lo: lo, le: le, &st)
        } else {
            DriverIntrospect.stepShowBody(src, lo: lo, le: le, line: line, mode: mode, isJson: isJson, &st, &out, &pos)
        }
    }
    /// Queries callers (`mode=1`), callees (`mode=2`), or spec obligations (`mode=3`) for `sym` in `src`.
    pub static fun renderShowQuery(_ src: Span<u8>, _ sym: Span<u8>, mode: u32, isJson: bool, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos = Span<usize>(stack: 1)
        if isJson {
            DriverIntrospect.pushLit(b"{\"schema\":\"al-show-v1\",\"symbol\":\"", &out, &pos)
            DriverIntrospect.pushJsonStr(sym, lo: 0, hi: sym.count, &out, &pos)
            DriverIntrospect.pushLit(b"\",\"items\":[", &out, &pos)
        }
        var p: usize = 0
        var line: u64 = 1
        var st = Span<u32>(stack: 3)
        while p < src.count limit 262_144 {
            let le: usize = DriverIntrospect.lineEnd(src, from: p)
            let lo: usize = DriverIntrospect.skipWs(src, from: p, to: le)
            DriverIntrospect.stepShowLine(src, sym, lo: lo, le: le, line: line, mode: mode, isJson: isJson, &st, &out, &pos)
            p = le < src.count ? (le +% 1) : src.count
            line +%= 1
        }
        if isJson { DriverIntrospect.pushLit(b"]}\n", &out, &pos) }
        pos[0]
    }

    /// Formats a Chrome Trace Event JSON document (`{"traceEvents":[...]}`) for `--self-profile --trace`.
    pub static fun renderChromeTrace(_ cmd: Span<u8>, durUs: u64, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos = Span<usize>(stack: 1)
        DriverIntrospect.pushLit(b"{\"traceEvents\":[{\"name\":\"al ", &out, &pos)
        DriverIntrospect.pushJsonStr(cmd, lo: 0, hi: cmd.count, &out, &pos)
        DriverIntrospect.pushLit(b"\",\"cat\":\"compiler\",\"ph\":\"X\",\"ts\":0,\"dur\":", &out, &pos)
        DriverIntrospect.pushU64(durUs, &out, &pos)
        DriverIntrospect.pushLit(b",\"pid\":1,\"tid\":1}]}\n", &out, &pos)
        pos[0]
    }

    private static fun runTraceSelfProfile(t0: u64, argc: i32, _ argv: Str, _ cmd: Str, _ traceOut: Str) -> i32 {
        var args = Span<u64>(stack: 132)
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverProject.resolveSelfBin(argv, &selfBuf)
        args[0] = selfBin as u64
        var outI: usize = 1
        var i: i32 = 1
        while i < argc && outI < 130 limit 128 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, "--self-profile") { i +%= 1
                continue }
            if DriverFS.strEquals(a, "--trace") { i +%= 2
                continue }
            args[outI] = a as u64
            outI +%= 1
            i +%= 1
        }
        args[outI] = 0
        let rc: i32 = DriverLlvmLink.spawnAndWait(selfBin, args)
        var jBuf = Span<u8>(stack: 1024)
        let jLen: usize = DriverIntrospect.renderChromeTrace(unsafe { Span(cmd as *u8, count: DriverFS.strLength(cmd)) }, durUs: (DriverFS.nowNs() -% t0) / 1000, &jBuf)
        let _w: bool = DriverFS.strEquals(traceOut, "-") ? DriverFS.writeAll(1, jBuf, byteCount: jLen) : DriverFS.writeFile(traceOut, jBuf, byteCount: jLen)
        rc
    }
    private static fun tryTraceProfile(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        var hasProf = false
        var traceOut: Str = ""
        var i: i32 = 2
        while i < argc limit 128 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, "--self-profile") { hasProf = true }
            else if DriverFS.strEquals(a, "--trace") && i +% 1 < argc { i +%= 1
                traceOut = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) } }
            i +%= 1
        }
        (hasProf && DriverFS.strLength(traceOut) > 0) ? DriverIntrospect.runTraceSelfProfile(t0: t0, argc: argc, argv, cmd, traceOut) : -1
    }
    private static fun emitFileMapOrDoc(pubOnly: bool, isJson: bool, _ filePath: Str) -> i32 {
        var src = Span<u8>(heap: 2_097_152)
        let n: usize = DriverFS.readFileInto(filePath, &src, at: 0)
        if n == 0xFFFF_FFFF || n == 0 { src.deallocate()
            return 2 }
        var out = Span<u8>(heap: 2_097_152)
        let len: usize = DriverIntrospect.renderSymbolMap(src[0..n], unsafe { Span(filePath as *u8, count: DriverFS.strLength(filePath)) }, pubOnly: pubOnly, isJson: isJson, &out)
        src.deallocate()
        let ok: bool = DriverFS.writeAll(1, out, byteCount: len)
        out.deallocate()
        ok ? 0 : 2
    }
    private static fun emitFileShow(mode: u32, isJson: bool, _ sym: Str, _ filePath: Str) -> i32 {
        var src = Span<u8>(heap: 2_097_152)
        let n: usize = DriverFS.readFileInto(filePath, &src, at: 0)
        if n == 0xFFFF_FFFF || n == 0 { src.deallocate()
            return 2 }
        var out = Span<u8>(heap: 1_048_576)
        let len: usize = DriverIntrospect.renderShowQuery(src[0..n], unsafe { Span(sym as *u8, count: DriverFS.strLength(sym)) }, mode: mode, isJson: isJson, &out)
        src.deallocate()
        let ok: bool = DriverFS.writeAll(1, out, byteCount: len)
        out.deallocate()
        ok ? 0 : 2
    }
    private static fun parseIntrospectArgs(argc: i32, _ argv: Str, flags: inout Span<u32>, paths: inout Span<u64>) {
        var i: i32 = 2
        while i < argc limit 128 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, "--json") { flags[0] = 1 }
            else if DriverFS.strEquals(a, "--sig") { flags[1] = 1 }
            else if DriverFS.strEquals(a, "--symbols") { flags[1] = 2 }
            else if DriverFS.strEquals(a, "--callers") { flags[1] = 3 }
            else if DriverFS.strEquals(a, "--callees") { flags[1] = 4 }
            else if DriverFS.strEquals(a, "--obligations") { flags[1] = 5 }
            else if DriverFS.strLength(a) > 0 && (a as *u8)[0] != '-' { if paths[0] == 0 { paths[0] = a as u64 } else { paths[1] = a as u64 } }
            i +%= 1
        }
    }

    /// Formats the CI-synced `< 1,500`-token `al guide agent` cheat sheet into `out[0..result)`.
    pub static fun renderAgentGuide(out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos = Span<usize>(stack: 1)
        DriverIntrospect.pushLit(b"# al Agent Quick-Reference (v0.1, <1500 tokens)\n\n## Core Grammar & Hard Rules\n- Bindings: `let x: u64 = 1` (immutable), `var n: usize = 0` (mutable; NEVER `mut`/`move` -> use `var`/`consume`).\n- Decls: `pub fun f(_ a: u64, label b: u64) -> u64`, `pub struct S`, `pub linear struct H`, `pub enum E`, `pub protocol P`, `pub actor A`.\n- Wrapping arithmetic: `+%`, `-%`, `*%` (checked `+`, `-`, `*` trap on overflow).\n- Bounded loops: `for i in 0..n { ... }` or `for cond limit N { ... }` (mandatory `limit` on condition loops in `proven mod`).\n- Control flow: `if`/`else`, `guard cond else { return }`, `switch x { case .a { ... } default { ... } }`, `defer { ... }`, `try`/`throws(Err)`.\n- Style gates (`al lint`, 0 violations): `<= 500` lines/file, `CC <= 12`, `lowerCamelCase`, zero `.create(...)` factories, computed `pub var x: T { ... }` over 0-arg getters.\n\n## 3 Buffer Primitives (Zero Wrapper Types)\n- `var s = Span<u8>(stack: 64)` (non-escaping stack slice, zero heap alloc).\n- `var h = Span<u8>(heap: 4096)` (owned heap slice, RAII/deallocated).\n- `var a = Array<u64>(capacity: 16)` (growable dynamic array; pass `inout Span<T>` via `&s`).\n\n## Formal Verification (`proven mod`)\n- `proven mod pkg.name` enforces RUP-certified `spec { requires ...; ensures ...; invariant ...; effects no_alloc, no_recursion }`.\n- Use `al verify --auto <file.al>` (and `--message-format=json|sarif` for counterexample `witness`).\n\n## FFI, Targets & Bit-Exact Wire Layouts\n- C/WASM/Swift export: `@export(\"C\") pub fun add(_ a: i32, _ b: i32) -> i32 { a +% b }`.\n- C import: `extern \"C\" fun strlen(_ s: Str) -> usize` (or `al ffi import-c foo.h -o foo.al`).\n- Bindings: `al ffi bindgen --c-header|--cmake=thinlto|--cmake=static|--swift|--python <file.al>`.\n- Target gating: `@target(macos|linux|posix|wasm32|ptr64)` + `switch Target.os { case .macOS, .linux { ... } }` (`E0419`/`E0420` fail-closed under default `--target all`).\n- Wire layouts: `@packed(be|le) struct Hdr { @bits(24) pub let len: u32; ... }` (`be`=MSB-first, `le`=LSB-first; zero-UB `decode`/`encode`).\n\n## Daily-Driver CLI\n- `al new [--ffi|--wasm|--swift] <name>` | `al build --auto [-O2|--target wasm32|--shared]`\n- `al check --auto` | `al verify --auto` | `al test --auto --sanitize=all [-j 4|--filter pat]`\n- `al lint <dirs>` | `al format [--check]` | `al fix [--migrate-props|--suggest-specs|--dry-run]`\n- `al inspect map|show|context|search|deadcode|clones|leaks` | `al pipeline quick|gate [--dry-run --json]`\n- Machine output: `--message-format=json|sarif` (100% pure JSON, zero stray text).\n", &out, &pos)
        pos[0]
    }

    /// Handles `al guide agent` and `al guide ffi` (`-1` for all other guide topics).
    pub static fun tryGuideAgentOrFfi(argc: i32, _ argv: Str) -> i32 {
        if argc < 3 { return -1 }
        let topic: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 2) }
        if DriverFS.strEquals(topic, "agent") {
            var buf = Span<u8>(stack: 4096)
            let n: usize = DriverIntrospect.renderAgentGuide(&buf)
            return DriverFS.writeAll(1, buf, byteCount: n) ? 0 : 2
        }
        if DriverFS.strEquals(topic, "ffi") {
            let ffiTxt: Span<u8> = b"# al FFI Quickstart (C11, ThinLTO, Swift 6, WASM32)\n- Export: `@export(\"C\") pub fun my_add(_ a: i32, _ b: i32) -> i32 { a +% b }`\n- Import: `extern \"C\" fun puts(_ s: Str) -> i32` or `al ffi import-c foo.h -o foo.al`\n- C11 header + CMake: `al ffi bindgen --c-header lib.al -o lib.h` & `al ffi bindgen --cmake=thinlto|static|shared lib.al -o CMakeLists.txt`\n- Swift 6 bridge: `al ffi bindgen --swift lib.al -o Bridge.swift` (proof-carrying guards + `~Copyable` linear handles)\n- Starters: `al new --ffi my_c_lib` | `al new --wasm my_wasm` | `al new --swift my_swift_pkg`\n"
            return DriverFS.writeAll(1, ffiTxt, byteCount: ffiTxt.count) ? 0 : 2
        }
        -1
    }

    /// Dispatches `al map --sig --json`, `al show --callers|--callees|--obligations`, `al doc --symbols`,
    /// and `--self-profile --trace <out.json>` (`-1` if unmatched).
    pub static fun tryIntrospect(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        let trRc: i32 = DriverIntrospect.tryTraceProfile(t0: t0, argc: argc, argv, cmd)
        if trRc >= 0 { return trRc }
        if argc < 4 { return -1 }
        var flags = Span<u32>(stack: 2)
        var paths = Span<u64>(stack: 2)
        DriverIntrospect.parseIntrospectArgs(argc: argc, argv, &flags, &paths)
        if paths[0] == 0 { return -1 }
        let p0 = paths[0] as Str
        if DriverFS.strEquals(cmd, "map") && flags[0] != 0 { return DriverIntrospect.emitFileMapOrDoc(pubOnly: false, isJson: true, p0) }
        if DriverFS.strEquals(cmd, "doc") && flags[1] == 2 { return DriverIntrospect.emitFileMapOrDoc(pubOnly: true, isJson: flags[0] != 0, p0) }
        if DriverFS.strEquals(cmd, "show") && flags[1] >= 3 && flags[1] <= 5 && paths[1] != 0 { return DriverIntrospect.emitFileShow(mode: flags[1] -% 2, isJson: flags[0] != 0, p0, paths[1] as Str) }
        -1
    }
}

test "DriverIntrospect emits map JSON, show queries, Chrome Trace, and <1500-token agent guide" {
    let sample: Span<u8> = b"proven mod demo\npub struct S { pub var n: u32 }\npub fun helper(_ x: u32) -> u32 spec {\n  requires x > 0\n  ensures result >= 1\n} {\n  x +% 1\n}\npub fun entry(_ x: u32) -> u32 {\n  helper(x)\n}\n"
    var out = Span<u8>(stack: 4096)
    let mLen: usize = DriverIntrospect.renderSymbolMap(sample, b"demo.al", pubOnly: false, isJson: true, &out)
    expect(mLen > 80 && out[0] == 123 && out[mLen -% 2] == 125)
    let dLen: usize = DriverIntrospect.renderSymbolMap(sample, b"demo.al", pubOnly: true, isJson: false, &out)
    let cLen: usize = DriverIntrospect.renderShowQuery(sample, b"helper", mode: 1, isJson: true, &out)
    let ceLen: usize = DriverIntrospect.renderShowQuery(sample, b"entry", mode: 2, isJson: false, &out)
    let obLen: usize = DriverIntrospect.renderShowQuery(sample, b"helper", mode: 3, isJson: false, &out)
    let trLen: usize = DriverIntrospect.renderChromeTrace(b"check", durUs: 1234, &out)
    let agLen: usize = DriverIntrospect.renderAgentGuide(&out)
    expect(dLen > 30 && cLen > 40 && ceLen > 6 && obLen > 15 && trLen > 50 && agLen > 500 && agLen < 5500)
}
