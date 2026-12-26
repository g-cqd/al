/// `al` Typed LLVM-IR Emit-Rejection Diagnostic Renderer (`mod compiler.driver.al_diag_emit`).
///
/// Extracted alongside `DriverDiag` (`compiler.driver.al_diag`) so both files stay strictly `<= 500` lines.
/// Renders `E0301..E0316` with `file:line:col`, source snippet, underline caret, and actionable `help:` hint
/// whenever `al1_emit_llvm` / `al1_emit_llvm_bin` rejects an unsupported or ill-typed construct.
mod compiler.driver.al_diag_emit

use compiler.driver.al_diag
use compiler.driver.al_fs
use compiler.emit.llvm_emit_err
use compiler.lint.diag_codes
use compiler.lint.diag_fmt
use compiler.parser.cursor
use compiler.verify.trust_boundary

/// Failure-only renderer for `bst[241..242]` / `bcur[32..34]` emit rejections.
pub struct DriverDiagEmit {
    private static fun printFallback(code: u32) {
        let cSl: Span<u8> = LlvmEmitErr.errorCode(code)
        let mSl: Span<u8> = LlvmEmitErr.errorMessage(code)
        DriverFS.printStr("al emit [")
        let _w0: bool = DriverFS.writeAll(1, cSl, byteCount: cSl.count)
        DriverFS.printStr("]: ")
        let _w1: bool = DriverFS.writeAll(1, mSl, byteCount: mSl.count)
        DriverFS.printStr("\n")
    }

    private static fun readRejectionInfo(_ fileMeta: Span<u32>, _ bcur: Span<u32>, outInfo: inout Span<u32>) {
        let fromCur: bool = bcur.count >= 35 && bcur[32] != 0
        if fromCur {
            outInfo[0] = bcur[32]
            outInfo[1] = bcur[33]
            outInfo[2] = bcur[34]
            return
        }
        if fileMeta.count >= 32_791 && fileMeta[32_788] != 0 {
            outInfo[0] = fileMeta[32_788]
            outInfo[1] = fileMeta[32_789]
            outInfo[2] = fileMeta[32_790]
            return
        }
        outInfo[0] = LlvmEmitErr.unsupportedExpr()
        outInfo[1] = 0xFFFF_FFFF
        outInfo[2] = 0
    }

    /// Prints an informative `al comptime: #assert failed` message including evaluated LHS vs RHS when available.
    pub static fun printComptimeAssertFail(_ errLine: Span<u32>) {
        DriverFS.printStr("al comptime: #assert failed at line ")
        DriverFS.printU32(errLine[0])
        if errLine.count >= 4 && errLine[1] != 0 {
            DriverFS.printStr(" (evaluated: ")
            DriverFS.printU32(errLine[2])
            DriverFS.printStr(" vs ")
            DriverFS.printU32(errLine[3])
            DriverFS.printStr(")")
        }
        DriverFS.printStr("\n")
    }

    /// Emits a pinpointed `E0204`/`E0205` diagnostic for `TrustBoundary` / `UnsafeEffectAudit`,
    /// underlining the exact offending `use foo.bar`, `unsafe`/raw-ptr, or `effects unsafe` callee token!
    pub static fun emitTrustBoundaryIfAny(diagFlags: u32, _ ctx: Span<u64>) -> bool {
        let fileCount = ctx[0] as usize
        if fileCount == 0 { return false }
        let order: Span<u32> = unsafe { Span(ctx[1] as *u32, count: 4096) }
        let pathPool: Span<u8> = unsafe { Span(ctx[2] as *u8, count: 524_288) }
        let pathOffs: Span<u32> = unsafe { Span(ctx[3] as *u32, count: 4096) }
        let fileMeta: Span<u32> = unsafe { Span(ctx[9] as *u32, count: 32_800) }
        let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
        let srcMeta: Span<u32> = unsafe { Span(ctx[5] as *u32, count: 8192) }
        let tokPool: Span<u64> = unsafe { Span(ctx[6] as *u64, count: ctx[12] as usize) }
        var vInfo = Span<u32>(stack: 4)
        if !TrustBoundary.findFirstViolation(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, &vInfo) {
            return false
        }
        let fIdx = vInfo[0] as usize
        let fi = order[fIdx] as usize
        let sOff = srcMeta[fi *% 2] as usize
        let src: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
        let tO = fileMeta[fIdx *% 8] as usize
        let toks: Span<u64> = tokPool[tO..(tO +% (fileMeta[fIdx *% 8 +% 1] as usize))]
        let tokIdx = vInfo[1] as usize
        let subKind: u32 = vInfo[2]
        let spInfo: u64 = subKind == 1
            ? TrustBoundary.importSpanInfo(toks, useTokIdx: tokIdx)
            : (((tokIdx < toks.count ? (tokenOffset(toks[tokIdx]) as u64) : 0) << 32)
                | ((tokIdx < toks.count ? (tokenLength(toks[tokIdx]) as u64) : 1) & 0xFFFF_FFFF))
        let errKind: u32 = subKind == 3 ? 14 : 13
        let msg: Span<u8> = subKind == 3
            ? b"calling an `effects unsafe` function requires `effects unsafe` in caller spec"
            : (subKind == 2
                ? b"unsafe block or raw pointer access requires `effects unsafe` in function spec"
                : b"proven module imports non-proven module (trust boundary violation)")
        let help: Span<u8> = subKind == 3
            ? b"add `unsafe` to caller `spec { effects ... }` or invoke a safe verified wrapper"
            : (subKind == 2
                ? b"add `unsafe` to `spec { effects ... }` or remove the raw pointer/unsafe operation"
                : b"promote the imported module to `proven mod` or remove this `use` from the proven module")
        DriverDiag.emitCoded(
            diagFlags: diagFlags, level: DiagFmt.sevError(),
            DiagCodes.errorCode(errKind), msg, help,
            DriverDiag.pathSliceAt(pathPool, pathOffs, fi: fi), src, spanInfo: spInfo
        )
        true
    }

    /// Prints an informative `al capi: unresolved callee` diagnostic including caller function & 1-based line number.
    pub static fun printUnresolvedCallee(_ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ cname: Span<u8>, nt: u32) {
        DriverFS.printStr("al capi: unresolved callee '")
        DriverFS.printStr(cname.ptr)
        DriverFS.printStr("'")
        if ct.count >= 53 && ct[52] != 0 {
            DriverFS.printStr(" called from '")
            DriverFS.printStr(ct[52] as Str)
            DriverFS.printStr("'")
        }
        if nt < 0xFFFF_0000 {
            let rawTok = (nt & 0xFFFFF) as usize
            if rawTok < toks.count {
                let off: usize = tokenOffset(toks[rawTok])
                let lim: usize = off <= src.count ? off : src.count
                var line: u32 = 1
                for i in 0..lim { if src[i] == 10 { line +%= 1 } }
                DriverFS.printStr(" (line ")
                DriverFS.printU32(line)
                DriverFS.printStr(")")
            }
        }
        DriverFS.printStr("\n")
    }

    /// Emits a rich coded `file:line:col` diagnostic for a typed LLVM-IR emit rejection (`bcur[32..34]` or `fileMeta[32_788..32_790]`).
    pub static fun emitRejection(_ fileMeta: Span<u32>, _ bcur: Span<u32>) {
        var info = Span<u32>(stack: 4)
        DriverDiagEmit.readRejectionInfo(fileMeta, bcur, &info)
        let code: u32 = info[0]
        let tokIdx: u32 = info[1]
        let fPlus1: u32 = info[2]
        let dcAddr: u64 = (fileMeta[32_786] as u64) | ((fileMeta[32_787] as u64) << 32)
        if dcAddr == 0 || fPlus1 == 0 {
            DriverDiagEmit.printFallback(code: code)
            return
        }
        let ctx: Span<u64> = unsafe { Span(dcAddr as *u64, count: 16) }
        let fIdx = (fPlus1 -% 1) as usize
        if fIdx >= (ctx[0] as usize) {
            DriverDiagEmit.printFallback(code: code)
            return
        }
        let order: Span<u32> = unsafe { Span(ctx[1] as *u32, count: 4096) }
        let pathPool: Span<u8> = unsafe { Span(ctx[2] as *u8, count: 524_288) }
        let pathOffs: Span<u32> = unsafe { Span(ctx[3] as *u32, count: 4096) }
        let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
        let srcMeta: Span<u32> = unsafe { Span(ctx[5] as *u32, count: 8192) }
        let tokPool: Span<u64> = unsafe { Span(ctx[6] as *u64, count: ctx[12] as usize) }
        let fi = order[fIdx] as usize
        let sOff = srcMeta[fi *% 2] as usize
        let src: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
        let tO = fileMeta[fIdx *% 8] as usize
        let toks: Span<u64> = tokPool[tO..(tO +% (fileMeta[fIdx *% 8 +% 1] as usize))]
        let validT: bool = (tokIdx as usize) < toks.count && tokenKind(toks[tokIdx as usize]) != 0
        let off: u64 = validT ? (tokenOffset(toks[tokIdx as usize]) as u64) : 0
        let len: u64 = validT ? (tokenLength(toks[tokIdx as usize]) as u64) : 1
        DriverDiag.emitCoded(
            diagFlags: fileMeta[32_784], level: DiagFmt.sevError(),
            LlvmEmitErr.errorCode(code), LlvmEmitErr.errorMessage(code), LlvmEmitErr.errorHelp(code),
            DriverDiag.pathSliceAt(pathPool, pathOffs, fi: fi), src, spanInfo: (off << 32) | (len & 0xFFFF_FFFF)
        )
    }

    /// Emits a multi-span JSON diagnostic with `"related": [...]` using a `16 KiB` (`>= 8 KiB`) buffer (`t634`).
    pub static fun emitCodedRelated(
        level: u32, _ code: Span<u8>, _ msg: Span<u8>, _ help: Span<u8>, _ path: Span<u8>,
        _ loc: Span<u32>, _ relPath: Span<u8>, _ relMsg: Span<u8>, _ relTriples: Span<u32>, relCount: usize
    ) {
        var out = Span<u8>.allocate(count: 16_384)
        let n: usize = DiagFmt.renderJsonWithRelated(
            level: level, code, msg, help, path, loc, relPath, relMsg, relTriples, relCount: relCount, &out
        )
        let _w: bool = DriverFS.writeAll(1, out, byteCount: n)
        out.deallocate()
    }

    /// Prints a CWE-209 CT-safe `expect` failure line (redacts values inside `effects constant_time` or `Secret` scopes).
    pub static fun printExpectFailureSafe(inCtScope: bool, isSecret: bool, lhs: i64, rhs: i64) {
        var buf = Span<u8>(stack: 128)
        let n: usize = DiagFmt.formatExpectFailure(inCtScope: inCtScope, isSecret: isSecret, lhs: lhs, rhs: rhs, &buf)
        let _w: bool = DriverFS.writeAll(1, buf, byteCount: n)
        DriverFS.printStr("\n")
    }
}
