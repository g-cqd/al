/// `al` Open-World ML & FFI CLI Driver (`al bindgen` & `al audit --boundaries`).
///
/// Dispatches:
/// - `al bindgen [--c-header | --python] <file.al> [-o out]`
/// - `al audit --boundaries [--json] [--auto] <file.al>`
mod compiler.driver.al_ml_cli

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.driver.al_fs
use compiler.emit.bindgen_emit
use compiler.lexer.lexer
use compiler.parser.cursor
use compiler.verify.binary_audit
use compiler.verify.boundary_audit
use compiler.verify.profile_prove
use compiler.verify.suggest_specs
use compiler.verify.witness_pbt

/// `al` CLI orchestrator for `al bindgen` and `al audit --boundaries`.
pub struct DriverMlCli {
    private static fun writeBindgenOutput(t0: u64, isPy: bool, nFns: u32, _ outPath: Str, _ out: Span<u8>, len: usize) -> bool {
        if DriverFS.strLength(outPath) == 0 {
            return DriverFS.writeAll(1, out, byteCount: len)
        }
        let ok: bool = DriverFS.writeFile(outPath, out, byteCount: len)
        DriverFS.printStr("al bindgen: ")
        DriverFS.printU32(nFns)
        DriverFS.printStr(isPy ? " Python ctypes bindings -> " : " C11 declarations -> ")
        DriverFS.printStr(outPath)
        DriverFS.printStr(" (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        ok
    }

    private static fun parseBindgenArgs(argc: i32, _ argv: Str, paths: inout Span<u64>, flags: inout Span<u32>) {
        var i: i32 = 2
        for i < argc limit 32 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, "--python") {
                flags[0] = 1
            } else if DriverFS.strEquals(a, "--c-header") {
                flags[0] = 0
            } else if DriverFS.strEquals(a, "-o") && i +% 1 < argc {
                i +%= 1
                paths[1] = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) } as u64
            } else if DriverFS.strLength(a) > 0 && (a as *u8)[0] != '-' {
                paths[0] = a as u64
            }
            i +%= 1
        }
    }

    private static fun runBindgen(t0: u64, argc: i32, _ argv: Str) -> i32 {
        var paths = Span<u64>(stack: 2)
        var flags = Span<u32>(stack: 1)
        DriverMlCli.parseBindgenArgs(argc: argc, argv, &paths, &flags)
        let inPath: Str = paths[0] != 0 ? (paths[0] as Str) : ""
        let outPath: Str = paths[1] != 0 ? (paths[1] as Str) : ""
        let isPy: bool = flags[0] != 0
        if DriverFS.strLength(inPath) == 0 {
            DriverFS.printStr("usage: al bindgen [--c-header | --python] <file.al> [-o out]\n")
            return 2
        }
        var src = Span<u8>(heap: 524_288)
        let nBytes: usize = DriverFS.readFileInto(inPath, &src, at: 0)
        if nBytes == 0xFFFF_FFFF || nBytes == 0 {
            src.deallocate()
            return 2
        }
        var out = Span<u8>(heap: 524_288)
        var pos = Span<usize>(stack: 1)
        let nFns: u32 = isPy ? BindgenEmit.emitPythonCtypes(src[0..nBytes], &out, &pos) : BindgenEmit.emitCHeader(src[0..nBytes], &out, &pos)
        src.deallocate()
        let ok: bool = DriverMlCli.writeBindgenOutput(t0: t0, isPy: isPy, nFns: nFns, outPath, out, len: pos[0])
        out.deallocate()
        ok ? 0 : 2
    }

    private static fun printBoundaryJson(_ stats: Span<u32>) {
        let totalNative: u32 = stats[6] +% stats[7] +% stats[8] +% stats[9] +% stats[10]
        let pct: u32 = stats[0] > 0 ? ((stats[1] *% 100) / stats[0]) : 0
        DriverFS.printStr("{\"schema\":\"al-trust-boundary-v1\",\"total_modules\":")
        DriverFS.printU32(stats[0])
        DriverFS.printStr(",\"proven_modules\":")
        DriverFS.printU32(stats[1])
        DriverFS.printStr(",\"purity_percent\":")
        DriverFS.printU32(pct)
        DriverFS.printStr(",\"total_funs\":")
        DriverFS.printU32(stats[2])
        DriverFS.printStr(",\"proven_funs\":")
        DriverFS.printU32(stats[3])
        DriverFS.printStr(",\"spec_clauses\":")
        DriverFS.printU32(stats[4])
        DriverFS.printStr(",\"unsafe_blocks\":")
        DriverFS.printU32(stats[5])
        DriverFS.printStr(",\"export_c\":")
        DriverFS.printU32(stats[11])
        DriverFS.printStr(",\"linear_types\":")
        DriverFS.printU32(stats[12])
        DriverFS.printStr(",\"native_total\":")
        DriverFS.printU32(totalNative)
        DriverFS.printStr(",\"native_mmap\":")
        DriverFS.printU32(stats[6])
        DriverFS.printStr(",\"native_gpu_objc\":")
        DriverFS.printU32(stats[7])
        DriverFS.printStr(",\"native_ffi_dl\":")
        DriverFS.printU32(stats[8])
        DriverFS.printStr(",\"native_posix_io\":")
        DriverFS.printU32(stats[9])
        DriverFS.printStr(",\"native_other\":")
        DriverFS.printU32(stats[10])
        DriverFS.printStr("}\n")
    }

    private static fun printBoundaryText(t0: u64, _ stats: Span<u32>) {
        let totalNative: u32 = stats[6] +% stats[7] +% stats[8] +% stats[9] +% stats[10]
        let pct: u32 = stats[0] > 0 ? ((stats[1] *% 100) / stats[0]) : 0
        DriverFS.printStr("al audit --boundaries: ")
        DriverFS.printU32(stats[1])
        DriverFS.printStr("/")
        DriverFS.printU32(stats[0])
        DriverFS.printStr(" proven mods (")
        DriverFS.printU32(pct)
        DriverFS.printStr("%) | ")
        DriverFS.printU32(stats[3])
        DriverFS.printStr("/")
        DriverFS.printU32(stats[2])
        DriverFS.printStr(" proven funs, ")
        DriverFS.printU32(stats[4])
        DriverFS.printStr(" spec clauses | boundaries: ")
        DriverFS.printU32(stats[5])
        DriverFS.printStr(" unsafe, ")
        DriverFS.printU32(stats[11])
        DriverFS.printStr(" @export, ")
        DriverFS.printU32(stats[12])
        DriverFS.printStr(" linear, ")
        DriverFS.printU32(totalNative)
        DriverFS.printStr(" native (mmap=")
        DriverFS.printU32(stats[6])
        DriverFS.printStr(" gpu=")
        DriverFS.printU32(stats[7])
        DriverFS.printStr(" dl=")
        DriverFS.printU32(stats[8])
        DriverFS.printStr(" io=")
        DriverFS.printU32(stats[9])
        DriverFS.printStr(" other=")
        DriverFS.printU32(stats[10])
        DriverFS.printStr(") (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
    }

    private static fun runAuditBoundaries(t0: u64, isJson: bool, isAuto: bool, _ entryPath: Str) -> i32 {
        var stats = Span<u32>(stack: 16)
        if isAuto {
            var pathPool = Span<u8>(heap: 262_144)
            var pathOffs = Span<u32>(heap: 1024)
            var srcPool = Span<u8>(heap: 8_388_608)
            var srcMeta = Span<u32>(heap: 2048)
            var order = Span<u32>(heap: 1024)
            let fc: usize = DriverFS.discoverGraph(entryPath, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
            for idx in 0..fc {
                let fi = order[idx] as usize
                let so = srcMeta[fi *% 2] as usize
                let sl = srcMeta[fi *% 2 +% 1] as usize
                let _p: bool = BoundaryAudit.scanModule(srcPool[so..(so +% sl)], &stats)
            }
            pathPool.deallocate()
            pathOffs.deallocate()
            srcPool.deallocate()
            srcMeta.deallocate()
            order.deallocate()
        } else {
            var src = Span<u8>(heap: 524_288)
            let nBytes: usize = DriverFS.readFileInto(entryPath, &src, at: 0)
            if nBytes == 0xFFFF_FFFF || nBytes == 0 {
                src.deallocate()
                return 2
            }
            let _p: bool = BoundaryAudit.scanModule(src[0..nBytes], &stats)
            src.deallocate()
        }
        if isJson {
            DriverMlCli.printBoundaryJson(stats)
        } else {
            DriverMlCli.printBoundaryText(t0: t0, stats)
        }
        0
    }

    private static fun binaryFormatStr(_ fmtCode: u32) -> Str { fmtCode == 1 ? "macho64" : (fmtCode == 2 ? "elf64" : "unknown") }

    private static fun printBinaryAudit(
        t0: u64, isJson: bool, _ binPath: Str, _ trapSt: Span<u32>, _ symSt: Span<u32>, _ binRep: Span<u32>
    ) {
        if isJson {
            DriverFS.printStr("{\"schema\":\"al-trust-boundary-binary-v1\",\"binary_format\":\"")
            DriverFS.printStr(DriverMlCli.binaryFormatStr(binRep[0]))
            DriverFS.printStr("\",\"undef_externs\":")
            DriverFS.printU32(binRep[1])
            DriverFS.printStr(",\"unallowlisted_imports\":")
            DriverFS.printU32(binRep[2])
            DriverFS.printStr(",\"capability_mask\":")
            DriverFS.printU32(binRep[3])
            DriverFS.printStr(",\"text_bytes\":")
            DriverFS.printU32(trapSt[0])
            DriverFS.printStr(",\"insns\":")
            DriverFS.printU32(trapSt[1])
            DriverFS.printStr(",\"brk_traps\":")
            DriverFS.printU32(trapSt[2])
            DriverFS.printStr(",\"svc_syscalls\":")
            DriverFS.printU32(trapSt[5])
            DriverFS.printStr(",\"symbol_net\":")
            DriverFS.printU32(symSt[0])
            DriverFS.printStr(",\"symbol_exec\":")
            DriverFS.printU32(symSt[1])
            DriverFS.printStr(",\"symbol_dl\":")
            DriverFS.printU32(symSt[2])
            DriverFS.printStr(",\"symbol_mmap\":")
            DriverFS.printU32(symSt[3])
            DriverFS.printStr(",\"symbol_gpu\":")
            DriverFS.printU32(symSt[4])
            DriverFS.printStr("}\n")
            return
        }
        DriverFS.printStr("al-trust-boundary-binary: ")
        DriverFS.printStr(binPath)
        DriverFS.printStr(" | format=")
        DriverFS.printStr(DriverMlCli.binaryFormatStr(binRep[0]))
        DriverFS.printStr(" undef_ext=")
        DriverFS.printU32(binRep[1])
        DriverFS.printStr(" unallowlisted=")
        DriverFS.printU32(binRep[2])
        DriverFS.printStr(" cap_mask=")
        DriverFS.printU32(binRep[3])
        DriverFS.printStr(" | .text=")
        DriverFS.printU32(trapSt[0])
        DriverFS.printStr("B brk_traps=")
        DriverFS.printU32(trapSt[2])
        DriverFS.printStr(" svc=")
        DriverFS.printU32(trapSt[5])
        DriverFS.printStr(" | symbols(net=")
        DriverFS.printU32(symSt[0])
        DriverFS.printStr(" exec=")
        DriverFS.printU32(symSt[1])
        DriverFS.printStr(" dl=")
        DriverFS.printU32(symSt[2])
        DriverFS.printStr(" mmap=")
        DriverFS.printU32(symSt[3])
        DriverFS.printStr(" gpu=")
        DriverFS.printU32(symSt[4])
        DriverFS.printStr(") (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
    }

    private static fun parseU32Dec(_ s: Str) -> u32 {
        let n: usize = DriverFS.strLength(s)
        var v: u32 = 0
        for i in 0..n {
            let b: u8 = unsafe { UnsafeRawBuffer.stringByte(s, i as u64) }
            if b < '0' || b > '9' { break }
            v = v *% 10 +% ((b -% '0') as u32)
        }
        v
    }

    private static fun runAuditBinary(t0: u64, isJson: bool, isStrict: bool, allowMask: u32, _ binPath: Str) -> i32 {
        var buf = Span<u8>(heap: 16_777_216)
        let nb: usize = DriverFS.readFileInto(binPath, &buf, at: 0)
        if nb == 0xFFFF_FFFF || nb == 0 { buf.deallocate()
            DriverFS.printStr("al-trust-boundary-binary: cannot read binary\n")
            return 2 }
        var trapSt = Span<u32>(stack: 6)
        var symSt = Span<u32>(stack: 5)
        var binRep = Span<u32>(stack: 4)
        var offHashes = Span<u32>(stack: 32)
        let _ok: bool = ProfileProve.analyzeBinaryTraps(buf[0..nb], &trapSt)
        ProfileProve.scanBinarySymbols(buf[0..nb], &symSt)
        let _off: u32 = BinaryAudit.auditImage(buf[0..nb], allowMask: allowMask, &binRep, &offHashes)
        buf.deallocate()
        DriverMlCli.printBinaryAudit(t0: t0, isJson: isJson, binPath, trapSt, symSt, binRep)
        (isStrict && binRep[2] > 0) ? 4 : 0
    }

    private static fun parseAuditArgs(argc: i32, _ argv: Str, flags: inout Span<u32>) -> Str {
        var target: Str = ""
        var i: i32 = 2
        for i < argc limit 32 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, "--boundaries") { flags[0] |= 1 }
            else if DriverFS.strEquals(a, "--json") { flags[0] |= 2 }
            else if DriverFS.strEquals(a, "--auto") { flags[0] |= 4 }
            else if DriverFS.strEquals(a, "--binary") { flags[0] |= 8 }
            else if DriverFS.strEquals(a, "--strict") { flags[0] |= 16 }
            else if DriverFS.strEquals(a, "--allow-mask") && i +% 1 < argc {
                i +%= 1
                flags[1] = DriverMlCli.parseU32Dec(unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) })
            } else if DriverFS.strLength(a) > 0 && (a as *u8)[0] != '-' { target = a }
            i +%= 1
        }
        target
    }

    private static fun printTokWord(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) {
        if (tokIdx as usize) >= tokens.count { return }
        let t: u64 = tokens[tokIdx as usize]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        if off +% len <= src.count { let _w: bool = DriverFS.writeAll(1, src[off..(off +% len)], byteCount: len) }
    }

    private static fun runSuggestSpecsForFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32,
        out: inout Span<u8>, totalBox: inout Span<u32>
    ) {
        var outLen = Span<usize>(stack: 1)
        let n: u32 = SuggestSpecs.suggestForFunction(src, tokens, ast, extra, fnNode: fnNode, &out, &outLen)
        if n == 0 { return }
        DriverFS.printStr("  fun ")
        DriverMlCli.printTokWord(src, tokens, tokIdx: AstArena.nodeToken(ast, fnNode))
        DriverFS.printStr(":\n")
        let _w: bool = DriverFS.writeAll(1, out, byteCount: outLen[0])
        totalBox[0] +%= n
    }

    /// Runs `al verify --suggest-specs <file.al>` (`t678`): synthesizes semver-safe `requires` / `guard` clauses via `SuggestSpecs`.
    pub static fun runSuggestSpecs(t0: u64, _ filePath: Str) -> i32 {
        var src = Span<u8>(heap: 524_288)
        let nb: usize = DriverFS.readFileInto(filePath, &src, at: 0)
        if nb == 0xFFFF_FFFF || nb == 0 { src.deallocate()
            DriverFS.printStr("al verify --suggest-specs: cannot read file\n")
            return 2 }
        var toks = Span<u64>(heap: 131_072)
        var scratch = Span<u8>(stack: 64)
        let tn: usize = al_lex_tokenize(src[0..nb], &toks, &scratch)
        var ast = Span<u32>(heap: 262_144)
        var extra = Span<u32>(heap: 131_072)
        var st = Span<u32>(stack: 12)
        let root: u32 = AstModParser.parseModule(src[0..nb], toks[0..tn], &ast, &extra, &st)
        var out = Span<u8>(stack: 4096)
        var total = Span<u32>(stack: 1)
        let dOff = AstArena.nodeA(ast, root) as usize
        let dCnt = AstArena.nodeB(ast, root) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() {
                DriverMlCli.runSuggestSpecsForFn(src[0..nb], toks[0..tn], ast, extra, fnNode: d, &out, &total)
            } else if dk == AstKind.structDeclaration() {
                let mOff = AstArena.nodeA(ast, d) as usize
                let mCnt = AstArena.nodeB(ast, d) as usize
                for j in 0..mCnt {
                    if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.funDeclaration() {
                        DriverMlCli.runSuggestSpecsForFn(src[0..nb], toks[0..tn], ast, extra, fnNode: extra[mOff +% j], &out, &total)
                    }
                }
            }
        }
        DriverFS.printStr("al verify --suggest-specs: ")
        DriverFS.printU32(total[0])
        DriverFS.printStr(" suggestions for ")
        DriverFS.printStr(filePath)
        DriverFS.printStr(" (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        extra.deallocate()
        ast.deallocate()
        toks.deallocate()
        src.deallocate()
        0
    }

    private static fun emitPbtTapeForFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, cntBox: inout Span<u32>
    ) {
        let meta = AstArena.nodeA(ast, fnNode) as usize
        if meta +% 1 >= extra.count { return }
        let pOff = extra[meta] as usize
        let pCnt = extra[meta +% 1] as usize
        if pCnt == 0 { return }
        let n: usize = pCnt <= 16 ? pCnt : 16
        var pH = Span<u64>(stack: 16)
        var tape = Span<u64>(stack: 16)
        for i in 0..n {
            if pOff +% i >= extra.count { break }
            let pt: u32 = AstArena.nodeToken(ast, extra[pOff +% i])
            let off: usize = (pt as usize) < tokens.count ? tokenOffset(tokens[pt as usize]) : 0
            let len: usize = (pt as usize) < tokens.count ? tokenLength(tokens[pt as usize]) : 0
            pH[i] = (off +% len <= src.count) ? WitnessPbt.hashVarName(src[off..(off +% len)]) : (i as u64)
            let sampleVal: i64 = (i == 0) ? 0 : ((i as i64) *% 17)
            tape[i] = WitnessPbt.encodeChoice(val: sampleVal, lo: 0, hi: 4096)
        }
        let dig: u64 = WitnessPbt.tapeDigest(tape, len: n)
        DriverFS.printStr("  pbt_tape fun=")
        DriverMlCli.printTokWord(src, tokens, tokIdx: AstArena.nodeToken(ast, fnNode))
        DriverFS.printStr(" words=[")
        for i in 0..n {
            if i > 0 { DriverFS.printStr(",") }
            DriverFS.printU32(tape[i] as u32)
        }
        DriverFS.printStr("] digest=")
        DriverFS.printU32((dig & 0xFFFF_FFFF) as u32)
        DriverFS.printStr("\n")
        cntBox[0] +%= 1
    }

    /// Runs `al verify-witness --pbt-tape <file.al>` (`t678`): emits deterministic `PbtTape` replay words via `WitnessPbt`.
    pub static fun runVerifyWitnessPbt(t0: u64, _ filePath: Str) -> i32 {
        var src = Span<u8>(heap: 524_288)
        let nb: usize = DriverFS.readFileInto(filePath, &src, at: 0)
        if nb == 0xFFFF_FFFF || nb == 0 { src.deallocate()
            DriverFS.printStr("al verify-witness --pbt-tape: cannot read file\n")
            return 2 }
        var toks = Span<u64>(heap: 131_072)
        var scratch = Span<u8>(stack: 64)
        let tn: usize = al_lex_tokenize(src[0..nb], &toks, &scratch)
        var ast = Span<u32>(heap: 262_144)
        var extra = Span<u32>(heap: 131_072)
        var st = Span<u32>(stack: 12)
        let root: u32 = AstModParser.parseModule(src[0..nb], toks[0..tn], &ast, &extra, &st)
        var cnt = Span<u32>(stack: 1)
        let dOff = AstArena.nodeA(ast, root) as usize
        let dCnt = AstArena.nodeB(ast, root) as usize
        for i in 0..dCnt {
            if dOff +% i < extra.count && AstArena.nodeKind(ast, extra[dOff +% i]) == AstKind.funDeclaration() {
                DriverMlCli.emitPbtTapeForFn(src[0..nb], toks[0..tn], ast, extra, fnNode: extra[dOff +% i], &cnt)
            }
        }
        DriverFS.printStr("al verify-witness --pbt-tape: ")
        DriverFS.printU32(cnt[0])
        DriverFS.printStr(" tapes for ")
        DriverFS.printStr(filePath)
        DriverFS.printStr(" (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        extra.deallocate()
        ast.deallocate()
        toks.deallocate()
        src.deallocate()
        0
    }

    private static fun findTargetWithFlag(argc: i32, _ argv: Str, _ wantFlag: Str) -> Str {
        var saw = false
        var target: Str = ""
        for i in 2..(argc as usize) {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, wantFlag) { saw = true }
            else if DriverFS.strLength(a) > 0 && (a as *u8)[0] != '-' { target = a }
        }
        saw ? target : ""
    }

    private static fun tryVerifyExt(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if argc < 4 { return -1 }
        if DriverFS.strEquals(cmd, "verify") {
            let t: Str = DriverMlCli.findTargetWithFlag(argc: argc, argv, "--suggest-specs")
            if DriverFS.strLength(t) > 0 { return DriverMlCli.runSuggestSpecs(t0: t0, t) }
        }
        if DriverFS.strEquals(cmd, "verify-witness") {
            let t: Str = DriverMlCli.findTargetWithFlag(argc: argc, argv, "--pbt-tape")
            if DriverFS.strLength(t) > 0 { return DriverMlCli.runVerifyWitnessPbt(t0: t0, t) }
        }
        -1
    }

    /// Dispatches `al verify --suggest-specs`, `al verify-witness --pbt-tape`, `al bindgen`, and `al audit --boundaries [--binary]` (`-1` if unmatched).
    pub static fun tryMlCli(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        let vRc: i32 = DriverMlCli.tryVerifyExt(t0: t0, argc: argc, argv, cmd)
        if vRc >= 0 { return vRc }
        if DriverFS.strEquals(cmd, "bindgen") { return DriverMlCli.runBindgen(t0: t0, argc: argc, argv) }
        if argc < 4 || !DriverFS.strEquals(cmd, "audit") { return -1 }
        var flags = Span<u32>(stack: 2)
        let target: Str = DriverMlCli.parseAuditArgs(argc: argc, argv, &flags)
        if (flags[0] & 1) == 0 || DriverFS.strLength(target) == 0 { return -1 }
        if (flags[0] & 8) != 0 { return DriverMlCli.runAuditBinary(t0: t0, isJson: (flags[0] & 2) != 0, isStrict: (flags[0] & 16) != 0, allowMask: flags[1], target) }
        DriverMlCli.runAuditBoundaries(t0: t0, isJson: (flags[0] & 2) != 0, isAuto: (flags[0] & 4) != 0, target)
    }
}

test "DriverMlCli boundary JSON formatting and bindgen helpers compile cleanly" {
    var st = Span<u32>(stack: 16)
    let src: Span<u8> = b"proven mod p\npub fun f() -> i32 { 1 }\n"
    expect(BoundaryAudit.scanModule(src, &st))
    expect(st[0] == 1 && st[1] == 1 && st[2] == 1 && st[3] == 1)
}
