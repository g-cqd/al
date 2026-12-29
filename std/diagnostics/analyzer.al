/// `al` static-analysis CLI bridge (`std/diagnostics/analyzer.al`) unifying `al dead`, `al clones`,
/// `al dead-stores`, and `al lint` into structured SARIF 2.1.0 / text reports via [[SarifRenderer]].
///
/// ```al
/// var strBuf = Span<u8>(stack: 256)
/// var strPos: Span<usize> = [0]
/// var meta = Span<u32>(stack: 20)
/// var cnt: Span<usize> = [0]
/// let ok: bool = AnalyzerReport.pushFinding(severity: FindingSeverity.warning(), line: 10, col: 1, suppressed: false, "dead_store".utf8, "a.al".utf8, "unused".utf8, &strBuf, &strPos, &meta, &cnt)
/// ok && AnalyzerReport.countActive(meta, count: cnt[0], minSeverity: FindingSeverity.warning()) == 1
/// ```
proven mod al.std.diagnostics.analyzer

use al.std.core.protocols
use al.std.diagnostics.sarif
use al.std.text.string
use al.std.text.text_stream

/// Aggregated finding summary returned by `AnalyzerReport.summarize` (`no_alloc`, `TextOutputStreamable`).
pub struct AnalyzerSummary: Equatable, TextOutputStreamable, Sendable {
    /// Total findings recorded (active + suppressed).
    pub let total: usize
    /// Active (non-suppressed) error findings.
    pub let activeErrors: usize
    /// Active (non-suppressed) warning findings (strictly below error severity).
    pub let activeWarnings: usize
    /// Suppressed findings excluded from active counts.
    pub let suppressed: usize

    /// `TextOutputStreamable`: streams `"AnalyzerSummary(total=<t>, errors=<e>, warnings=<w>, suppressed=<s>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"AnalyzerSummary(total=")
            && TextStreamFmt.writeU64(to: &out, self.total as u64)
            && TextStreamFmt.writeText(to: &out, b", errors=")
            && TextStreamFmt.writeU64(to: &out, self.activeErrors as u64)
            && TextStreamFmt.writeText(to: &out, b", warnings=")
            && TextStreamFmt.writeU64(to: &out, self.activeWarnings as u64)
            && TextStreamFmt.writeText(to: &out, b", suppressed=")
            && TextStreamFmt.writeU64(to: &out, self.suppressed as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this analyzer summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// Unified finding accumulator & SARIF/text report exporter for `al` static analyzers.
pub struct AnalyzerReport: Sendable {
    /// Appends one finding string slice (`rule`, `file`, `msg`) into `strBuf` and its 10-word metadata
    /// record into `meta[count[0] * 10 ..]`. Returns `false` on buffer overflow.
    pub static fun pushFinding(
        severity: u32,
        line: u32,
        col: u32,
        suppressed: bool,
        _ rule: Span<u8>,
        _ file: Span<u8>,
        _ msg: Span<u8>,
        strBuf: inout Span<u8>,
        strPos: inout Span<usize>,
        meta: inout Span<u32>,
        count: inout Span<usize>
    ) -> bool {
        let idx: usize = count[0]
        let needed: usize = rule.count +% file.count +% msg.count
        if idx *% 10 +% 10 > meta.count || strPos[0] +% needed > strBuf.count {
            return false
        }
        let rOff: usize = strPos[0]
        for i in 0..rule.count {
            strBuf[rOff +% i] = rule[i]
        }
        let fOff: usize = rOff +% rule.count
        for i in 0..file.count {
            strBuf[fOff +% i] = file[i]
        }
        let mOff: usize = fOff +% file.count
        for i in 0..msg.count {
            strBuf[mOff +% i] = msg[i]
        }
        strPos[0] = mOff +% msg.count
        let o: usize = idx *% 10
        meta[o] = severity
        meta[o +% 1] = line
        meta[o +% 2] = col
        meta[o +% 3] = rOff as u32
        meta[o +% 4] = rule.count as u32
        meta[o +% 5] = fOff as u32
        meta[o +% 6] = file.count as u32
        meta[o +% 7] = mOff as u32
        meta[o +% 8] = msg.count as u32
        meta[o +% 9] = suppressed ? 1 : 0
        count[0] = idx +% 1
        true
    }

    /// Counts active (non-suppressed) findings with severity `>= minSeverity`.
    pub static fun countActive(_ meta: Span<u32>, count: usize, minSeverity: u32) -> usize {
        var total: usize = 0
        for i in 0..count {
            let o: usize = i *% 10
            if o +% 9 < meta.count && meta[o +% 9] == 0 && meta[o] >= minSeverity {
                total = total +% 1
            }
        }
        total
    }

    /// Renders the accumulated findings either as SARIF 2.1.0 (`asSarif == true`) or plain text (`asSarif == false`).
    pub static fun render(
        _ toolName: Span<u8>,
        asSarif: bool,
        _ strBuf: Span<u8>,
        _ meta: Span<u32>,
        count: usize,
        out: inout Span<u8>
    ) -> usize {
        asSarif
        ? SarifRenderer.renderSarif(toolName, strBuf, meta, count: count, &out)
        : SarifRenderer.renderText(strBuf, meta, count: count, &out)
    }

    /// Summarizes active errors, active warnings, and suppressed findings across `meta[0..count * 10)`.
    pub static fun summarize(_ meta: Span<u32>, count: usize) -> AnalyzerSummary {
        var errs: usize = 0
        var warns: usize = 0
        var supp: usize = 0
        for i in 0..count {
            let o: usize = i *% 10
            if o +% 9 >= meta.count { break }
            if meta[o +% 9] != 0 { supp +%= 1 }
            else if meta[o] >= FindingSeverity.error() { errs +%= 1 }
            else if meta[o] >= FindingSeverity.warning() { warns +%= 1 }
        }
        AnalyzerSummary(total: count, activeErrors: errs, activeWarnings: warns, suppressed: supp)
    }
}

suite "std.diagnostics.analyzer — Unified al Analyzer Report & SARIF Export" {
    test "accumulates dead-code & dead-store findings, filters suppressions, and exports SARIF 2.1.0" {
        var strBuf = Span<u8>(stack: 512)
        var strPos: Span<usize> = [0]
        var meta = Span<u32>(stack: 40)
        var cnt: Span<usize> = [0]
        let ok1: bool = AnalyzerReport.pushFinding(
            severity: FindingSeverity.warning(), line: 14, col: 5, suppressed: false,
            "dead_store".utf8, "app.al".utf8, "unused write to x".utf8,
            &strBuf, &strPos, &meta, &cnt
        )
        let ok2: bool = AnalyzerReport.pushFinding(
            severity: FindingSeverity.error(), line: 42, col: 1, suppressed: true,
            "clone_pair".utf8, "app.al".utf8, "duplicate block".utf8,
            &strBuf, &strPos, &meta, &cnt
        )
        let activeWarn: usize = AnalyzerReport.countActive(meta, count: cnt[0], minSeverity: FindingSeverity.warning())
        let activeErr: usize = AnalyzerReport.countActive(meta, count: cnt[0], minSeverity: FindingSeverity.error())
        var out = Span<u8>(stack: 1024)
        let sLen: usize = AnalyzerReport.render("al-analyze".utf8, asSarif: true, strBuf, meta, count: cnt[0], &out)
        expect(ok1)
        expect(ok2)
        expect(cnt[0] == 2)
        expect(activeWarn == 1)
        expect(activeErr == 0)
        expect(sLen > 200)
        expect(out[0] == '{')
    }
}
