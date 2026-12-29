/// WebAssembly Component Model (WIT IDL, Zero-`BigInt` JS ESM Glue, Native Component Binary Wrapper,
/// and Bidirectional WASI Preview 2 `import wit` Guest Bindings — `t827`, `BSOTA-22` & `BSOTA-28`).
///
/// Strictly `proven mod`, `no_alloc`, `no_recursion`, zero `unsafe`, `<= 500`L, `CC <= 12`, C11-seed-safe.
proven mod compiler.emit.wit_component

use compiler.emit.bindgen_lex
use compiler.emit.synth_core

/// Pure-`al` WIT IDL, zero-`BigInt` JS ESM, WASI Preview 2, and native Component Model binary emitter.
pub struct WitComponentEmit {
    private static fun pushB(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } { SynthCore.pushByte(b, &out, &pos) }
    private static fun pushS(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } { SynthCore.pushBytes(s, &out, &pos) }
    private static fun pushUleb(_ vIn: u64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        var v: u64 = vIn
        for _ in 0..10 {
            let b = (v & 0x7F) as u8
            v = v >> 7
            WitComponentEmit.pushB(v != 0 ? (b | 0x80) : b, &out, &pos)
            if v == 0 { return }
        }
    }
    private static fun readUleb(_ buf: Span<u8>, at: inout Span<usize>, lim: usize) -> u64
    spec { effects no_alloc, no_recursion; requires at.count >= 1 } {
        var acc: u64 = 0
        var shift: u64 = 0
        for _ in 0..5 {
            if at[0] >= lim || at[0] >= buf.count { return 0 }
            let b: u8 = buf[at[0]]
            at[0] +%= 1
            acc |= ((b & 0x7F) as u64) << shift
            if (b & 0x80) == 0 { return acc }
            shift +%= 7
        }
        acc
    }
    private static fun isSep(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } { c == '_' || c == '.' || c == '-' }
    private static fun isLowerAlnum(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } { (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') }

    /// Converts `camelCase` / `snake_case` / `PascalCase` slice `s[lo..hi)` to canonical WIT `kebab-case`.
    pub static fun pushKebab(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        var prevDash = true
        let lim: usize = hi <= s.count ? hi : s.count
        for i in lo..lim {
            let c: u8 = s[i]
            if WitComponentEmit.isSep(c) {
                if !prevDash { WitComponentEmit.pushB('-', &out, &pos)
                    prevDash = true }
            } else if c >= 'A' && c <= 'Z' {
                if !prevDash && i > lo && s[i -% 1] >= 'a' && s[i -% 1] <= 'z' { WitComponentEmit.pushB('-', &out, &pos) }
                WitComponentEmit.pushB(c +% 32, &out, &pos)
                prevDash = false
            } else if WitComponentEmit.isLowerAlnum(c) { WitComponentEmit.pushB(c, &out, &pos)
                prevDash = false }
        }
    }
    private static fun pushWitScalar(_ code: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let tbl: Span<u8> = b"u8|s8|u16|s16|u32|s32|u64|s64|u32|s32|f32|f64|bool|string"
        var i: usize = 0
        var idx: u32 = 1
        for code >= 1 && code <= 14 && i < tbl.count limit 20 {
            let bar: usize = SynthCore.findByte(tbl, from: i, hi: tbl.count, ch: '|')
            if idx == code { SynthCore.pushSlice(tbl, lo: i, hi: bar, &out, &pos)
                return }
            i = bar < tbl.count ? (bar +% 1) : tbl.count
            idx +%= 1
        }
        WitComponentEmit.pushS(b"u32", &out, &pos)
    }
    private static fun emitWitType(_ s: Span<u8>, lo0: usize, hi0: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var lo: usize = SynthCore.skipWs(s, pos0: lo0, hi: hi0)
        let hi: usize = SynthCore.trimEndAllWs(s, lo: lo, hi0: hi0)
        if hi <= lo { return }
        if SynthCore.matchAt(s, at: lo, hi: hi, b"inout ") { lo = SynthCore.skipWs(s, pos0: lo +% 6, hi: hi) }
        if SynthCore.matchAt(s, at: lo, hi: hi, b"Span<") && hi >= lo +% 7 && s[hi -% 1] == '>' {
            WitComponentEmit.pushS(b"list<", &out, &pos)
            let eLo: usize = SynthCore.skipWs(s, pos0: lo +% 5, hi: hi -% 1)
            WitComponentEmit.pushWitScalar(BindgenLex.scalarCode(s, lo: eLo, hi: SynthCore.trimEndAllWs(s, lo: eLo, hi0: hi -% 1)), &out, &pos)
            WitComponentEmit.pushB('>', &out, &pos)
            return
        }
        let sc: u32 = BindgenLex.scalarCode(s, lo: lo, hi: hi)
        if sc != 0 { WitComponentEmit.pushWitScalar(sc, &out, &pos)
            return }
        if BindgenLex.findDeclaredTypeKind(s, s, lo: lo, hi: hi) != 0 { WitComponentEmit.pushKebab(s, lo: lo, hi: hi, &out, &pos)
            return }
        WitComponentEmit.pushS(b"u32", &out, &pos)
    }
    private static fun scanFieldEnd(_ s: Span<u8>, from: usize, rb: usize) -> usize {
        var p: usize = from
        for p < rb && s[p] != '\n' && s[p] != ';' && s[p] != '=' && s[p] != '{' && s[p] != '/' limit 512 { p +%= 1 }
        p
    }
    private static fun tryEmitWitFieldAt(_ s: Span<u8>, at i: usize, rb: usize, first: inout Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let isFieldKw: bool = (i == 0 || !BindgenLex.isIdentByte(s[i -% 1])) && (SynthCore.matchAt(s, at: i, hi: rb, b"let ") || SynthCore.matchAt(s, at: i, hi: rb, b"var "))
        if !isFieldKw { return i }
        let fLo: usize = SynthCore.skipWs(s, pos0: i +% 4, hi: rb)
        let fHi: usize = SynthCore.scanIdentEnd(s, pos0: fLo, hi: rb)
        let col: usize = SynthCore.skipWs(s, pos0: fHi, hi: rb)
        if fHi <= fLo || col >= rb || s[col] != ':' { return i }
        let tLo: usize = SynthCore.skipWs(s, pos0: col +% 1, hi: rb)
        let tEnd: usize = WitComponentEmit.scanFieldEnd(s, from: tLo, rb: rb)
        if tEnd >= rb || s[tEnd] == '{' { return i }
        if first[0] == 0 { WitComponentEmit.pushS(b",\n", &out, &pos) }
        WitComponentEmit.pushS(b"        ", &out, &pos)
        WitComponentEmit.pushKebab(s, lo: fLo, hi: fHi, &out, &pos)
        WitComponentEmit.pushS(b": ", &out, &pos)
        WitComponentEmit.emitWitType(s, lo0: tLo, hi0: tEnd, &out, &pos)
        first[0] = 0
        tEnd
    }
    private static fun emitWitRecordFields(_ s: Span<u8>, lb: usize, rb: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lb +% 1
        var depth: u32 = 0
        var first = Span<u32>(stack: 1)
        first[0] = 1
        for i < rb limit 32_768 {
            let sk: usize = BindgenLex.skipComment(s, at: i)
            if sk > i { i = sk +% 1
                continue }
            if s[i] == '{' { depth +%= 1 }
            else if s[i] == '}' && depth > 0 { depth -%= 1 }
            else if depth == 0 { i = WitComponentEmit.tryEmitWitFieldAt(s, at: i, rb: rb, &first, &out, &pos) }
            i +%= 1
        }
        if first[0] == 0 { WitComponentEmit.pushB('\n', &out, &pos) }
    }
    private static fun emitWitEnumCases(_ s: Span<u8>, lb: usize, rb: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lb +% 1
        var first = true
        for i < rb limit 32_768 {
            let sk: usize = BindgenLex.skipComment(s, at: i)
            if sk > i { i = sk +% 1
                continue }
            if (i == 0 || !BindgenLex.isIdentByte(s[i -% 1])) && SynthCore.matchAt(s, at: i, hi: rb, b"case ") {
                let cLo: usize = SynthCore.skipWs(s, pos0: i +% 5, hi: rb)
                let cHi: usize = SynthCore.scanIdentEnd(s, pos0: cLo, hi: rb)
                if cHi > cLo {
                    if !first { WitComponentEmit.pushS(b",\n", &out, &pos) }
                    WitComponentEmit.pushS(b"        ", &out, &pos)
                    WitComponentEmit.pushKebab(s, lo: cLo, hi: cHi, &out, &pos)
                    first = false
                    i = cHi
                    continue
                }
            }
            i +%= 1
        }
        if !first { WitComponentEmit.pushB('\n', &out, &pos) }
    }
    private static fun declKwLen(_ s: Span<u8>, at i: usize) -> usize { SynthCore.matchAt(s, at: i, hi: s.count, b"linear struct ") ? 14 : (SynthCore.matchAt(s, at: i, hi: s.count, b"struct ") ? 7 : (SynthCore.matchAt(s, at: i, hi: s.count, b"enum ") ? 5 : 0)) }
    private static fun emitWitTypeDeclAt(_ s: Span<u8>, at i: usize, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let kw: usize = WitComponentEmit.declKwLen(s, at: i)
        if kw == 0 { return i }
        let nLo: usize = SynthCore.skipWs(s, pos0: i +% kw, hi: s.count)
        let nHi: usize = SynthCore.scanIdentEnd(s, pos0: nLo, hi: s.count)
        let lb: usize = SynthCore.findByte(s, from: nHi, hi: s.count, ch: '{')
        let rb: usize = lb < s.count ? SynthCore.findMatchingDelim(s, openIdx: lb, hi: s.count, openCh: '{', closeCh: '}') : s.count
        if nHi <= nLo || rb >= s.count { return i }
        WitComponentEmit.pushS(kw == 14 ? b"    resource " : (kw == 5 ? b"    enum " : b"    record "), &out, &pos)
        WitComponentEmit.pushKebab(s, lo: nLo, hi: nHi, &out, &pos)
        WitComponentEmit.pushS(b" {\n", &out, &pos)
        if kw == 14 { WitComponentEmit.pushS(b"        constructor();\n", &out, &pos) }
        else if kw == 5 { WitComponentEmit.emitWitEnumCases(s, lb: lb, rb: rb, &out, &pos) }
        else { WitComponentEmit.emitWitRecordFields(s, lb: lb, rb: rb, &out, &pos) }
        WitComponentEmit.pushS(b"    }\n", &out, &pos)
        rb
    }
    private static fun emitWitParams(_ s: Span<u8>, lo0: usize, hi0: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var cur: usize = lo0
        var first = true
        for cur < hi0 limit 256 {
            let comma: usize = SynthCore.findByte(s, from: cur, hi: hi0, ch: ',')
            let col: usize = SynthCore.findByte(s, from: cur, hi: comma, ch: ':')
            if col < comma {
                let pLo: usize = SynthCore.skipWs(s, pos0: cur, hi: col)
                let pHi: usize = SynthCore.trimEndAllWs(s, lo: pLo, hi0: col)
                let nLo: usize = SynthCore.matchAt(s, at: pLo, hi: pHi, b"_ ") ? SynthCore.skipWs(s, pos0: pLo +% 2, hi: pHi) : pLo
                if !first { WitComponentEmit.pushS(b", ", &out, &pos) }
                WitComponentEmit.pushKebab(s, lo: nLo, hi: pHi, &out, &pos)
                WitComponentEmit.pushS(b": ", &out, &pos)
                WitComponentEmit.emitWitType(s, lo0: col +% 1, hi0: comma, &out, &pos)
                first = false
            }
            cur = comma < hi0 ? (comma +% 1) : hi0
        }
    }
    private static fun findThrowsRange(_ s: Span<u8>, afterRp: usize, bodyLo: usize, outR: inout Span<usize>) {
        outR[0] = 0
        outR[1] = 0
        var t: usize = afterRp
        for t < bodyLo limit 1024 {
            if SynthCore.matchAt(s, at: t, hi: bodyLo, b"throws(") {
                let e0: usize = SynthCore.skipWs(s, pos0: t +% 7, hi: bodyLo)
                let e1: usize = SynthCore.findByte(s, from: e0, hi: bodyLo, ch: ')')
                if e1 < bodyLo { outR[0] = e0
                    outR[1] = SynthCore.trimEndAllWs(s, lo: e0, hi0: e1) }
                return
            }
            t +%= 1
        }
    }
    private static fun emitWitFnReturn(_ s: Span<u8>, afterRp: usize, bodyLo: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var errR = Span<usize>(stack: 2)
        WitComponentEmit.findThrowsRange(s, afterRp: afterRp, bodyLo: bodyLo, &errR)
        let arr: usize = SynthCore.findByte(s, from: afterRp, hi: bodyLo, ch: '>')
        let hasRet: bool = arr < bodyLo && arr > afterRp && s[arr -% 1] == '-'
        let hasErr: bool = errR[1] > errR[0]
        if !hasRet && !hasErr { return }
        WitComponentEmit.pushS(hasErr ? b" -> result<" : b" -> ", &out, &pos)
        if hasRet {
            let rLo: usize = SynthCore.skipWs(s, pos0: arr +% 1, hi: bodyLo)
            var rEnd: usize = rLo
            for rEnd < bodyLo && s[rEnd] != '\n' && !SynthCore.matchAt(s, at: rEnd, hi: bodyLo, b"spec") && !SynthCore.matchAt(s, at: rEnd, hi: bodyLo, b"throws") limit 512 { rEnd +%= 1 }
            WitComponentEmit.emitWitType(s, lo0: rLo, hi0: rEnd, &out, &pos)
        } else { WitComponentEmit.pushB('_', &out, &pos) }
        if hasErr { WitComponentEmit.pushS(b", ", &out, &pos)
            WitComponentEmit.emitWitType(s, lo0: errR[0], hi0: errR[1], &out, &pos)
            WitComponentEmit.pushB('>', &out, &pos) }
    }
    private static fun parseExportHeader(_ s: Span<u8>, at i: usize, meta: inout Span<usize>) -> bool {
        let q1: usize = SynthCore.findByte(s, from: i +% 8, hi: s.count, ch: '"')
        let q2: usize = q1 < s.count ? SynthCore.findByte(s, from: q1 +% 1, hi: s.count, ch: '"') : s.count
        let lp: usize = q2 < s.count ? SynthCore.findByte(s, from: q2 +% 1, hi: s.count, ch: '(') : s.count
        if lp >= s.count { return false }
        var fScan: usize = q2 +% 1
        for fScan < lp && !SynthCore.matchAt(s, at: fScan, hi: lp, b"fun ") limit 1024 { fScan +%= 1 }
        if fScan >= lp { return false }
        let fnLo: usize = SynthCore.skipWs(s, pos0: fScan +% 4, hi: lp)
        let fnHi: usize = SynthCore.scanIdentEnd(s, pos0: fnLo, hi: lp)
        if fnHi <= fnLo { return false }
        let tagSlice: Span<u8> = s[(q1 +% 1)..q2]
        let isGen: bool = (tagSlice.count == 1 && tagSlice[0] == 'C') || BindgenLex.containsBytes(tagSlice, len: tagSlice.count, b"wit")
        meta[0] = isGen ? fnLo : (q1 +% 1)
        meta[1] = isGen ? fnHi : q2
        meta[2] = lp
        true
    }
    private static fun emitWitExportAt(_ s: Span<u8>, at i: usize, out: inout Span<u8>, pos: inout Span<usize>, emitted: inout Span<u32>) -> usize {
        var meta = Span<usize>(stack: 3)
        if !WitComponentEmit.parseExportHeader(s, at: i, &meta) { return i }
        let rp: usize = SynthCore.findMatchingDelim(s, openIdx: meta[2], hi: s.count, openCh: '(', closeCh: ')')
        let lb: usize = rp < s.count ? SynthCore.findByte(s, from: rp +% 1, hi: s.count, ch: '{') : s.count
        if lb >= s.count { return i }
        WitComponentEmit.pushS(b"    ", &out, &pos)
        WitComponentEmit.pushKebab(s, lo: meta[0], hi: meta[1], &out, &pos)
        WitComponentEmit.pushS(b": func(", &out, &pos)
        WitComponentEmit.emitWitParams(s, lo0: meta[2] +% 1, hi0: rp, &out, &pos)
        WitComponentEmit.pushB(')', &out, &pos)
        WitComponentEmit.emitWitFnReturn(s, afterRp: rp +% 1, bodyLo: lb, &out, &pos)
        WitComponentEmit.pushS(b";\n", &out, &pos)
        emitted[0] +%= 1
        lb
    }
    private static fun stepWitTopDecl(_ src: Span<u8>, at i: usize, out: inout Span<u8>, pos: inout Span<usize>, emitted: inout Span<u32>) -> usize {
        if src[i] == '@' && SynthCore.matchAt(src, at: i, hi: src.count, b"@export(") { return WitComponentEmit.emitWitExportAt(src, at: i, &out, &pos, &emitted) }
        (i == 0 || !BindgenLex.isIdentByte(src[i -% 1])) ? WitComponentEmit.emitWitTypeDeclAt(src, at: i, &out, &pos) : i
    }

    /// Emits a complete WIT package (`package al:<mod>@0.1.0; interface ...; world ...;`) for `@export("wit")` / `@export("C")`.
    pub static fun emitWitPackage(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        var mg = Span<u8>(stack: 256)
        var mp = Span<usize>(stack: 1)
        BindgenLex.emitModuleGuardIdent(src, &mg, &mp)
        WitComponentEmit.pushS(b"// Auto-generated by al bindgen --wit (WebAssembly Component Model)\npackage al:", &out, &pos)
        WitComponentEmit.pushKebab(mg, lo: 0, hi: mp[0], &out, &pos)
        WitComponentEmit.pushS(b"@0.1.0;\n\ninterface exports {\n", &out, &pos)
        var emitted = Span<u32>(stack: 1)
        var depth: u32 = 0
        var i: usize = 0
        for i < src.count limit 1_048_576 {
            let sk: usize = BindgenLex.skipComment(src, at: i)
            if sk > i { i = sk +% 1
                continue }
            if src[i] == '{' { depth +%= 1 }
            else if src[i] == '}' && depth > 0 { depth -%= 1 }
            else if depth == 0 {
                let nx: usize = WitComponentEmit.stepWitTopDecl(src, at: i, &out, &pos, &emitted)
                if nx > i { i = nx
                    continue }
            }
            i +%= 1
        }
        WitComponentEmit.pushS(b"}\n\nworld ", &out, &pos)
        WitComponentEmit.pushKebab(mg, lo: 0, hi: mp[0], &out, &pos)
        WitComponentEmit.pushS(b" {\n    export exports;\n}\n", &out, &pos)
        emitted[0]
    }

    /// Emits a zero-`BigInt` ES module wrapper (`al bindgen --js` / `al bundle --wasm`) using `wasm32` `i32` `usize` ABI.
    pub static fun emitJsGlue(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        WitComponentEmit.pushS(b"// Auto-generated by al bindgen --js (zero-BigInt wasm32 i32 usize ABI)\nexport async function instantiateAlWasm(wasmBytes, imports = { env: {} }) {\n  const { instance } = await WebAssembly.instantiate(wasmBytes, imports);\n  const exports = instance.exports;\n  const enc = new TextEncoder();\n  const dec = new TextDecoder();\n  const mem = () => new Uint8Array(exports.memory.buffer);\n  return {\n    memory: exports.memory,\n    writeBytes(ptr, bytes) { mem().set(bytes, ptr); return bytes.length; },\n    readUtf8(ptr, len) { return dec.decode(mem().subarray(ptr, ptr + (len >>> 0))); },\n    encodeUtf8(str) { return enc.encode(str); },\n", &out, &pos)
        var emitted: u32 = 0
        var meta = Span<usize>(stack: 3)
        var i: usize = 0
        for i + 8 < src.count limit 1_048_576 {
            let sk: usize = BindgenLex.skipComment(src, at: i)
            if sk > i { i = sk +% 1
                continue }
            if src[i] == '@' && SynthCore.matchAt(src, at: i, hi: src.count, b"@export(") && WitComponentEmit.parseExportHeader(src, at: i, &meta) {
                WitComponentEmit.pushS(b"    ", &out, &pos)
                SynthCore.pushSlice(src, lo: meta[0], hi: meta[1], &out, &pos)
                WitComponentEmit.pushS(b"(...args) { return exports.", &out, &pos)
                SynthCore.pushSlice(src, lo: meta[0], hi: meta[1], &out, &pos)
                WitComponentEmit.pushS(b"(...args); },\n", &out, &pos)
                emitted +%= 1
                i = meta[2]
            }
            i +%= 1
        }
        WitComponentEmit.pushS(b"    raw: exports,\n  };\n}\n", &out, &pos)
        emitted
    }

    /// Emits bidirectional WASI Preview 2 `import wit` guest FFI bindings (`cabi_realloc` + canonical `(i32, i32)` lowering).
    pub static fun emitWasiP2Bindings(_ ifaceName: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        WitComponentEmit.pushS(b"/// Auto-generated WASI Preview 2 guest bindings (`import wit`, Canonical ABI `(i32, i32)`).\n@export(\"cabi_realloc\")\npub fun cabiRealloc(_ oldPtr: u32, _ oldSize: u32, _ align: u32, _ newSize: u32) -> u32 { 0 }\n\n", &out, &pos)
        if BindgenLex.containsBytes(ifaceName, len: ifaceName.count, b"wasi:io/streams") {
            WitComponentEmit.pushS(b"// WIT: import wasi:io/streams@0.2.0\ntarget(wasm32) extern \"C\" {\n    pub fun wasi_io_streams_blocking_write_and_flush(_ handle: u32, _ ptr: u32, _ len: u32, _ retPtr: u32)\n    pub fun wasi_io_streams_blocking_read(_ handle: u32, _ maxLen: u64, _ retPtr: u32)\n}\n", &out, &pos)
            return 2
        }
        if BindgenLex.containsBytes(ifaceName, len: ifaceName.count, b"wasi:clocks/monotonic-clock") {
            WitComponentEmit.pushS(b"// WIT: import wasi:clocks/monotonic-clock@0.2.0\ntarget(wasm32) extern \"C\" {\n    pub fun wasi_clocks_monotonic_now() -> u64\n    pub fun wasi_clocks_monotonic_resolution() -> u64\n}\n", &out, &pos)
            return 2
        }
        if BindgenLex.containsBytes(ifaceName, len: ifaceName.count, b"wasi:random/random") {
            WitComponentEmit.pushS(b"// WIT: import wasi:random/random@0.2.0\ntarget(wasm32) extern \"C\" {\n    pub fun wasi_random_get_random_bytes(_ len: u64, _ retPtr: u32)\n    pub fun wasi_random_get_random_u64() -> u64\n}\n", &out, &pos)
            return 2
        }
        0
    }
    private static fun parseCoreTypes(_ core: Span<u8>, off: usize, lim: usize, tyParams: inout Span<u32>, tyRet: inout Span<u32>, tyPType: inout Span<u8>) {
        var at = Span<usize>(stack: 1)
        at[0] = off
        let n = WitComponentEmit.readUleb(core, &at, lim: lim) as usize
        let cnt: usize = n <= 128 ? n : 128
        for t in 0..cnt {
            if at[0] >= lim || core[at[0]] != 0x60 { return }
            at[0] +%= 1
            let pc = WitComponentEmit.readUleb(core, &at, lim: lim) as usize
            tyParams[t] = pc as u32
            for p in 0..pc { if at[0] >= lim { return }
                if p < 8 { tyPType[t *% 8 +% p] = core[at[0]] }
                at[0] +%= 1 }
            let rc = WitComponentEmit.readUleb(core, &at, lim: lim) as usize
            tyRet[t] = (rc > 0 && at[0] < lim) ? (core[at[0]] as u32) : 0
            at[0] +%= rc
        }
    }
    private static fun isSkipCoreExport(_ core: Span<u8>, nOff: usize, nl: usize) -> bool
    spec { effects no_alloc, no_recursion } { (nl == 3 && core[nOff] == 'w' && core[nOff +% 1] == 'i' && core[nOff +% 2] == 't') || (nl >= 5 && core[nOff] == '_' && core[nOff +% 1] == '_' && core[nOff +% 2] == 'a' && core[nOff +% 3] == 'l' && core[nOff +% 4] == '_') }
    private static fun parseCoreExportSec(_ core: Span<u8>, off: usize, sEnd: usize, _ fnTyIdx: Span<u32>, fnCnt: usize, expMeta: inout Span<u32>) -> usize {
        var at = Span<usize>(stack: 1)
        at[0] = off
        let n = WitComponentEmit.readUleb(core, &at, lim: sEnd) as usize
        var expCnt: usize = 0
        for _ in 0..n {
            let nl = WitComponentEmit.readUleb(core, &at, lim: sEnd) as usize
            let nOff: usize = at[0]
            at[0] +%= nl
            if at[0] >= sEnd { break }
            let kind: u8 = core[at[0]]
            at[0] +%= 1
            let idx = WitComponentEmit.readUleb(core, &at, lim: sEnd) as usize
            if kind == 0 && expCnt < 128 && idx < fnCnt && !WitComponentEmit.isSkipCoreExport(core, nOff: nOff, nl: nl) {
                expMeta[expCnt *% 3] = nOff as u32
                expMeta[expCnt *% 3 +% 1] = nl as u32
                expMeta[expCnt *% 3 +% 2] = fnTyIdx[idx]
                expCnt +%= 1
            }
        }
        expCnt
    }
    private static fun isCoreWasmMagic(_ c: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } { c.count >= 8 && c[0] == 0x00 && c[1] == 0x61 && c[2] == 0x73 && c[3] == 0x6D && c[4] == 0x01 }
    private static fun coreValToCompVal(_ coreTy: u8) -> u8
    spec { effects no_alloc, no_recursion } { coreTy == 0x7E ? 0x78 : (coreTy == 0x7D ? 0x76 : (coreTy == 0x7C ? 0x75 : 0x7A)) }
    private static fun emitCompSection(id: u8, _ sec: Span<u8>, sp: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>) {
        WitComponentEmit.pushB(id, &out, &pos)
        WitComponentEmit.pushUleb(sp[0] as u64, &out, &pos)
        SynthCore.pushSlice(sec, lo: 0, hi: sp[0], &out, &pos)
        sp[0] = 0
    }
    private static fun emitCompTypeSec(_ expMeta: Span<u32>, expCnt: usize, _ tyParams: Span<u32>, _ tyRet: Span<u32>, _ tyPType: Span<u8>, sec: inout Span<u8>, sp: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>) {
        WitComponentEmit.pushUleb(expCnt as u64, &sec, &sp)
        for e in 0..expCnt {
            let ti = expMeta[e *% 3 +% 2] as usize
            let pc = (ti < 128 ? tyParams[ti] : 0) as usize
            WitComponentEmit.pushB(0x40, &sec, &sp)
            WitComponentEmit.pushUleb(pc as u64, &sec, &sp)
            for p in 0..pc {
                WitComponentEmit.pushB(2, &sec, &sp)
                WitComponentEmit.pushB('p', &sec, &sp)
                WitComponentEmit.pushB('0' +% ((p & 7) as u8), &sec, &sp)
                WitComponentEmit.pushB(WitComponentEmit.coreValToCompVal((p < 8 && ti < 128) ? tyPType[ti *% 8 +% p] : 0x7E), &sec, &sp)
            }
            let rt: u32 = ti < 128 ? tyRet[ti] : 0
            if rt != 0 { WitComponentEmit.pushB(0x00, &sec, &sp)
                WitComponentEmit.pushB(WitComponentEmit.coreValToCompVal(rt as u8), &sec, &sp) }
            else { WitComponentEmit.pushB(0x01, &sec, &sp)
                WitComponentEmit.pushB(0x00, &sec, &sp) }
        }
        WitComponentEmit.emitCompSection(id: 7, sec, &sp, &out, &pos)
    }
    private static fun emitCompLiftedSections(_ core: Span<u8>, _ expMeta: Span<u32>, expCnt: usize, _ tyParams: Span<u32>, _ tyRet: Span<u32>, _ tyPType: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        var sec = Span<u8>(stack: 8192)
        var sp = Span<usize>(stack: 1)
        WitComponentEmit.emitCompTypeSec(expMeta, expCnt: expCnt, tyParams, tyRet, tyPType, &sec, &sp, &out, &pos)
        WitComponentEmit.pushUleb(expCnt as u64, &sec, &sp)
        for e in 0..expCnt {
            let nOff = expMeta[e *% 3] as usize
            let nLen = expMeta[e *% 3 +% 1] as usize
            WitComponentEmit.pushB(0x00, &sec, &sp)
            WitComponentEmit.pushB(0x00, &sec, &sp)
            WitComponentEmit.pushB(0x01, &sec, &sp)
            WitComponentEmit.pushUleb(0, &sec, &sp)
            WitComponentEmit.pushUleb(nLen as u64, &sec, &sp)
            SynthCore.pushSlice(core, lo: nOff, hi: nOff +% nLen, &sec, &sp)
        }
        WitComponentEmit.emitCompSection(id: 6, sec, &sp, &out, &pos)
        WitComponentEmit.pushUleb(expCnt as u64, &sec, &sp)
        for e in 0..expCnt {
            WitComponentEmit.pushB(0x00, &sec, &sp)
            WitComponentEmit.pushB(0x00, &sec, &sp)
            WitComponentEmit.pushUleb(e as u64, &sec, &sp)
            WitComponentEmit.pushB(0x00, &sec, &sp)
            WitComponentEmit.pushUleb(e as u64, &sec, &sp)
        }
        WitComponentEmit.emitCompSection(id: 8, sec, &sp, &out, &pos)
        WitComponentEmit.pushUleb(expCnt as u64, &sec, &sp)
        for e in 0..expCnt {
            let nOff = expMeta[e *% 3] as usize
            let nLen = expMeta[e *% 3 +% 1] as usize
            var kb = Span<u8>(stack: 256)
            var kp = Span<usize>(stack: 1)
            WitComponentEmit.pushKebab(core, lo: nOff, hi: nOff +% nLen, &kb, &kp)
            WitComponentEmit.pushB(0x00, &sec, &sp)
            WitComponentEmit.pushUleb(kp[0] as u64, &sec, &sp)
            SynthCore.pushSlice(kb, lo: 0, hi: kp[0], &sec, &sp)
            WitComponentEmit.pushB(0x01, &sec, &sp)
            WitComponentEmit.pushUleb(e as u64, &sec, &sp)
            WitComponentEmit.pushB(0x00, &sec, &sp)
        }
        WitComponentEmit.emitCompSection(id: 11, sec, &sp, &out, &pos)
    }

    /// Wraps a Core WebAssembly 1.0 `.wasm` binary (`\0asm\1\0\0\0`) into a spec-compliant
    /// WebAssembly Component Model binary (`\0asm\x0d\0\x01\0`, layer `0x01`) with ZERO external tools!
    pub static fun wrapCoreWasmAsComponent(_ coreWasm: Span<u8>, outComp: inout Span<u8>) -> usize {
        if !WitComponentEmit.isCoreWasmMagic(coreWasm) { return 0 }
        var tyParams = Span<u32>(stack: 128)
        var tyRet = Span<u32>(stack: 128)
        var tyPType = Span<u8>(stack: 1024)
        var fnTyIdx = Span<u32>(stack: 128)
        var expMeta = Span<u32>(stack: 384)
        var fnCnt: usize = 0
        var expCnt: usize = 0
        var at = Span<usize>(stack: 1)
        at[0] = 8
        for at[0] < coreWasm.count limit 256 {
            let sid: u8 = coreWasm[at[0]]
            at[0] +%= 1
            let sLen = WitComponentEmit.readUleb(coreWasm, &at, lim: coreWasm.count) as usize
            let sEnd: usize = at[0] +% sLen
            if sEnd > coreWasm.count { break }
            if sid == 1 { WitComponentEmit.parseCoreTypes(coreWasm, off: at[0], lim: sEnd, &tyParams, &tyRet, &tyPType) }
            else if sid == 3 {
                let n = WitComponentEmit.readUleb(coreWasm, &at, lim: sEnd) as usize
                fnCnt = n <= 128 ? n : 128
                for f in 0..fnCnt { fnTyIdx[f] = WitComponentEmit.readUleb(coreWasm, &at, lim: sEnd) as u32 }
            } else if sid == 7 { expCnt = WitComponentEmit.parseCoreExportSec(coreWasm, off: at[0], sEnd: sEnd, fnTyIdx, fnCnt: fnCnt, &expMeta) }
            at[0] = sEnd
        }
        var pos = Span<usize>(stack: 1)
        WitComponentEmit.pushB(0x00, &outComp, &pos)
        WitComponentEmit.pushS(b"asm", &outComp, &pos)
        WitComponentEmit.pushB(0x0D, &outComp, &pos)
        WitComponentEmit.pushB(0x00, &outComp, &pos)
        WitComponentEmit.pushB(0x01, &outComp, &pos)
        WitComponentEmit.pushB(0x00, &outComp, &pos)
        var cLen = Span<usize>(stack: 1)
        cLen[0] = coreWasm.count
        WitComponentEmit.emitCompSection(id: 1, coreWasm, &cLen, &outComp, &pos)
        var instSec = Span<u8>(stack: 4)
        instSec[0] = 1
        cLen[0] = 4
        WitComponentEmit.emitCompSection(id: 2, instSec, &cLen, &outComp, &pos)
        if expCnt > 0 { WitComponentEmit.emitCompLiftedSections(coreWasm, expMeta, expCnt: expCnt, tyParams, tyRet, tyPType, &outComp, &pos) }
        pos[0]
    }
}
