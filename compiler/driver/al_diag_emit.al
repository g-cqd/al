/// `al` Typed LLVM-IR Emit-Rejection Diagnostic Renderer (`mod compiler.driver.al_diag_emit`).
///
/// Extracted alongside `DriverDiag` (`compiler.driver.al_diag`) so both files stay strictly `<= 500` lines.
/// Renders `E0301..E0316` with `file:line:col`, source snippet, underline caret, and actionable `help:` hint
/// whenever `al1_emit_llvm` / `al1_emit_llvm_bin` rejects an unsupported or ill-typed construct.
mod compiler.driver.al_diag_emit

use compiler.driver.al_diag
use compiler.driver.al_fs
use compiler.emit.llvm_emit_err
use compiler.lint.diag_fmt
use compiler.parser.cursor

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
        if fileMeta.count >= 8215 && fileMeta[8212] != 0 {
            outInfo[0] = fileMeta[8212]
            outInfo[1] = fileMeta[8213]
            outInfo[2] = fileMeta[8214]
            return
        }
        outInfo[0] = LlvmEmitErr.unsupportedExpr()
        outInfo[1] = 0xFFFF_FFFF
        outInfo[2] = 0
    }

    /// Emits a rich coded `file:line:col` diagnostic for a typed LLVM-IR emit rejection (`bcur[32..34]` or `fileMeta[8212..8214]`).
    pub static fun emitRejection(_ fileMeta: Span<u32>, _ bcur: Span<u32>) {
        var info = Span<u32>(stack: 4)
        DriverDiagEmit.readRejectionInfo(fileMeta, bcur, &info)
        let code: u32 = info[0]
        let tokIdx: u32 = info[1]
        let fPlus1: u32 = info[2]
        let dcAddr: u64 = (fileMeta[8210] as u64) | ((fileMeta[8211] as u64) << 32)
        if dcAddr == 0 || fPlus1 == 0 {
            DriverDiagEmit.printFallback(code: code)
            return
        }
        let ctx: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(dcAddr as Str, 16) }
        let fIdx = (fPlus1 -% 1) as usize
        if fIdx >= (ctx[0] as usize) {
            DriverDiagEmit.printFallback(code: code)
            return
        }
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 1024) }
        let pathPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[2] as Str, 131_072) }
        let pathOffs: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[3] as Str, 1024) }
        let srcPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[4] as Str, 12_582_912) }
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 2048) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, ctx[12] as usize) }
        let fi = order[fIdx] as usize
        let sOff = srcMeta[fi *% 2] as usize
        let src: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
        let tO = fileMeta[fIdx *% 8] as usize
        let toks: Span<u64> = tokPool[tO..(tO +% (fileMeta[fIdx *% 8 +% 1] as usize))]
        let validT: bool = (tokIdx as usize) < toks.count && tokenKind(toks[tokIdx as usize]) != 0
        let off: u64 = validT ? (tokenOffset(toks[tokIdx as usize]) as u64) : 0
        let len: u64 = validT ? (tokenLength(toks[tokIdx as usize]) as u64) : 1
        DriverDiag.emitCoded(
            diagFlags: fileMeta[8208], level: DiagFmt.sevError(),
            LlvmEmitErr.errorCode(code), LlvmEmitErr.errorMessage(code), LlvmEmitErr.errorHelp(code),
            DriverDiag.pathSliceAt(pathPool, pathOffs, fi: fi), src, spanInfo: (off << 32) | (len & 0xFFFF_FFFF)
        )
    }
}
