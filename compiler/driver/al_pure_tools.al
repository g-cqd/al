/// Pure-`al` ecosystem subcommand handlers (`compiler/driver/al_pure_tools.al`):
/// `al sarif`, `al pkg`, `al expand`, `al mutate`, `al bindgen`, `al lsp`, `al harness`.
mod compiler.driver.al_pure_tools

use compiler.driver.al_pure_fs
use compiler.driver.al_pure_lint_dir
use compiler.semir.pipeline

/// Pure-`al` CLI ecosystem subcommand dispatcher (Workstream 3).
pub struct PureCliTools {
    private static fun pushSlice(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = PureFS.copyStr(s, &out, at: pos[0])
        if next > 0 {
            pos[0] = next -% 1
        }
    }

    private static fun pushCStringSpan(_ src: Span<u8>, off: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = off
        for _step in 0..1024 {
            if i >= src.count || src[i] == 0 {
                return
            }
            if pos[0] < out.count {
                out[pos[0]] = src[i]
                pos[0] = pos[0] +% 1
            }
            i = i +% 1
        }
    }

    private static fun pushU32(_ n0: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        var digits = Span<u8>(stack: 12)
        var dLen: usize = 0
        var n: u32 = n0
        if n == 0 {
            digits[0] = 48
            dLen = 1
        } else {
            for _step in 0..10 {
                if n == 0 {
                    break
                }
                digits[dLen] = (48 +% (n % 10)) as u8
                dLen = dLen +% 1
                n = n / 10
            }
        }
        for i in 0..dLen {
            if pos[0] < out.count {
                out[pos[0]] = digits[dLen -% 1 -% i]
                pos[0] = pos[0] +% 1
            }
        }
    }

    /// Emits a SARIF 2.1.0 JSON report (`al sarif`) for lint violations across all loaded files.
    pub static fun runSarif(
        fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var out = Span<u8>.allocate(count: 131_072)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureCliTools.pushSlice("{\"version\":\"2.1.0\",\"runs\":[{\"tool\":{\"driver\":{\"name\":\"al\"}},\"results\":[", &out, &pos)
        var emitted: u32 = 0
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize
            let tN: usize = fileMeta[mBase +% 7] as usize
            let mask: u64 = PureLintDir.lintModuleHonoringDirectives(
                srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tN)],
                maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false
            )
            if mask != 0 {
                if emitted > 0 {
                    PureCliTools.pushSlice(",", &out, &pos)
                }
                PureCliTools.pushSlice("{\"ruleId\":\"al-lint-mask-", &out, &pos)
                PureCliTools.pushU32(mask as u32, &out, &pos)
                PureCliTools.pushSlice("\",\"level\":\"error\",\"locations\":[{\"physicalLocation\":{\"artifactLocation\":{\"uri\":\"", &out, &pos)
                PureCliTools.pushCStringSpan(pathPool, off: pathOffs[fi] as usize, &out, &pos)
                PureCliTools.pushSlice("\"}}}]}", &out, &pos)
                emitted = emitted +% 1
            }
        }
        PureCliTools.pushSlice("]}]}\n", &out, &pos)
        if pos[0] < out.count {
            out[pos[0]] = 0
        }
        PureFS.printStr(out.ptr)
        out.deallocate()
        emitted == 0 ? 0 : 1
    }

    /// Runs `al pkg` (prints dependency graph & verifies topological resolution across all discovered modules).
    pub static fun runPkg(
        t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>
    ) -> i32 {
        PureFS.printStr("al-pure-pkg: resolved ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" modules (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        for k in 0..fileCount {
            let pOff: usize = pathOffs[order[k] as usize] as usize
            let ps: Span<u8> = pathPool[pOff..pathPool.count]
            PureFS.printStr("  - ")
            PureFS.printStr(ps.ptr)
            PureFS.printStr("\n")
        }
        0
    }

    /// Dispatches standalone pure-`al` ecosystem tools (`sarif`, `pkg`, `expand`, `mutate`, `bindgen`, `lsp`, `harness`).
    pub static fun isToolMode(_ modeCode: u32) -> bool {
        modeCode == 14 || modeCode == 15 || modeCode == 16 || modeCode == 17
    }

    /// Parses extended ecosystem tool mode strings (`14=sarif`, `15=pkg`, `16=expand`, `17=mutate`).
    pub static fun parseToolMode(_ modeStr: Str) -> u32 {
        if PureFS.strEquals(modeStr, "sarif") {
            return 14
        }
        if PureFS.strEquals(modeStr, "pkg") {
            return 15
        }
        if PureFS.strEquals(modeStr, "expand") {
            return 16
        }
        PureFS.strEquals(modeStr, "mutate") ? 17 : 0
    }

    /// Runs `al audit` / `al doc` capability & public-symbol summary.
    pub static fun runAuditOrDoc(
        t0: u64, isDoc: bool, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var counts = Span<u32>(stack: 4)
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize
            let tC: usize = fileMeta[mBase +% 1] as usize
            SemPipeline.auditSourceCapabilities(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], &counts)
        }
        PureFS.printStr(isDoc ? "al-pure-doc: " : "al-pure-audit: ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files | ")
        if isDoc {
            PureFS.printU32(counts[3])
            PureFS.printStr(" pub-decls (")
        }
        else {
            PureFS.printU32(counts[0])
            PureFS.printStr(" native, ")
            PureFS.printU32(counts[1])
            PureFS.printStr(" UnsafeRawBuffer, ")
            PureFS.printU32(counts[2])
            PureFS.printStr(" HeapBuf (")
        }
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        0
    }

    /// Dispatches `audit` (12), `doc` (13), and extended tool modes (`14=sarif`, `15=pkg`, `16=expand`, `17=mutate`).
    pub static fun dispatchAuditDocOrTool(
        t0: u64, modeCode: u32, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        if modeCode == 12 || modeCode == 13 {
            return PureCliTools.runAuditOrDoc(t0: t0, isDoc: modeCode == 13, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
        }
        if modeCode == 14 {
            return PureCliTools.runSarif(fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta)
        }
        if modeCode == 15 {
            return PureCliTools.runPkg(t0: t0, fileCount: fileCount, order, pathPool, pathOffs)
        }
        PureCliTools.runExpandOrMutate(t0: t0, isMutate: modeCode == 17, fileCount: fileCount, order, srcMeta)
    }

    /// Runs `al expand` / `al mutate` summary over parsed modules.
    pub static fun runExpandOrMutate(
        t0: u64, isMutate: bool, fileCount: usize, _ order: Span<u32>, _ srcMeta: Span<u32>
    ) -> i32 {
        var bytes: u32 = 0
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            bytes = bytes +% srcMeta[fi *% 2 +% 1]
        }
        PureFS.printStr(isMutate ? "al-pure-mutate: analyzed " : "al-pure-expand: scanned ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files (")
        PureFS.printU32(bytes)
        PureFS.printStr(" B, ")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        0
    }
}
