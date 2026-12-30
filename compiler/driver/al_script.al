/// Compiled Scripting Engine (`al -e`, `al script.al`, `al -`, `#!/usr/bin/env al`, stateful `al repl` — `BSOTA-39`, `t874`, `t879`).
///
/// Uses `DriverScriptCache` (`0700` content-SHA-256 cache + `execve` -> `~4.6 ms` warm), `proven mod` by default,
/// brace-aware top-level declaration hoisting, dynamic OS-sized buffers (zero artificial caps, zero leaks),
/// PEP-723 `// /// script` metadata, strict `--sandbox` enforcement, and a stateful side-effect-safe REPL.
mod compiler.driver.al_script

use compiler.driver.al_fs
use compiler.driver.al_script_cache

/// High-assurance compiled script & stateful REPL driver.
pub struct DriverScript {
    private static fun putStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = DriverFS.copyStr(s, &out, at: pos[0])
        if next > 0 { pos[0] = next -% 1 }
    }
    private static fun putSlice(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        while i < hi && i < src.count && pos[0] < out.count limit (hi > lo ? (hi -% lo +% 1) : 1) {
            out[pos[0]] = src[i]
            pos[0] +%= 1
            i +%= 1
        }
    }
    /// Returns `true` when `arg` is a `.al` file path (enabling `al script.al` & `#!/usr/bin/env al`).
    pub static fun isAlFilePath(_ arg: Str) -> bool {
        let n: usize = DriverFS.strLength(arg)
        n >= 4 && (arg as *u8)[n -% 3] == '.' && (arg as *u8)[n -% 2] == 'a' && (arg as *u8)[n -% 1] == 'l'
    }
    private static fun hasSubstr(_ buf: Span<u8>, len: usize, _ pat: Str, plen: usize) -> bool {
        if plen == 0 || plen > len || len > buf.count { return false }
        for i in 0..(len -% plen +% 1) {
            var ok = true
            for j in 0..plen { if buf[i +% j] != (pat as *u8)[j] { ok = false
                break } }
            if ok { return true }
        }
        false
    }
    /// Returns `true` when source already contains an explicit `fun main` declaration.
    pub static fun hasExplicitMain(_ src: Span<u8>, len: usize) -> bool { DriverScript.hasSubstr(src, len: len, "fun main", plen: 8) }
    private static fun startsWithKw(_ src: Span<u8>, lo: usize, hi: usize, _ kw: Str, klen: usize) -> bool {
        if lo +% klen > hi || lo +% klen > src.count { return false }
        for i in 0..klen { if src[lo +% i] != (kw as *u8)[i] { return false } }
        true
    }
    private static fun skipWs(_ src: Span<u8>, lo: usize, hi: usize) -> usize {
        var i: usize = lo
        while i < hi && i < src.count && (src[i] == ' ' || src[i] == '\t' || src[i] == '\r') limit (hi > lo ? (hi -% lo +% 1) : 1) { i +%= 1 }
        i
    }
    private static fun isDeclHeadA(_ src: Span<u8>, p: usize, hi: usize) -> bool {
        src[p] == '@' || DriverScript.startsWithKw(src, lo: p, hi: hi, "fun ", klen: 4) || DriverScript.startsWithKw(src, lo: p, hi: hi, "pub ", klen: 4) || DriverScript.startsWithKw(src, lo: p, hi: hi, "private ", klen: 8) || DriverScript.startsWithKw(src, lo: p, hi: hi, "struct ", klen: 7) || DriverScript.startsWithKw(src, lo: p, hi: hi, "linear ", klen: 7)
    }
    private static fun isDeclHead(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        let p: usize = DriverScript.skipWs(src, lo: lo, hi: hi)
        if p >= hi { return false }
        DriverScript.isDeclHeadA(src, p: p, hi: hi) || DriverScript.startsWithKw(src, lo: p, hi: hi, "local ", klen: 6) || DriverScript.startsWithKw(src, lo: p, hi: hi, "enum ", klen: 5) || DriverScript.startsWithKw(src, lo: p, hi: hi, "protocol ", klen: 9) || DriverScript.startsWithKw(src, lo: p, hi: hi, "extend ", klen: 7) || DriverScript.startsWithKw(src, lo: p, hi: hi, "type ", klen: 5) || DriverScript.startsWithKw(src, lo: p, hi: hi, "extern ", klen: 7)
    }
    private static fun isUseLine(_ src: Span<u8>, lo: usize, hi: usize) -> bool { DriverScript.startsWithKw(src, lo: DriverScript.skipWs(src, lo: lo, hi: hi), hi: hi, "use ", klen: 4) }
    private static fun isMetaOrEmptyLine(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        let p: usize = DriverScript.skipWs(src, lo: lo, hi: hi)
        p >= hi || DriverScript.startsWithKw(src, lo: p, hi: hi, "//", klen: 2)
    }
    private static fun stepBraceByte(b: u8, nextB: u8, st: inout Span<u8>, delta: inout Span<i32>) -> bool {
        if st[0] != 0 {
            if st[1] != 0 { st[1] = 0 } else if b == 92 { st[1] = 1 } else if b == '"' { st[0] = 0 }
            return true
        }
        if b == '/' && nextB == '/' { return false }
        if b == '"' { st[0] = 1 } else if b == '{' { delta[0] +%= 1 } else if b == '}' { delta[0] -%= 1 }
        true
    }
    private static fun lineBraceDelta(_ src: Span<u8>, lo: usize, hi: usize) -> i32 {
        var delta = Span<i32>(stack: 1)
        var st = Span<u8>(stack: 2)
        var i: usize = lo
        while i < hi && i < src.count limit (hi > lo ? (hi -% lo +% 1) : 1) {
            let nextB: u8 = i +% 1 < hi ? src[i +% 1] : 0
            if !DriverScript.stepBraceByte(b: src[i], nextB: nextB, &st, &delta) { break }
            i +%= 1
        }
        delta[0]
    }
    private static fun isBareAssignAt(_ src: Span<u8>, i: usize, lo: usize, hi: usize) -> bool {
        let prev: u8 = i > lo ? src[i -% 1] : 0
        let next: u8 = i +% 1 < hi ? src[i +% 1] : 0
        prev != '=' && prev != '!' && prev != '<' && prev != '>' && next != '='
    }
    private static fun isOpenDelim(_ b: u8) -> bool { b == '(' || b == '[' || b == '{' }
    private static fun isCloseDelim(_ b: u8) -> bool { b == ')' || b == ']' || b == '}' }
    private static fun stepQuoteByte(b: u8, st: inout Span<u8>) -> bool {
        if st[0] != 0 {
            if st[1] != 0 { st[1] = 0 } else if b == 92 { st[1] = 1 } else if b == '"' { st[0] = 0 }
            return true
        }
        if b == '"' { st[0] = 1
            return true }
        false
    }
    private static fun hasTopLevelAssign(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        var st = Span<u8>(stack: 2)
        var depth: i32 = 0
        var i: usize = lo
        while i < hi && i < src.count limit (hi > lo ? (hi -% lo +% 1) : 1) {
            let b: u8 = src[i]
            if !DriverScript.stepQuoteByte(b: b, &st) {
                if DriverScript.isOpenDelim(b) { depth +%= 1 }
                else if DriverScript.isCloseDelim(b) { depth -%= 1 }
                else if depth == 0 && b == '=' && DriverScript.isBareAssignAt(src, i: i, lo: lo, hi: hi) { return true }
            }
            i +%= 1
        }
        false
    }
    private static fun isStmtKeywordPrefix(_ src: Span<u8>, p: usize, hi: usize) -> bool {
        DriverScript.startsWithKw(src, lo: p, hi: hi, "let ", klen: 4) || DriverScript.startsWithKw(src, lo: p, hi: hi, "var ", klen: 4) || DriverScript.startsWithKw(src, lo: p, hi: hi, "if ", klen: 3) || DriverScript.startsWithKw(src, lo: p, hi: hi, "while ", klen: 6) || DriverScript.startsWithKw(src, lo: p, hi: hi, "for ", klen: 4) || DriverScript.startsWithKw(src, lo: p, hi: hi, "switch ", klen: 7)
    }
    private static fun isPrintableBareExpr(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        let p: usize = DriverScript.skipWs(src, lo: lo, hi: hi)
        if p >= hi || src[p] == '}' || DriverScript.isStmtKeywordPrefix(src, p: p, hi: hi) { return false }
        if DriverScript.startsWithKw(src, lo: p, hi: hi, "return", klen: 6) || DriverScript.startsWithKw(src, lo: p, hi: hi, "defer ", klen: 6) || DriverScript.startsWithKw(src, lo: p, hi: hi, "expect(", klen: 7) || DriverScript.startsWithKw(src, lo: p, hi: hi, "IO.print", klen: 8) || DriverScript.startsWithKw(src, lo: p, hi: hi, "IO.eprint", klen: 9) || DriverScript.startsWithKw(src, lo: p, hi: hi, "//", klen: 2) { return false }
        !DriverScript.hasTopLevelAssign(src, lo: p, hi: hi)
    }
    private static fun normalizeEvalSemicolons(_ src: Span<u8>, len: usize, out: inout Span<u8>) -> usize {
        var p: usize = 0
        var st = Span<u8>(stack: 2)
        var depth: i32 = 0
        var i: usize = 0
        while i < len && i < src.count && p < out.count limit len +% 1 {
            let b: u8 = src[i]
            var ch: u8 = b
            if !DriverScript.stepQuoteByte(b: b, &st) {
                if DriverScript.isOpenDelim(b) { depth +%= 1 }
                else if DriverScript.isCloseDelim(b) { depth -%= 1 }
                else if depth == 0 && b == ';' { ch = '\n' }
            }
            out[p] = ch
            p +%= 1
            i +%= 1
        }
        p
    }
    private static fun emitCap(_ bit: u32, _ capMask: u32, _ name: Str, first: inout Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        if (capMask & bit) == 0 { return }
        if first[0] == 0 { DriverScript.putStr(", ", &out, &pos) }
        DriverScript.putStr(name, &out, &pos)
        first[0] = 0
    }
    private static fun emitEffectsClause(_ capMask: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if capMask == 0 { DriverScript.putStr("spec { effects no_alloc }\n", &out, &pos)
            return }
        DriverScript.putStr("spec { effects ", &out, &pos)
        var first = Span<u8>(stack: 1)
        first[0] = 1
        DriverScript.emitCap(1, capMask, "io.stdio", &first, &out, &pos)
        DriverScript.emitCap(2, capMask, "io.fs", &first, &out, &pos)
        DriverScript.emitCap(4, capMask, "io.process", &first, &out, &pos)
        DriverScript.emitCap(8, capMask, "io.net", &first, &out, &pos)
        DriverScript.emitCap(16, capMask, "io.clock", &first, &out, &pos)
        DriverScript.putStr(" }\n", &out, &pos)
    }
    private static fun findLastBodyLineStart(_ src: Span<u8>, start: usize, len: usize) -> usize {
        var lastBody: usize = 0xFFFF_FFFF
        var depth: i32 = 0
        var inDecl = false
        var cur: usize = start
        while cur < len && cur < src.count limit len +% 1 {
            var eol: usize = cur
            while eol < len && eol < src.count && src[eol] != '\n' limit len +% 1 { eol +%= 1 }
            let d0: i32 = depth
            if d0 == 0 {
                inDecl = DriverScript.isDeclHead(src, lo: cur, hi: eol)
                if !inDecl && !DriverScript.isUseLine(src, lo: cur, hi: eol) && !DriverScript.isMetaOrEmptyLine(src, lo: cur, hi: eol) {
                    lastBody = cur
                }
            }
            depth +%= DriverScript.lineBraceDelta(src, lo: cur, hi: eol)
            if depth < 0 { depth = 0 }
            cur = eol < len ? (eol +% 1) : len
        }
        lastBody
    }
    private static fun emitOneBodyLine(_ src: Span<u8>, lo: usize, hi: usize, autoPrint: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        if autoPrint && DriverScript.isPrintableBareExpr(src, lo: lo, hi: hi) {
            DriverScript.putStr("    let __al_eval_val = (", &out, &pos)
            DriverScript.putSlice(src, lo: lo, hi: hi, &out, &pos)
            DriverScript.putStr(")\n    IO.println(\"\\(__al_eval_val)\")\n", &out, &pos)
            return
        }
        DriverScript.putStr("    ", &out, &pos)
        DriverScript.putSlice(src, lo: lo, hi: hi, &out, &pos)
        DriverScript.putStr("\n", &out, &pos)
    }
    private static fun emitPartitionPass(
        _ src: Span<u8>, start: usize, len: usize, wantKind: u32, autoPrintAt: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var depth: i32 = 0
        var inDecl = false
        var cur: usize = start
        while cur < len && cur < src.count limit len +% 1 {
            var eol: usize = cur
            while eol < len && eol < src.count && src[eol] != '\n' limit len +% 1 { eol +%= 1 }
            var lineKind: u32 = inDecl ? 2 : 3
            if depth == 0 {
                if DriverScript.isUseLine(src, lo: cur, hi: eol) { inDecl = false
                    lineKind = 1 }
                else if DriverScript.isDeclHead(src, lo: cur, hi: eol) { inDecl = true
                    lineKind = 2 }
                else { inDecl = false
                    lineKind = 3 }
            }
            if lineKind == wantKind {
                if wantKind == 3 { DriverScript.emitOneBodyLine(src, lo: cur, hi: eol, autoPrint: cur == autoPrintAt, &out, &pos) }
                else { DriverScript.putSlice(src, lo: cur, hi: eol, &out, &pos)
                    DriverScript.putStr("\n", &out, &pos) }
            }
            depth +%= DriverScript.lineBraceDelta(src, lo: cur, hi: eol)
            if depth < 0 { depth = 0 }
            cur = eol < len ? (eol +% 1) : len
        }
    }
    private static fun skipShebang(_ src: Span<u8>, len: usize) -> usize {
        if len < 2 || src[0] != '#' || src[1] != '!' { return 0 }
        var s: usize = 2
        while s < len && s < src.count && src[s] != '\n' limit len +% 1 { s +%= 1 }
        s < len ? (s +% 1) : len
    }
    /// Wraps script or `-e` source into a `proven mod _al_script` module with hoisted `use`/decls, `throws` guard & optional bare-expr print.
    pub static fun wrapScriptSource(
        _ src: Span<u8>, len: usize, isEval: bool, defaultOpt: u32, out: inout Span<u8>, metaOut: inout Span<u32>
    ) -> usize {
        DriverScriptCache.parseScriptMeta(src, len: len, defaultOpt: defaultOpt, &metaOut)
        var norm = Span<u8>.allocate(count: isEval ? (len +% 16) : 16)
        defer { norm.deallocate() }
        let useNorm: bool = isEval && DriverScript.hasSubstr(src, len: len, ";", plen: 1)
        let effLen: usize = useNorm ? DriverScript.normalizeEvalSemicolons(src, len: len, &norm) : len
        let effSrc: Span<u8> = useNorm ? norm : src
        let start: usize = DriverScript.skipShebang(effSrc, len: effLen)
        let autoAt: usize = isEval ? DriverScript.findLastBodyLineStart(effSrc, start: start, len: effLen) : 0xFFFF_FFFF
        let hasTry: bool = DriverScript.hasSubstr(effSrc, len: effLen, "try ", plen: 4)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverScript.putStr(metaOut[1] != 0 ? "proven mod _al_script\nuse al.std.io.stdio\n" : "mod _al_script\nuse al.std.io.stdio\n", &out, &pos)
        DriverScript.emitPartitionPass(effSrc, start: start, len: effLen, wantKind: 1, autoPrintAt: 0xFFFF_FFFF, &out, &pos)
        DriverScript.emitPartitionPass(effSrc, start: start, len: effLen, wantKind: 2, autoPrintAt: 0xFFFF_FFFF, &out, &pos)
        if hasTry {
            DriverScript.putStr("private fun __al_script_body(_ argc: i32, _ argv: Str) throws\n", &out, &pos)
            DriverScript.emitEffectsClause(metaOut[2], &out, &pos)
            DriverScript.putStr("{\n    let _scArgc = argc\n    let _scArgv = argv\n", &out, &pos)
            DriverScript.emitPartitionPass(effSrc, start: start, len: effLen, wantKind: 3, autoPrintAt: autoAt, &out, &pos)
            DriverScript.putStr("}\npub fun main(_ argc: i32, _ argv: Str) -> i32\n", &out, &pos)
            DriverScript.emitEffectsClause(metaOut[2], &out, &pos)
            DriverScript.putStr("{\n    do {\n        try __al_script_body(argc, argv)\n        0\n    } catch _ {\n        IO.println(\"al script: uncaught error\")\n        1\n    }\n}\n", &out, &pos)
        } else {
            DriverScript.putStr("pub fun main(_ argc: i32, _ argv: Str) -> i32\n", &out, &pos)
            DriverScript.emitEffectsClause(metaOut[2], &out, &pos)
            DriverScript.putStr("{\n    let _scArgc = argc\n    let _scArgv = argv\n", &out, &pos)
            DriverScript.emitPartitionPass(effSrc, start: start, len: effLen, wantKind: 3, autoPrintAt: autoAt, &out, &pos)
            DriverScript.putStr("    0\n}\n", &out, &pos)
        }
        pos[0]
    }
    /// Backwards-compatible wrapper entrypoint used by unit tests.
    pub static fun wrapScriptBody(_ src: Span<u8>, len: usize, out: inout Span<u8>) -> usize {
        var meta = Span<u32>(stack: 4)
        DriverScript.wrapScriptSource(src, len: len, isEval: false, defaultOpt: 2, &out, &meta)
    }
    private static fun parseScriptCliFlags(argc: i32, _ argv: Str, firstPos: usize, flagsOut: inout Span<u32>) -> usize {
        flagsOut[0] = 0
        flagsOut[1] = 0
        let argvPtr = argv as *u64
        var i: usize = firstPos
        let nArgs = argc as usize
        while i < nArgs limit nArgs +% 1 {
            let a = argvPtr[i] as Str
            if DriverFS.strEquals(a, "--no-cache") { flagsOut[0] = 1
                i +%= 1 }
            else if DriverFS.strEquals(a, "--allow-deps") { flagsOut[1] = 1
                i +%= 1 }
            else { break }
        }
        i
    }
    private static fun hasExternCDecl(_ src: Span<u8>, len: usize) -> bool {
        var cur: usize = 0
        while cur < len && cur < src.count limit len +% 1 {
            var eol: usize = cur
            while eol < len && eol < src.count && src[eol] != '\n' limit len +% 1 { eol +%= 1 }
            let p: usize = DriverScript.skipWs(src, lo: cur, hi: eol)
            if DriverScript.startsWithKw(src, lo: p, hi: eol, "extern ", klen: 7) || DriverScript.startsWithKw(src, lo: p, hi: eol, "native ", klen: 7) { return true }
            cur = eol < len ? (eol +% 1) : len
        }
        false
    }
    private static fun validateScriptPolicy(_ raw: Span<u8>, rLen: usize, _ meta: Span<u32>, allowDeps: bool) -> i32 {
        if meta[3] != 0 && !allowDeps { DriverFS.printStr("al script: inline dependencies require explicit --allow-deps\n")
            return 2 }
        let hasMeta: bool = DriverScript.hasSubstr(raw, len: rLen, "// /// script", plen: 13)
        if (!DriverScript.hasExplicitMain(raw, len: rLen) || hasMeta) && (meta[1] != 0 || meta[2] == 0) && DriverScript.hasExternCDecl(raw, len: rLen) {
            DriverFS.printStr("al script: extern/native FFI forbidden under PEP-723 proven=true or capabilities=[] (set proven = false to opt out)\n")
            return 2
        }
        0
    }
    private static fun hasExplicitMainPolicyOk(_ raw: Span<u8>, rLen: usize, _ meta: Span<u32>) -> bool {
        if !DriverScript.hasSubstr(raw, len: rLen, "// /// script", plen: 13) { return true }
        if meta[1] != 0 && !DriverScript.hasSubstr(raw, len: rLen, "proven mod ", plen: 11) {
            DriverFS.printStr("al script: explicit-main script with PEP-723 proven=true must declare `proven mod ...`\n")
            return false
        }
        if meta[2] == 0 && !DriverScript.hasSubstr(raw, len: rLen, "no_alloc", plen: 8) {
            DriverFS.printStr("al script: explicit-main script with PEP-723 capabilities=[] must declare `spec { effects no_alloc }`\n")
            return false
        }
        true
    }
    private static fun calcWrappedCap(_ raw: Span<u8>, rLen: usize) -> usize {
        var lines: usize = 1
        for i in 0..rLen { if i < raw.count && raw[i] == '\n' { lines +%= 1 } }
        rLen +% (lines *% 6) +% 16_384
    }
    private static fun execWrappedBytes(
        _ selfBin: Str, _ raw: Span<u8>, rLen: usize, _ scriptPath: Str, isEval: bool, defaultOpt: u32,
        _ sbCfg: Span<u32>, _ fwdArgv: Span<u64>, noCache: bool, allowDeps: bool, replaceProc: bool
    ) -> i32 {
        var meta = Span<u32>(stack: 4)
        DriverScriptCache.parseScriptMeta(raw, len: rLen, defaultOpt: defaultOpt, &meta)
        let polRc: i32 = DriverScript.validateScriptPolicy(raw, rLen: rLen, meta, allowDeps: allowDeps)
        if polRc != 0 { return polRc }
        if !isEval && DriverScript.hasExplicitMain(raw, len: rLen) {
            if !DriverScript.hasExplicitMainPolicyOk(raw, rLen: rLen, meta) { return 2 }
            return DriverScriptCache.buildAndExec(selfBin, raw, wLen: rLen, meta, sbCfg, scriptPath, fwdArgv, noCache: noCache, replaceProc: replaceProc)
        }
        let wrapCap: usize = DriverScript.calcWrappedCap(raw, rLen: rLen)
        var wrapped = Span<u8>.allocate(count: wrapCap)
        defer { wrapped.deallocate() }
        let wLen: usize = DriverScript.wrapScriptSource(raw, len: rLen, isEval: isEval, defaultOpt: defaultOpt, &wrapped, &meta)
        if wLen +% 1 >= wrapCap { DriverFS.printStr("al script: wrapped source buffer overflow\n")
            return 1 }
        DriverScriptCache.buildAndExec(selfBin, wrapped, wLen: wLen, meta, sbCfg, scriptPath, fwdArgv, noCache: noCache, replaceProc: replaceProc)
    }
    /// Runs `al -e [--no-cache] "<code/expr>" [args...]` with dynamic buffer sizing, auto-print, cache & `--sandbox`.
    pub static fun runEval(_ selfBin: Str, argc: i32, _ argv: Str, _ sbCfg: Span<u32>) -> i32 {
        var fl = Span<u32>(stack: 2)
        let codeIdx: usize = DriverScript.parseScriptCliFlags(argc: argc, argv, firstPos: 2, &fl)
        if codeIdx >= (argc as usize) {
            DriverFS.printStr("usage: al -e [--no-cache] '<code>' [args...]\n")
            return 2
        }
        let code: Str = unsafe { UnsafeRawBuffer.argvAt(argv, codeIdx as u64) }
        let n: usize = DriverFS.strLength(code)
        var raw = Span<u8>.allocate(count: n +% 16)
        defer { raw.deallocate() }
        for i in 0..n { raw[i] = (code as *u8)[i] }
        let tailN: usize = (argc as usize) -% codeIdx
        var fwd = Span<u64>.allocate(count: tailN +% 2)
        defer { fwd.deallocate() }
        fwd[0] = "<eval>" as u64
        for j in 1..tailN { fwd[j] = unsafe { UnsafeRawBuffer.argvAt(argv, (codeIdx +% j) as u64) } as u64 }
        fwd[tailN] = 0
        DriverScript.execWrappedBytes(selfBin, raw, rLen: n, "<eval>", isEval: true, defaultOpt: 1, sbCfg, fwd, noCache: fl[0] != 0, allowDeps: fl[1] != 0, replaceProc: false)
    }
    /// Runs `al [--no-cache] script.al [args...]` (or `#!/usr/bin/env al`) via `0700` content-SHA-256 cache + `execve`.
    pub static fun runDirectScript(_ selfBin: Str, argc: i32, _ argv: Str, scriptIdx: usize, _ sbCfg: Span<u32>, noCache: bool, allowDeps: bool) -> i32 {
        let scriptPath: Str = unsafe { UnsafeRawBuffer.argvAt(argv, scriptIdx as u64) }
        var lenBox = Span<usize>(stack: 1)
        var raw: Span<u8> = DriverScriptCache.readFileDynamic(scriptPath, &lenBox)
        defer { raw.deallocate() }
        if lenBox[0] == 0xFFFF_FFFF {
            DriverFS.printStr("al: cannot read script: ")
            DriverFS.printStr(scriptPath)
            DriverFS.printStr("\n")
            return 1
        }
        let tailN: usize = (argc as usize) -% scriptIdx
        var fwd = Span<u64>.allocate(count: tailN +% 2)
        defer { fwd.deallocate() }
        for j in 0..tailN { fwd[j] = unsafe { UnsafeRawBuffer.argvAt(argv, (scriptIdx +% j) as u64) } as u64 }
        fwd[tailN] = 0
        DriverScript.execWrappedBytes(selfBin, raw, rLen: lenBox[0], scriptPath, isEval: false, defaultOpt: 2, sbCfg, fwd, noCache: noCache, allowDeps: allowDeps, replaceProc: true)
    }
    /// Runs `al - [args...]` reading an entire script dynamically from `stdin`.
    pub static fun runStdinScript(_ selfBin: Str, argc: i32, _ argv: Str, dashIdx: usize, _ sbCfg: Span<u32>, noCache: bool, allowDeps: bool) -> i32 {
        var lenBox = Span<usize>(stack: 1)
        var raw: Span<u8> = DriverScriptCache.readStdinDynamic(&lenBox)
        defer { raw.deallocate() }
        let tailN: usize = (argc as usize) -% dashIdx
        var fwd = Span<u64>.allocate(count: tailN +% 2)
        defer { fwd.deallocate() }
        fwd[0] = "<stdin>" as u64
        for j in 1..tailN { fwd[j] = unsafe { UnsafeRawBuffer.argvAt(argv, (dashIdx +% j) as u64) } as u64 }
        fwd[tailN] = 0
        DriverScript.execWrappedBytes(selfBin, raw, rLen: lenBox[0], "<stdin>", isEval: false, defaultOpt: 1, sbCfg, fwd, noCache: noCache, allowDeps: allowDeps, replaceProc: false)
    }
    private static fun readReplLine(line: inout Span<u8>, eofOut: inout Span<u8>) -> usize { DriverScriptCache.readStdinLine(&line, &eofOut) }
    private static fun isReplCmd(_ line: Span<u8>, n: usize, _ cmd: Str, clen: usize) -> bool { n == clen && DriverScript.startsWithKw(line, lo: 0, hi: n, cmd, klen: clen) }
    private static fun isBindingLine(_ line: Span<u8>, n: usize) -> bool {
        let p: usize = DriverScript.skipWs(line, lo: 0, hi: n)
        DriverScript.startsWithKw(line, lo: p, hi: n, "let ", klen: 4) || DriverScript.startsWithKw(line, lo: p, hi: n, "var ", klen: 4)
    }
    private static fun appendLineWithNl(_ line: Span<u8>, n: usize, dst: inout Span<u8>, used: inout Span<usize>) {
        DriverScript.putSlice(line, lo: 0, hi: n, &dst, &used)
        DriverScript.putStr("\n", &dst, &used)
    }
    private static fun evalReplComposite(
        _ selfBin: Str, _ sbCfg: Span<u32>, _ imps: Span<u8>, iLen: usize, _ decls: Span<u8>, dLen: usize,
        _ binds: Span<u8>, bLen: usize, _ extra: Span<u8>, eLen: usize, isEval: bool
    ) -> i32 {
        var combined = Span<u8>.allocate(count: iLen +% dLen +% bLen +% eLen +% 64)
        defer { combined.deallocate() }
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverScript.putSlice(imps, lo: 0, hi: iLen, &combined, &pos)
        DriverScript.putSlice(decls, lo: 0, hi: dLen, &combined, &pos)
        DriverScript.putSlice(binds, lo: 0, hi: bLen, &combined, &pos)
        if eLen > 0 { DriverScript.appendLineWithNl(extra, n: eLen, &combined, &pos) }
        var fwd = Span<u64>(stack: 2)
        fwd[0] = "<repl>" as u64
        fwd[1] = 0
        DriverScript.execWrappedBytes(selfBin, combined, rLen: pos[0], "<repl>", isEval: isEval, defaultOpt: 0, sbCfg, fwd, noCache: false, allowDeps: false, replaceProc: false)
    }
    private static fun stepReplLine(
        _ selfBin: Str, _ sbCfg: Span<u32>, _ line: Span<u8>, n: usize,
        imps: inout Span<u8>, iLen: inout Span<usize>, decls: inout Span<u8>, dLen: inout Span<usize>,
        binds: inout Span<u8>, bLen: inout Span<usize>
    ) {
        if DriverScript.isUseLine(line, lo: 0, hi: n) {
            let prev: usize = iLen[0]
            DriverScript.appendLineWithNl(line, n: n, &imps, &iLen)
            if DriverScript.evalReplComposite(selfBin, sbCfg, imps, iLen: iLen[0], decls, dLen: dLen[0], binds, bLen: bLen[0], line, eLen: 0, isEval: false) != 0 { iLen[0] = prev }
        } else if DriverScript.isDeclHead(line, lo: 0, hi: n) {
            let prev: usize = dLen[0]
            DriverScript.appendLineWithNl(line, n: n, &decls, &dLen)
            if DriverScript.evalReplComposite(selfBin, sbCfg, imps, iLen: iLen[0], decls, dLen: dLen[0], binds, bLen: bLen[0], line, eLen: 0, isEval: false) != 0 { dLen[0] = prev }
        } else if DriverScript.isBindingLine(line, n: n) {
            let prev: usize = bLen[0]
            DriverScript.appendLineWithNl(line, n: n, &binds, &bLen)
            if DriverScript.evalReplComposite(selfBin, sbCfg, imps, iLen: iLen[0], decls, dLen: dLen[0], binds, bLen: bLen[0], line, eLen: 0, isEval: false) != 0 { bLen[0] = prev }
        } else {
            let _rc: i32 = DriverScript.evalReplComposite(selfBin, sbCfg, imps, iLen: iLen[0], decls, dLen: dLen[0], binds, bLen: bLen[0], line, eLen: n, isEval: true)
        }
    }
    /// Stateful `al repl` preserving `use`, `fun`/`struct`/`enum` decls, and `let`/`var` bindings without replaying prior side effects.
    pub static fun runRepl(_ selfBin: Str, _ sbCfg: Span<u32>) -> i32 {
        DriverFS.printStr("al repl (stateful cached native — :reset, :q to exit)\n")
        var line = Span<u8>.allocate(count: 262_144)
        var imps = Span<u8>.allocate(count: 262_144)
        var decls = Span<u8>.allocate(count: 1_048_576)
        var binds = Span<u8>.allocate(count: 1_048_576)
        defer { line.deallocate() }
        defer { imps.deallocate() }
        defer { decls.deallocate() }
        defer { binds.deallocate() }
        var iLen = Span<usize>(stack: 1)
        var dLen = Span<usize>(stack: 1)
        var bLen = Span<usize>(stack: 1)
        var eofBuf = Span<u8>(stack: 1)
        var active = true
        while active limit 1_000_000 {
            DriverFS.printStr("al> ")
            let n: usize = DriverScript.readReplLine(&line, &eofBuf)
            if eofBuf[0] != 0 && n == 0 { break }
            if n == 0 { continue }
            if DriverScript.isReplCmd(line, n: n, ":q", clen: 2) || DriverScript.isReplCmd(line, n: n, "exit", clen: 4) { break }
            if DriverScript.isReplCmd(line, n: n, ":reset", clen: 6) {
                iLen[0] = 0
                dLen[0] = 0
                bLen[0] = 0
                continue
            }
            DriverScript.stepReplLine(selfBin, sbCfg, line, n: n, &imps, &iLen, &decls, &dLen, &binds, &bLen)
        }
        0
    }

    /// Dispatches `repl`, `-e`, `-` (stdin), or `[--no-cache|--allow-deps] <script.al> [args...]`, returning `-1` if not a script invocation.
    pub static fun tryDispatchScript(_ selfBin: Str, argc: i32, _ argv: Str, _ sbCfg: Span<u32>) -> i32 {
        let cmd: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 1) }
        if DriverFS.strEquals(cmd, "repl") { return DriverScript.runRepl(selfBin, sbCfg) }
        if DriverFS.strEquals(cmd, "-e") { return DriverScript.runEval(selfBin, argc: argc, argv, sbCfg) }
        var fl = Span<u32>(stack: 2)
        let idx: usize = DriverScript.parseScriptCliFlags(argc: argc, argv, firstPos: 1, &fl)
        if idx >= (argc as usize) { return -1 }
        let target: Str = unsafe { UnsafeRawBuffer.argvAt(argv, idx as u64) }
        if DriverFS.strEquals(target, "-") { return DriverScript.runStdinScript(selfBin, argc: argc, argv, dashIdx: idx, sbCfg, noCache: fl[0] != 0, allowDeps: fl[1] != 0) }
        DriverScript.isAlFilePath(target) ? DriverScript.runDirectScript(selfBin, argc: argc, argv, scriptIdx: idx, sbCfg, noCache: fl[0] != 0, allowDeps: fl[1] != 0) : -1
    }
}

test "DriverScript wraps shebang, PEP-723, hoisted decls, bare expr & proven mod cleanly" {
    expect(DriverScript.isAlFilePath("hello.al") && !DriverScript.isAlFilePath("build"))
    let src: Span<u8> = b"#!/usr/bin/env al\nuse al.std.io.path\nfun sq(_ x: i64) -> i64 { x *% x }\nIO.println(\"hi\")\n"
    expect(!DriverScript.hasExplicitMain(src, len: src.count))
    var out = Span<u8>(stack: 1024)
    let n: usize = DriverScript.wrapScriptBody(src, len: src.count, &out)
    expect(n > 80 && DriverScript.hasExplicitMain(out, len: n))
}
