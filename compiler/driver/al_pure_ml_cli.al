/// Pure-`al` Open-World ML & FFI CLI Driver (`al bindgen` & `al audit --boundaries`).
///
/// Dispatches:
/// - `al bindgen [--c-header | --python] <file.al> [-o out]`
/// - `al audit --boundaries [--json] [--auto] <file.al>`
mod compiler.driver.al_pure_ml_cli

use compiler.driver.al_pure_fs
use compiler.emit.bindgen_emit
use compiler.verify.boundary_audit

/// Pure-`al` CLI orchestrator for `al bindgen` and `al audit --boundaries`.
pub struct PureMlCli {
    private static fun writeBindgenOutput(t0: u64, isPy: bool, nFns: u32, _ outPath: Str, _ out: Span<u8>, len: usize) -> bool {
        if PureFS.strLength(outPath) == 0 {
            return PureFS.writeAll(1, out, byteCount: len)
        }
        let ok: bool = PureFS.writeFile(outPath, out, byteCount: len)
        PureFS.printStr("al-pure-bindgen: ")
        PureFS.printU32(nFns)
        PureFS.printStr(isPy ? " Python ctypes bindings -> " : " C11 declarations -> ")
        PureFS.printStr(outPath)
        PureFS.printStr(" (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        ok
    }

    private static fun parseBindgenArgs(argc: i32, _ argv: Str, paths: inout Span<u64>, flags: inout Span<u32>) {
        var i: i32 = 2
        for i < argc limit 32 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if PureFS.strEquals(a, "--python") {
                flags[0] = 1
            } else if PureFS.strEquals(a, "--c-header") {
                flags[0] = 0
            } else if PureFS.strEquals(a, "-o") && i +% 1 < argc {
                i +%= 1
                paths[1] = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) } as u64
            } else if PureFS.strLength(a) > 0 && (a as *u8)[0] != '-' {
                paths[0] = a as u64
            }
            i +%= 1
        }
    }

    private static fun runBindgen(t0: u64, argc: i32, _ argv: Str) -> i32 {
        var paths = Span<u64>(stack: 2)
        var flags = Span<u32>(stack: 1)
        PureMlCli.parseBindgenArgs(argc: argc, argv, &paths, &flags)
        let inPath: Str = paths[0] != 0 ? (paths[0] as Str) : ""
        let outPath: Str = paths[1] != 0 ? (paths[1] as Str) : ""
        let isPy: bool = flags[0] != 0
        if PureFS.strLength(inPath) == 0 {
            PureFS.printStr("usage: al bindgen [--c-header | --python] <file.al> [-o out]\n")
            return 2
        }
        var src = Span<u8>(heap: 524_288)
        let nBytes: usize = PureFS.readFileInto(inPath, &src, at: 0)
        if nBytes == 0xFFFF_FFFF || nBytes == 0 {
            src.deallocate()
            return 2
        }
        var out = Span<u8>(heap: 524_288)
        var pos = Span<usize>(stack: 1)
        let nFns: u32 = isPy ? BindgenEmit.emitPythonCtypes(src[0..nBytes], &out, &pos) : BindgenEmit.emitCHeader(src[0..nBytes], &out, &pos)
        src.deallocate()
        let ok: bool = PureMlCli.writeBindgenOutput(t0: t0, isPy: isPy, nFns: nFns, outPath, out, len: pos[0])
        out.deallocate()
        ok ? 0 : 2
    }

    private static fun printBoundaryJson(_ stats: Span<u32>) {
        let totalNative: u32 = stats[6] +% stats[7] +% stats[8] +% stats[9] +% stats[10]
        let pct: u32 = stats[0] > 0 ? ((stats[1] *% 100) / stats[0]) : 0
        PureFS.printStr("{\"schema\":\"al-trust-boundary-v1\",\"total_modules\":")
        PureFS.printU32(stats[0])
        PureFS.printStr(",\"proven_modules\":")
        PureFS.printU32(stats[1])
        PureFS.printStr(",\"purity_percent\":")
        PureFS.printU32(pct)
        PureFS.printStr(",\"total_funs\":")
        PureFS.printU32(stats[2])
        PureFS.printStr(",\"proven_funs\":")
        PureFS.printU32(stats[3])
        PureFS.printStr(",\"spec_clauses\":")
        PureFS.printU32(stats[4])
        PureFS.printStr(",\"unsafe_blocks\":")
        PureFS.printU32(stats[5])
        PureFS.printStr(",\"export_c\":")
        PureFS.printU32(stats[11])
        PureFS.printStr(",\"linear_types\":")
        PureFS.printU32(stats[12])
        PureFS.printStr(",\"native_total\":")
        PureFS.printU32(totalNative)
        PureFS.printStr(",\"native_mmap\":")
        PureFS.printU32(stats[6])
        PureFS.printStr(",\"native_gpu_objc\":")
        PureFS.printU32(stats[7])
        PureFS.printStr(",\"native_ffi_dl\":")
        PureFS.printU32(stats[8])
        PureFS.printStr(",\"native_posix_io\":")
        PureFS.printU32(stats[9])
        PureFS.printStr(",\"native_other\":")
        PureFS.printU32(stats[10])
        PureFS.printStr("}\n")
    }

    private static fun printBoundaryText(t0: u64, _ stats: Span<u32>) {
        let totalNative: u32 = stats[6] +% stats[7] +% stats[8] +% stats[9] +% stats[10]
        let pct: u32 = stats[0] > 0 ? ((stats[1] *% 100) / stats[0]) : 0
        PureFS.printStr("al-pure-audit-boundaries: ")
        PureFS.printU32(stats[1])
        PureFS.printStr("/")
        PureFS.printU32(stats[0])
        PureFS.printStr(" proven mods (")
        PureFS.printU32(pct)
        PureFS.printStr("%) | ")
        PureFS.printU32(stats[3])
        PureFS.printStr("/")
        PureFS.printU32(stats[2])
        PureFS.printStr(" proven funs, ")
        PureFS.printU32(stats[4])
        PureFS.printStr(" spec clauses | boundaries: ")
        PureFS.printU32(stats[5])
        PureFS.printStr(" unsafe, ")
        PureFS.printU32(stats[11])
        PureFS.printStr(" @export, ")
        PureFS.printU32(stats[12])
        PureFS.printStr(" linear, ")
        PureFS.printU32(totalNative)
        PureFS.printStr(" native (mmap=")
        PureFS.printU32(stats[6])
        PureFS.printStr(" gpu=")
        PureFS.printU32(stats[7])
        PureFS.printStr(" dl=")
        PureFS.printU32(stats[8])
        PureFS.printStr(" io=")
        PureFS.printU32(stats[9])
        PureFS.printStr(" other=")
        PureFS.printU32(stats[10])
        PureFS.printStr(") (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
    }

    private static fun runAuditBoundaries(t0: u64, isJson: bool, isAuto: bool, _ entryPath: Str) -> i32 {
        var stats = Span<u32>(stack: 16)
        if isAuto {
            var pathPool = Span<u8>(heap: 262_144)
            var pathOffs = Span<u32>(heap: 1024)
            var srcPool = Span<u8>(heap: 8_388_608)
            var srcMeta = Span<u32>(heap: 2048)
            var order = Span<u32>(heap: 1024)
            let fc: usize = PureFS.discoverGraph(entryPath, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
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
            let nBytes: usize = PureFS.readFileInto(entryPath, &src, at: 0)
            if nBytes == 0xFFFF_FFFF || nBytes == 0 {
                src.deallocate()
                return 2
            }
            let _p: bool = BoundaryAudit.scanModule(src[0..nBytes], &stats)
            src.deallocate()
        }
        if isJson {
            PureMlCli.printBoundaryJson(stats)
        } else {
            PureMlCli.printBoundaryText(t0: t0, stats)
        }
        0
    }

    private static fun parseAuditArgs(argc: i32, _ argv: Str, flags: inout Span<u32>) -> Str {
        var target: Str = ""
        var i: i32 = 2
        for i < argc limit 32 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if PureFS.strEquals(a, "--boundaries") {
                flags[0] |= 1
            } else if PureFS.strEquals(a, "--json") {
                flags[0] |= 2
            } else if PureFS.strEquals(a, "--auto") {
                flags[0] |= 4
            } else if PureFS.strLength(a) > 0 && (a as *u8)[0] != '-' {
                target = a
            }
            i +%= 1
        }
        target
    }

    /// Dispatches `al bindgen ...` and `al audit --boundaries ...` (`-1` if unmatched).
    pub static fun tryMlCli(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if PureFS.strEquals(cmd, "bindgen") {
            return PureMlCli.runBindgen(t0: t0, argc: argc, argv)
        }
        if argc < 4 || !PureFS.strEquals(cmd, "audit") {
            return -1
        }
        var flags = Span<u32>(stack: 1)
        let target: Str = PureMlCli.parseAuditArgs(argc: argc, argv, &flags)
        if (flags[0] & 1) == 0 || PureFS.strLength(target) == 0 {
            return -1
        }
        PureMlCli.runAuditBoundaries(t0: t0, isJson: (flags[0] & 2) != 0, isAuto: (flags[0] & 4) != 0, target)
    }
}

test "PureMlCli boundary JSON formatting and bindgen helpers compile cleanly" {
    var st = Span<u32>(stack: 16)
    let src: Span<u8> = b"proven mod p\npub fun f() -> i32 { 1 }\n"
    expect(BoundaryAudit.scanModule(src, &st))
    expect(st[0] == 1 && st[1] == 1 && st[2] == 1 && st[3] == 1)
}
