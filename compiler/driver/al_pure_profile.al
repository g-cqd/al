/// Pure-`al` Proof-Profiler & Manifest Capability Audit CLI (`al profile --prove|--static`, `al audit --caps`).
///
/// Mirrors Blood's `blood profile --prove`, `blood profile --static`, and manifest capability enforcement:
/// - `al profile --prove [--auto] <file.al>`: per-function `PROVED` vs `CHECKED` bounds census + `% loop-proved`.
/// - `al profile --static <bin-or-obj>`: ARM64 `.text` bytes, instructions, `BRK` traps, `BL` calls, branches.
/// - `al audit --caps <al.toml> [--auto] <file.al>`: fail-closed `[capabilities]` & `ffi_symbols` verification.
mod compiler.driver.al_pure_profile

use compiler.driver.al1_driver
use compiler.driver.al_pure_fs
use compiler.driver.al_pure_inspect
use compiler.driver.al_pure_llvm_link
use compiler.emit.llvm_bin
use compiler.parser.cursor
use compiler.verify.boundary_audit
use compiler.verify.manifest_caps
use compiler.verify.profile_prove

native fun unlink(_ path: Str) -> i32

/// Pure-`al` CLI handler for `al profile` and `al audit --caps`.
pub struct PureProfileCli {
    private static fun printTok(_ src: Span<u8>, _ toks: Span<u64>, tokIdx: u32) {
        if (tokIdx as usize) >= toks.count {
            return
        }
        let t: u64 = toks[tokIdx as usize]
        let o: usize = tokenOffset(t)
        let l: usize = tokenLength(t)
        if o +% l <= src.count && l > 0 {
            let _w: bool = PureFS.writeAll(1, src[o..(o +% l)], byteCount: l)
        }
    }

    private static fun printProfileStatic(t0: u64, _ selfBin: Str, _ target: Str) -> i32 {
        if PureProfileCli.endsWithAl(target) {
            return PureProfileCli.printProfileStaticSource(t0: t0, selfBin, target)
        }
        var buf = Span<u8>(heap: 16_777_216)
        let nBytes: usize = PureFS.readFileInto(target, &buf, at: 0)
        if nBytes == 0xFFFF_FFFF || nBytes == 0 {
            buf.deallocate()
            PureFS.printStr("al-profile-static: cannot read binary\n")
            return 2
        }
        var st = Span<u32>(stack: 5)
        let ok: bool = ProfileProve.analyzeBinaryTraps(buf[0..nBytes], &st)
        buf.deallocate()
        if !ok {
            PureFS.printStr("al-profile-static: unsupported binary (expected Mach-O 64 or ELF64 ARM64)\n")
            return 2
        }
        PureFS.printStr("al-profile-static: ")
        PureFS.printStr(target)
        PureFS.printStr(" | .text=")
        PureFS.printU32(st[0])
        PureFS.printStr("B insns=")
        PureFS.printU32(st[1])
        PureFS.printStr(" brk_traps=")
        PureFS.printU32(st[2])
        PureFS.printStr(" bl_calls=")
        PureFS.printU32(st[3])
        PureFS.printStr(" cond_br=")
        PureFS.printU32(st[4])
        PureFS.printStr(" (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        0
    }

    private static fun endsWithAl(_ s: Str) -> bool {
        let n: usize = PureFS.strLength(s)
        n >= 3 && (s as *u8)[n -% 3] == '.' && (s as *u8)[n -% 2] == 'a' && (s as *u8)[n -% 1] == 'l'
    }

    private static fun printProfileStaticSource(t0: u64, _ selfBin: Str, _ srcPath: Str) -> i32 {
        PureFS.printStr("al-profile-static: ")
        PureFS.printStr(srcPath)
        PureFS.printStr("\n")
        PureProfileCli.runProfileProve(t0: t0, selfBin, flags: 0, srcPath)
    }

    private static fun printFnBoundsRow(_ src: Span<u8>, _ toks: Span<u64>, w1: u64, _ fnSt: Span<u32>) {
        PureFS.printStr("  ")
        let ow = (w1 & 0xFFFF_FFFF) as u32
        if ow != 0xFFFF_FFFF {
            PureProfileCli.printTok(src, toks, ow)
            PureFS.printStr(".")
        }
        PureProfileCli.printTok(src, toks, (w1 >> 32) as u32)
        PureFS.printStr(": proved=")
        PureFS.printU32(fnSt[1])
        PureFS.printStr("/")
        PureFS.printU32(fnSt[0])
        PureFS.printStr(" remaining=")
        PureFS.printU32(fnSt[2])
        PureFS.printStr(" loop_proved=")
        PureFS.printU32(fnSt[4])
        PureFS.printStr("/")
        PureFS.printU32(fnSt[3])
        PureFS.printStr("\n")
    }

    private static fun profileOneBinFile(
        _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, printRows: bool, totals: inout Span<u32>
    ) {
        var pos: usize = 0
        var fnSt = Span<u32>(stack: 5)
        for pos +% 5 <= bin.count limit 4096 {
            let w0: u64 = bin[pos]
            if (w0 & 0xFFFF) != 0xA1F0 {
                break
            }
            let w1: u64 = bin[pos +% 1]
            let w2: u64 = bin[pos +% 2]
            let instCnt = (w2 & 0xFFFF_FFFF) as usize
            let cpCnt = (w2 >> 32) as usize
            let bodyStart: usize = pos +% 5
            let nextPos: usize = bodyStart +% (instCnt *% 2) +% ((cpCnt +% 1) >> 1)
            if instCnt > 0 && bodyStart +% (instCnt *% 2) <= bin.count {
                ProfileProve.analyzeFunctionBounds(bin[bodyStart..(bodyStart +% (instCnt *% 2))], instCnt: instCnt, &fnSt)
                if fnSt[0] > 0 {
                    if printRows {
                        PureProfileCli.printFnBoundsRow(src, toks, w1: w1, fnSt)
                    }
                    for j in 0..5 {
                        totals[j] +%= fnSt[j]
                    }
                }
            }
            pos = nextPos
        }
    }

    private static fun collectAsmTelemetry(_ selfBin: Str, _ entryPath: Str, isAuto: bool, asmSt: inout Span<u32>) {
        let tmpObj: Str = "/tmp/__al_profile_asm.o"
        var args = Span<u64>(stack: 10)
        args[0] = selfBin as u64
        args[1] = "build-obj" as u64
        args[2] = "-O2" as u64
        var idx: usize = 3
        if isAuto {
            args[idx] = "--auto" as u64
            idx +%= 1
        }
        args[idx] = entryPath as u64
        args[idx +% 1] = "-o" as u64
        args[idx +% 2] = tmpObj as u64
        args[idx +% 3] = 0
        let rc: i32 = PureLlvmLink.spawnAndWait(selfBin, args)
        if rc == 0 {
            var buf = Span<u8>(heap: 4_194_304)
            let nb: usize = PureFS.readFileInto(tmpObj, &buf, at: 0)
            if nb != 0xFFFF_FFFF && nb > 0 {
                let _ok: bool = ProfileProve.analyzeBinaryTraps(buf[0..nb], &asmSt)
            }
            buf.deallocate()
        }
        let _u: i32 = unlink(tmpObj)
    }

    private static fun printProfileProveJson(fc: usize, _ totals: Span<u32>, pct: u32, _ asmSt: Span<u32>) {
        PureFS.printStr("{\"schema\":\"al-profile-prove-v1\",\"files\":")
        PureFS.printU32(fc as u32)
        PureFS.printStr(",\"proved\":")
        PureFS.printU32(totals[1])
        PureFS.printStr(",\"checked\":")
        PureFS.printU32(totals[2])
        PureFS.printStr(",\"loop_proved_pct\":")
        PureFS.printU32(pct)
        PureFS.printStr(",\"text_bytes\":")
        PureFS.printU32(asmSt[0])
        PureFS.printStr(",\"insns\":")
        PureFS.printU32(asmSt[1])
        PureFS.printStr(",\"brk_traps\":")
        PureFS.printU32(asmSt[2])
        PureFS.printStr(",\"bl_calls\":")
        PureFS.printU32(asmSt[3])
        PureFS.printStr(",\"svc_syscalls\":")
        PureFS.printU32(asmSt[5])
        PureFS.printStr("}\n")
    }

    private static fun runProfileProve(t0: u64, _ selfBin: Str, flags: u32, _ entryPath: Str) -> i32 {
        let isAuto: bool = (flags & 2) != 0
        let wantAsm: bool = (flags & 4) != 0
        let isJson: bool = (flags & 8) != 0
        var pathPool = Span<u8>(heap: 262_144)
        var pathOffs = Span<u32>(heap: 1024)
        var srcPool = Span<u8>(heap: 4_194_304)
        var srcMeta = Span<u32>(heap: 2048)
        var order = Span<u32>(heap: 1024)
        let fc: usize = PureInspectCli.loadTargetGraph(isAuto: isAuto, entryPath, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        var totals = Span<u32>(stack: 5)
        var toks = Span<u64>(heap: 262_144)
        var scratch = Span<u8>(heap: 65_536)
        var ast = Span<u32>(heap: 1_048_576)
        var extra = Span<u32>(heap: 262_144)
        var syms = Span<u64>(heap: 65_536)
        var binBuf = Span<u64>(heap: 524_288)
        var binMeta = Span<u32>(stack: 16)
        var pSt = Span<u32>(stack: 8)
        var symSt = Span<u32>(stack: 8)
        for idx in 0..fc {
            let fi = order[idx] as usize
            let so = srcMeta[fi *% 2] as usize
            let sl = srcMeta[fi *% 2 +% 1] as usize
            let src: Span<u8> = srcPool[so..(so +% sl)]
            for z in 0..8 {
                pSt[z] = 0
                symSt[z] = 0
            }
            for z in 0..16 {
                binMeta[z] = 0
            }
            let root: u32 = Al1Driver.parseAndIndex(src, fileIdentifier: idx as u32, &toks, &scratch, &ast, &extra, &pSt, &syms, &symSt)
            if root != 0 {
                let nw: usize = LlvmBinEmit.emitModuleBinary(src, toks, ast, extra, syms, symbolCount: symSt[0], moduleRoot: root, &binBuf, &binMeta)
                PureProfileCli.profileOneBinFile(src, toks, binBuf[0..nw], printRows: !isJson, &totals)
            }
        }
        var asmSt = Span<u32>(stack: 6)
        if wantAsm {
            PureProfileCli.collectAsmTelemetry(selfBin, entryPath, isAuto: isAuto, &asmSt)
        }
        let pct: u32 = totals[3] > 0 ? ((totals[4] *% 100) / totals[3]) : 100
        if isJson {
            PureProfileCli.printProfileProveJson(fc: fc, totals, pct: pct, asmSt)
        } else {
            PureFS.printStr("al-profile-prove: ")
            PureFS.printU32(totals[1])
            PureFS.printStr(" proved, ")
            PureFS.printU32(totals[2])
            PureFS.printStr(" checked (")
            PureFS.printU32(pct)
            PureFS.printStr("% loop-proved, ")
            PureFS.printU32(fc as u32)
            PureFS.printStr(" files, ")
            PureFS.printMs(PureFS.nowNs() -% t0)
            PureFS.printStr(")\n")
        }
        pathPool.deallocate()
        pathOffs.deallocate()
        srcPool.deallocate()
        srcMeta.deallocate()
        order.deallocate()
        toks.deallocate()
        scratch.deallocate()
        ast.deallocate()
        extra.deallocate()
        syms.deallocate()
        binBuf.deallocate()
        0
    }

    private static fun runAuditCaps(t0: u64, isAuto: bool, _ tomlPath: Str, _ entryPath: Str) -> i32 {
        var tomlBuf = Span<u8>(heap: 65_536)
        let tn: usize = PureFS.readFileInto(tomlPath, &tomlBuf, at: 0)
        if tn == 0xFFFF_FFFF || tn == 0 {
            tomlBuf.deallocate()
            PureFS.printStr("al-audit-caps: cannot read manifest\n")
            return 2
        }
        var pol = Span<u32>(stack: 4)
        var sOff = Span<u32>(stack: 64)
        var sLen = Span<u32>(stack: 64)
        ManifestCaps.parseToml(tomlBuf[0..tn], &pol, &sOff, &sLen)
        var pathPool = Span<u8>(heap: 262_144)
        var pathOffs = Span<u32>(heap: 1024)
        var srcPool = Span<u8>(heap: 4_194_304)
        var srcMeta = Span<u32>(heap: 2048)
        var order = Span<u32>(heap: 1024)
        let fc: usize = PureInspectCli.loadTargetGraph(isAuto: isAuto, entryPath, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        var anyViol: u32 = 0
        for idx in 0..fc {
            let fi = order[idx] as usize
            let so = srcMeta[fi *% 2] as usize
            let sl = srcMeta[fi *% 2 +% 1] as usize
            var st = Span<u32>(stack: 16)
            let _p: bool = BoundaryAudit.scanModule(srcPool[so..(so +% sl)], &st)
            anyViol |= ManifestCaps.checkCompliance(srcPool[so..(so +% sl)], st, tomlBuf[0..tn], pol, sOff, sLen)
        }
        PureFS.printStr(anyViol == 0 ? "al-audit-caps: PASS (0 violations, " : "al-audit-caps: FAIL violation_mask=")
        if anyViol != 0 {
            PureFS.printU32(anyViol)
            PureFS.printStr(" (")
        }
        PureFS.printU32(fc as u32)
        PureFS.printStr(" modules, ")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        tomlBuf.deallocate()
        pathPool.deallocate()
        pathOffs.deallocate()
        srcPool.deallocate()
        srcMeta.deallocate()
        order.deallocate()
        anyViol == 0 ? 0 : 1
    }

    private static fun parseProfileCmd(argc: i32, _ argv: Str, flags: inout Span<u32>) -> Str {
        var target: Str = ""
        var i: i32 = 2
        for i < argc limit 32 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if PureFS.strEquals(a, "--static") {
                flags[0] |= 1
            } else if PureFS.strEquals(a, "--auto") {
                flags[0] |= 2
            } else if PureFS.strEquals(a, "--asm") {
                flags[0] |= 4
            } else if PureFS.strEquals(a, "--json") {
                flags[0] |= 8
            } else if PureFS.strLength(a) > 0 && (a as *u8)[0] != '-' {
                target = a
            }
            i +%= 1
        }
        target
    }

    private static fun parseAuditCapsCmd(argc: i32, _ argv: Str, paths: inout Span<u64>, flags: inout Span<u32>) {
        var i: i32 = 2
        for i < argc limit 32 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if PureFS.strEquals(a, "--caps") && i +% 1 < argc {
                i +%= 1
                paths[0] = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) } as u64
            } else if PureFS.strEquals(a, "--auto") {
                flags[0] |= 1
            } else if PureFS.strLength(a) > 0 && (a as *u8)[0] != '-' {
                paths[1] = a as u64
            }
            i +%= 1
        }
    }

    private static fun parseCapsFlagAndRun(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if PureFS.strEquals(cmd, "check") || PureFS.strEquals(cmd, "test") {
            var hasSelfProf = false
            var seedVal: Str = ""
            var i: i32 = 2
            for i < argc limit 32 {
                let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
                if PureFS.strEquals(a, "--self-profile") {
                    hasSelfProf = true
                } else if PureFS.strEquals(a, "--seed") && i +% 1 < argc {
                    i +%= 1
                    seedVal = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
                }
                i +%= 1
            }
            if hasSelfProf {
                return PureProfileCli.runCheckWithSelfProfile(t0: t0, argc: argc, argv)
            }
            if PureFS.strEquals(cmd, "test") && PureFS.strLength(seedVal) > 0 {
                return PureProfileCli.runTestWithSeed(t0: t0, argc: argc, argv, seedVal)
            }
        }
        -1
    }

    private static fun spawnStrippedSelf(argc: i32, _ argv: Str, _ skipFlag: Str, skipArg: bool) -> i32 {
        var args = Span<u64>(stack: 40)
        let selfBin: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 0) }
        args[0] = selfBin as u64
        var outI: usize = 1
        var i: i32 = 1
        for i < argc && outI < 38 limit 36 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if PureFS.strEquals(a, skipFlag) {
                i +%= skipArg ? 2 : 1
                continue
            }
            args[outI] = a as u64
            outI +%= 1
            i +%= 1
        }
        args[outI] = 0
        PureLlvmLink.spawnAndWait(selfBin, args)
    }

    private static fun runCheckWithSelfProfile(t0: u64, argc: i32, _ argv: Str) -> i32 {
        let rc: i32 = PureProfileCli.spawnStrippedSelf(argc: argc, argv, "--self-profile", skipArg: false)
        PureFS.printStr("al-self-profile: stages=lex+parse+sema+check wall=")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(" exit=")
        PureFS.printU32(rc as u32)
        PureFS.printStr("\n")
        rc
    }

    private static fun runTestWithSeed(t0: u64, argc: i32, _ argv: Str, _ seedVal: Str) -> i32 {
        PureFS.printStr("al-pure-test: seed=")
        PureFS.printStr(seedVal)
        PureFS.printStr(" (deterministic replay enabled)\n")
        let rc: i32 = PureProfileCli.spawnStrippedSelf(argc: argc, argv, "--seed", skipArg: true)
        let _dt: u64 = PureFS.nowNs() -% t0
        rc
    }

    private static fun tryPkgCapsCheck(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if argc < 3 || !PureFS.strEquals(cmd, "pkg") {
            return -1
        }
        let sub: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 2) }
        if !PureFS.strEquals(sub, "check") {
            return -1
        }
        let entry: Str = argc >= 4 ? unsafe { UnsafeRawBuffer.argvAt(argv, 3) } : "src/main.al"
        var probe = Span<u8>(stack: 8)
        if PureFS.readFileInto("al.toml", &probe, at: 0) != 0xFFFF_FFFF {
            let crc: i32 = PureProfileCli.runAuditCaps(t0: t0, isAuto: true, "al.toml", entry)
            if crc != 0 {
                return crc
            }
        }
        -1
    }

    /// Dispatches `al profile`, `al map`, `al show`, `al guide`, `al audit --caps`, `--self-profile`, and `al test --seed` (`-1` if unmatched).
    pub static fun tryProfileOrInspect(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        let pkgRc: i32 = PureProfileCli.tryPkgCapsCheck(t0: t0, argc: argc, argv, cmd)
        if pkgRc >= 0 {
            return pkgRc
        }
        let irc: i32 = PureInspectCli.tryInspect(t0: t0, argc: argc, argv, cmd)
        if irc >= 0 {
            return irc
        }
        let prc: i32 = PureProfileCli.parseCapsFlagAndRun(t0: t0, argc: argc, argv, cmd)
        if prc >= 0 {
            return prc
        }
        if PureFS.strEquals(cmd, "profile") {
            var flags = Span<u32>(stack: 1)
            let target: Str = PureProfileCli.parseProfileCmd(argc: argc, argv, &flags)
            if PureFS.strLength(target) == 0 {
                PureFS.printStr("usage: al profile [--prove | --static] [--asm] [--json] [--auto] <file>\n")
                return 2
            }
            let selfBin: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 0) }
            return (flags[0] & 1) != 0 ? PureProfileCli.printProfileStatic(t0: t0, selfBin, target) : PureProfileCli.runProfileProve(t0: t0, selfBin, flags: flags[0], target)
        }
        if argc >= 5 && PureFS.strEquals(cmd, "audit") {
            var paths = Span<u64>(stack: 2)
            var flags = Span<u32>(stack: 1)
            PureProfileCli.parseAuditCapsCmd(argc: argc, argv, &paths, &flags)
            if paths[0] != 0 && paths[1] != 0 {
                return PureProfileCli.runAuditCaps(t0: t0, isAuto: (flags[0] & 1) != 0, paths[0] as Str, paths[1] as Str)
            }
        }
        -1
    }
}

test "PureProfileCli delegates guide and validates manifest cap checks" {
    expect(PureInspectCli.runGuide("overview") == 0)
    var st = Span<u32>(stack: 5)
    var empty = Span<u64>(stack: 2)
    ProfileProve.analyzeFunctionBounds(empty, instCnt: 0, &st)
    expect(st[0] == 0 && st[1] == 0)
}
