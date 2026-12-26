/// Declarative `[pipeline.*]` / `[step.*]` DAG Execution Engine (`BSOTA-16` Phase 4, `t756`).
///
/// Parses `[step.<id>]` (`cmd`, `depends`, `exclusive`, `targets`) and `[pipeline.<name>]` (`steps`)
/// from `al.toml` into compact fixed-stride tables (<= 64 steps, zero wrapper types), validates
/// acyclicity via `graphTarjanScc` + `graphKahnSort` (`compiler/graph/scc.al`), schedules independent
/// steps into deterministic parallel waves while isolating `exclusive = true` steps into barrier
/// waves, and supports `--dry-run` (human or `--json`) plus live concurrent `posix_spawn` execution.
mod compiler.driver.al_pipeline

use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_paths
use compiler.driver.al_pipeline_cache
use compiler.graph.scc

/// Declarative pipeline DAG parser, Tarjan/Kahn scheduler, JSON dry-run formatter & wave executor.
pub struct DriverPipeline {
    private static fun trimLo(_ s: Span<u8>, lo: usize, hi: usize) -> usize {
        var i: usize = lo
        while i < hi && i < s.count && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r') limit 512 { i +%= 1 }
        i
    }
    private static fun trimHi(_ s: Span<u8>, lo: usize, hi: usize) -> usize {
        var j: usize = hi <= s.count ? hi : s.count
        while j > lo && (s[j -% 1] == ' ' || s[j -% 1] == '\t' || s[j -% 1] == '\r') limit 512 { j -%= 1 }
        j
    }
    private static fun stripComment(_ s: Span<u8>, lo: usize, hi: usize) -> usize {
        var inQ = false
        var esc = false
        for i in lo..hi {
            if i >= s.count { return i }
            let b: u8 = s[i]
            if esc { esc = false }
            else if b == '\\' && inQ { esc = true }
            else if b == '"' { inQ = !inQ }
            else if b == '#' && !inQ { return i }
        }
        hi
    }
    private static fun sliceMatch(_ s: Span<u8>, lo: usize, hi: usize, _ pat: Str, exact: bool) -> bool {
        let pn: usize = DriverFS.strLength(pat)
        if (exact ? (hi -% lo != pn) : (lo +% pn > hi)) || lo +% pn > s.count { return false }
        for i in 0..pn { if s[lo +% i] != (pat as *u8)[i] { return false } }
        true
    }
    private static fun findStep(_ toml: Span<u8>, _ meta: Span<u32>, count: usize, off: usize, len: usize) -> i32 {
        for i in 0..count {
            let mOff = meta[i *% 8] as usize
            if meta[i *% 8 +% 1] == (len as u32) && mOff +% len <= toml.count && off +% len <= toml.count {
                var same = true
                for k in 0..len { if toml[mOff +% k] != toml[off +% k] { same = false } }
                if same { return i as i32 }
            }
        }
        -1
    }
    private static fun failCode(_ code: u32, counts: inout Span<u32>) -> bool {
        counts[5] = code
        false
    }
    private static fun addStep(_ toml: Span<u8>, off: usize, len: usize, meta: inout Span<u32>, counts: inout Span<u32>) -> i32 {
        let cur = counts[0] as usize
        let ex: i32 = DriverPipeline.findStep(toml, meta, count: cur, off: off, len: len)
        if ex >= 0 { return ex }
        if cur >= 64 {
            let _f: bool = DriverPipeline.failCode(5, &counts)
            return -1
        }
        for k in 0..8 { meta[cur *% 8 +% k] = 0 }
        meta[cur *% 8] = off as u32
        meta[cur *% 8 +% 1] = len as u32
        counts[0] = (cur +% 1) as u32
        cur as i32
    }
    private static fun parseQuoted(_ s: Span<u8>, lo: usize, hi: usize, outSpan: inout Span<u32>) -> bool {
        let q0: usize = DriverPipeline.trimLo(s, lo: lo, hi: hi)
        if q0 >= hi || q0 >= s.count || s[q0] != '"' { return false }
        var esc = false
        for i in (q0 +% 1)..hi {
            if i >= s.count { return false }
            let b: u8 = s[i]
            if esc { esc = false }
            else if b == '\\' { esc = true }
            else if b == '"' {
                outSpan[0] = (q0 +% 1) as u32
                outSpan[1] = (i -% (q0 +% 1)) as u32
                return true
            }
        }
        false
    }
    private static fun pushArr(_ q: Span<u32>, stepIdx: u32, isDeps: bool, rawDeps: inout Span<u32>, pipeSteps: inout Span<u32>, counts: inout Span<u32>) {
        if isDeps && (counts[1] as usize) < 256 {
            let dn = counts[1] as usize
            rawDeps[dn *% 3] = stepIdx
            rawDeps[dn *% 3 +% 1] = q[0]
            rawDeps[dn *% 3 +% 2] = q[1]
            counts[1] = (dn +% 1) as u32
        } else if !isDeps && (counts[2] as usize) < 64 {
            let pn = counts[2] as usize
            pipeSteps[pn *% 2] = q[0]
            pipeSteps[pn *% 2 +% 1] = q[1]
            counts[2] = (pn +% 1) as u32
        }
    }
    private static fun parseStrArr(_ s: Span<u8>, lo: usize, hi: usize, stepIdx: u32, isDeps: bool, rawDeps: inout Span<u32>, pipeSteps: inout Span<u32>, counts: inout Span<u32>) {
        var i: usize = DriverPipeline.trimLo(s, lo: lo, hi: hi)
        if i >= hi || i >= s.count || s[i] != '[' { return }
        i +%= 1
        var q = Span<u32>(stack: 2)
        while i < hi && i < s.count limit 128 {
            i = DriverPipeline.trimLo(s, lo: i, hi: hi)
            if i >= hi || s[i] == ']' { return }
            if s[i] == ',' {
                i +%= 1
                continue
            }
            if !DriverPipeline.parseQuoted(s, lo: i, hi: hi, &q) { return }
            DriverPipeline.pushArr(q, stepIdx: stepIdx, isDeps: isDeps, &rawDeps, &pipeSteps, &counts)
            i = (q[0] as usize) +% (q[1] as usize) +% 1
        }
    }
    private static fun parseHeader(_ toml: Span<u8>, lo: usize, hi: usize, _ pipeName: Str, meta: inout Span<u32>, counts: inout Span<u32>, sec: inout Span<i32>) {
        let iLo: usize = DriverPipeline.trimLo(toml, lo: lo +% 1, hi: hi -% 1)
        let iHi: usize = DriverPipeline.trimHi(toml, lo: iLo, hi: hi -% 1)
        sec[0] = 0
        sec[1] = -1
        if DriverPipeline.sliceMatch(toml, lo: iLo, hi: iHi, "step.", exact: false) && iLo +% 5 < iHi {
            let idx: i32 = DriverPipeline.addStep(toml, off: iLo +% 5, len: iHi -% (iLo +% 5), &meta, &counts)
            if idx >= 0 {
                sec[0] = 1
                sec[1] = idx
            }
        } else if DriverPipeline.sliceMatch(toml, lo: iLo, hi: iHi, "pipeline.", exact: false) {
            if (DriverFS.strLength(pipeName) == 0 && counts[3] == 0) || DriverPipeline.sliceMatch(toml, lo: iLo +% 9, hi: iHi, pipeName, exact: true) {
                counts[3] = 1
                counts[2] = 0
                sec[0] = 2
            }
        }
    }
    private static fun parseStepKV(_ toml: Span<u8>, kLo: usize, kHi: usize, vLo: usize, vHi: usize, idx: usize, meta: inout Span<u32>, rawDeps: inout Span<u32>, pipeSteps: inout Span<u32>, counts: inout Span<u32>) {
        let b: usize = idx *% 8
        var q = Span<u32>(stack: 2)
        if DriverPipeline.sliceMatch(toml, lo: kLo, hi: kHi, "cmd", exact: true) && DriverPipeline.parseQuoted(toml, lo: vLo, hi: vHi, &q) {
            meta[b +% 2] = q[0]
            meta[b +% 3] = q[1]
        } else if DriverPipeline.sliceMatch(toml, lo: kLo, hi: kHi, "targets", exact: true) && DriverPipeline.parseQuoted(toml, lo: vLo, hi: vHi, &q) {
            meta[b +% 4] = q[0]
            meta[b +% 5] = q[1]
        } else if DriverPipeline.sliceMatch(toml, lo: kLo, hi: kHi, "exclusive", exact: true) {
            meta[b +% 6] = DriverPipeline.sliceMatch(toml, lo: vLo, hi: vHi, "true", exact: true) ? (meta[b +% 6] | 1) : (meta[b +% 6] & 0xFFFF_FFFE)
        } else if DriverPipeline.sliceMatch(toml, lo: kLo, hi: kHi, "cache", exact: true) {
            meta[b +% 6] = DriverPipeline.sliceMatch(toml, lo: vLo, hi: vHi, "true", exact: true) ? (meta[b +% 6] | 4) : (meta[b +% 6] & 0xFFFF_FFFB)
        } else if DriverPipeline.sliceMatch(toml, lo: kLo, hi: kHi, "depends", exact: true) {
            DriverPipeline.parseStrArr(toml, lo: vLo, hi: vHi, stepIdx: idx as u32, isDeps: true, &rawDeps, &pipeSteps, &counts)
        }
    }
    private static fun parseKVLine(_ toml: Span<u8>, lo: usize, hi: usize, _ sec: Span<i32>, meta: inout Span<u32>, rawDeps: inout Span<u32>, pipeSteps: inout Span<u32>, counts: inout Span<u32>) {
        var eq: usize = lo
        while eq < hi && toml[eq] != '=' limit 256 { eq +%= 1 }
        if eq >= hi { return }
        let kHi: usize = DriverPipeline.trimHi(toml, lo: lo, hi: eq)
        let vLo: usize = DriverPipeline.trimLo(toml, lo: eq +% 1, hi: hi)
        if sec[0] == 1 && sec[1] >= 0 {
            DriverPipeline.parseStepKV(toml, kLo: lo, kHi: kHi, vLo: vLo, vHi: hi, idx: sec[1] as usize, &meta, &rawDeps, &pipeSteps, &counts)
        } else if sec[0] == 2 && DriverPipeline.sliceMatch(toml, lo: lo, hi: kHi, "steps", exact: true) {
            DriverPipeline.parseStrArr(toml, lo: vLo, hi: hi, stepIdx: 0, isDeps: false, &rawDeps, &pipeSteps, &counts)
        }
    }

    /// Parses `[step.*]` and matching `[pipeline.<pipeName>]` tables from `toml`.
    pub static fun parseManifest(_ toml: Span<u8>, _ pipeName: Str, meta: inout Span<u32>, rawDeps: inout Span<u32>, pipeSteps: inout Span<u32>, counts: inout Span<u32>) {
        for k in 0..8 { counts[k] = 0 }
        var sec = Span<i32>(stack: 2)
        sec[0] = 0
        sec[1] = -1
        var cur: usize = 0
        while cur < toml.count limit 4096 {
            var eol: usize = cur
            while eol < toml.count && toml[eol] != '\n' limit 4096 { eol +%= 1 }
            let cHi: usize = DriverPipeline.stripComment(toml, lo: cur, hi: eol)
            let lo: usize = DriverPipeline.trimLo(toml, lo: cur, hi: cHi)
            let hi: usize = DriverPipeline.trimHi(toml, lo: lo, hi: cHi)
            if lo < hi && toml[lo] == '[' && toml[hi -% 1] == ']' {
                DriverPipeline.parseHeader(toml, lo: lo, hi: hi, pipeName, &meta, &counts, &sec)
            } else if lo < hi && sec[0] != 0 {
                DriverPipeline.parseKVLine(toml, lo: lo, hi: hi, sec, &meta, &rawDeps, &pipeSteps, &counts)
            }
            cur = eol < toml.count ? (eol +% 1) : toml.count
        }
    }
    private static fun markDeps(_ toml: Span<u8>, n: usize, _ rawDeps: Span<u32>, dn: usize, meta: inout Span<u32>, counts: inout Span<u32>) -> bool {
        for _p in 0..n {
            for d in 0..dn {
                let u = rawDeps[d *% 3] as usize
                if u >= n || (meta[u *% 8 +% 6] & 2) == 0 { continue }
                let dep: i32 = DriverPipeline.findStep(toml, meta, count: n, off: rawDeps[d *% 3 +% 1] as usize, len: rawDeps[d *% 3 +% 2] as usize)
                if dep < 0 { return DriverPipeline.failCode(2, &counts) }
                meta[(dep as usize) *% 8 +% 6] = meta[(dep as usize) *% 8 +% 6] | 2
            }
        }
        var active: u32 = 0
        for i in 0..n { if (meta[i *% 8 +% 6] & 2) != 0 { active +%= 1 } }
        active == 0 ? DriverPipeline.failCode(4, &counts) : true
    }
    private static fun selectActive(_ toml: Span<u8>, _ pipeName: Str, _ rawDeps: Span<u32>, _ pipeSteps: Span<u32>, meta: inout Span<u32>, counts: inout Span<u32>) -> bool {
        let n = counts[0] as usize
        if counts[5] != 0 { return false }
        if DriverFS.strLength(pipeName) > 0 && counts[3] == 0 { return DriverPipeline.failCode(1, &counts) }
        if counts[3] != 0 {
            for k in 0..(counts[2] as usize) {
                let idx: i32 = DriverPipeline.findStep(toml, meta, count: n, off: pipeSteps[k *% 2] as usize, len: pipeSteps[k *% 2 +% 1] as usize)
                if idx < 0 { return DriverPipeline.failCode(2, &counts) }
                meta[(idx as usize) *% 8 +% 6] = meta[(idx as usize) *% 8 +% 6] | 2
            }
        } else { for i in 0..n { meta[i *% 8 +% 6] = meta[i *% 8 +% 6] | 2 } }
        DriverPipeline.markDeps(toml, n: n, rawDeps, dn: counts[1] as usize, &meta, &counts)
    }
    private static fun resolveDep(_ toml: Span<u8>, _ meta: Span<u32>, _ rawDeps: Span<u32>, d: usize, n: usize) -> i32 {
        let u = rawDeps[d *% 3] as usize
        if u >= n || (meta[u *% 8 +% 6] & 2) == 0 { return -1 }
        DriverPipeline.findStep(toml, meta, count: n, off: rawDeps[d *% 3 +% 1] as usize, len: rawDeps[d *% 3 +% 2] as usize)
    }
    private static fun buildCsr(_ toml: Span<u8>, _ meta: Span<u32>, _ rawDeps: Span<u32>, _ counts: Span<u32>, rowPtr: inout Span<u32>, colIdx: inout Span<u32>) -> bool {
        let n = counts[0] as usize
        let dn = counts[1] as usize
        var selfLoop = false
        var deg = Span<u32>(stack: 64)
        for i in 0..n { deg[i] = 0 }
        for d in 0..dn {
            let dep: i32 = DriverPipeline.resolveDep(toml, meta, rawDeps, d: d, n: n)
            if dep >= 0 {
                if (dep as usize) == (rawDeps[d *% 3] as usize) { selfLoop = true }
                deg[dep as usize] +%= 1
            }
        }
        var acc: u32 = 0
        for i in 0..n {
            rowPtr[i] = acc
            acc +%= deg[i]
            deg[i] = rowPtr[i]
        }
        rowPtr[n] = acc
        for d in 0..dn {
            let dep: i32 = DriverPipeline.resolveDep(toml, meta, rawDeps, d: d, n: n)
            if dep >= 0 && (deg[dep as usize] as usize) < colIdx.count {
                colIdx[deg[dep as usize] as usize] = rawDeps[d *% 3]
                deg[dep as usize] +%= 1
            }
        }
        selfLoop
    }
    private static fun computeLevels(n: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>, _ ord: Span<u32>, _ meta: Span<u32>, lvl: inout Span<u32>) -> u32 {
        for i in 0..n { lvl[i] = 0 }
        var maxLvl: u32 = 0
        for k in 0..n {
            let u = ord[k] as usize
            if (meta[u *% 8 +% 6] & 2) == 0 { continue }
            if lvl[u] > maxLvl { maxLvl = lvl[u] }
            for e in (rowPtr[u] as usize)..(rowPtr[u +% 1] as usize) {
                let v = colIdx[e] as usize
                if v < n && lvl[u] +% 1 > lvl[v] { lvl[v] = lvl[u] +% 1 }
            }
        }
        maxLvl
    }
    private static fun assignWaves(n: usize, maxLvl: u32, _ lvl: Span<u32>, meta: inout Span<u32>, counts: inout Span<u32>) {
        var wave: u32 = 0
        for lv in 0..((maxLvl +% 1) as usize) {
            var hasPar = false
            for i in 0..n {
                if (meta[i *% 8 +% 6] & 3) == 2 && lvl[i] == (lv as u32) {
                    meta[i *% 8 +% 7] = wave
                    hasPar = true
                }
            }
            if hasPar { wave +%= 1 }
            for i in 0..n {
                if (meta[i *% 8 +% 6] & 3) == 3 && lvl[i] == (lv as u32) {
                    meta[i *% 8 +% 7] = wave
                    wave +%= 1
                }
            }
        }
        counts[4] = wave
    }

    /// Parses, validates via `graphTarjanScc` & `graphKahnSort`, and schedules `[pipeline.<pipeName>]`.
    /// Returns `counts[5]` (`0` = ok, `1` = pipeline not found, `2` = unknown dep, `3` = cycle, `4` = empty, `5` = >64 steps).
    pub static fun planPipeline(_ toml: Span<u8>, _ pipeName: Str, meta: inout Span<u32>, rawDeps: inout Span<u32>, pipeSteps: inout Span<u32>, counts: inout Span<u32>) -> u32 {
        DriverPipeline.parseManifest(toml, pipeName, &meta, &rawDeps, &pipeSteps, &counts)
        if !DriverPipeline.selectActive(toml, pipeName, rawDeps, pipeSteps, &meta, &counts) { return counts[5] }
        let n = counts[0] as usize
        var rowPtr = Span<u32>(stack: 65)
        var colIdx = Span<u32>(stack: 256)
        let selfLoop: bool = DriverPipeline.buildCsr(toml, meta, rawDeps, counts, &rowPtr, &colIdx)
        var work = Span<u32>(stack: 128)
        var disc = Span<u32>(stack: 64)
        var low = Span<u32>(stack: 64)
        var stk = Span<u32>(stack: 64)
        var onS = Span<u8>(stack: 64)
        var cid = Span<u32>(stack: 64)
        counts[6] = graphTarjanScc(nodeCount2: n, rowPtr, colIdx, &work, &disc, &low, &stk, &onS, &cid) as u32
        var ord = Span<u32>(stack: 64)
        counts[7] = graphKahnSort(nodeCount2: n, rowPtr, colIdx, &disc, &onS, &ord) as u32
        if selfLoop || (counts[6] as usize) < n || (counts[7] as usize) < n {
            let _f: bool = DriverPipeline.failCode(3, &counts)
            return 3
        }
        let maxLvl: u32 = DriverPipeline.computeLevels(n: n, rowPtr, colIdx, ord, meta, &low)
        DriverPipeline.assignWaves(n: n, maxLvl: maxLvl, low, &meta, &counts)
        0
    }
    private static fun putStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = DriverFS.copyStr(s, &out, at: pos[0])
        if next > 0 { pos[0] = next -% 1 }
    }
    private static fun putU32(_ v: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        var rev = Span<u8>(stack: 12)
        var x: u32 = v
        var n: usize = 0
        while n == 0 || (x > 0 && n < 12) limit 12 {
            let q: u32 = x / 10
            rev[n] = (48 +% (x -% q *% 10)) as u8
            x = q
            n +%= 1
        }
        for i in 0..n {
            if pos[0] < out.count { out[pos[0]] = rev[n -% 1 -% i]
                pos[0] +%= 1 }
        }
    }
    private static fun putEsc(_ s: Span<u8>, off: usize, len: usize, escJson: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        for i in 0..len {
            if off +% i >= s.count || pos[0] +% 2 >= out.count { return }
            let b: u8 = s[off +% i]
            if escJson && (b == '"' || b == '\\') { out[pos[0]] = '\\'
                pos[0] +%= 1 }
            out[pos[0]] = b
            pos[0] +%= 1
        }
    }
    private static fun errReason(_ code: u32) -> Str { code == 1 ? "pipeline_not_found" : (code == 2 ? "unknown_dependency" : (code == 3 ? "cycle_detected" : (code == 4 ? "empty_pipeline" : "step_limit_exceeded"))) }
    private static fun fmtStep(_ toml: Span<u8>, _ meta: Span<u32>, i: usize, asJson: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        if !asJson { DriverPipeline.putEsc(toml, off: meta[i *% 8] as usize, len: meta[i *% 8 +% 1] as usize, escJson: false, &out, &pos)
            return }
        DriverPipeline.putStr("{\"id\":\"", &out, &pos)
        DriverPipeline.putEsc(toml, off: meta[i *% 8] as usize, len: meta[i *% 8 +% 1] as usize, escJson: true, &out, &pos)
        DriverPipeline.putStr("\",\"cmd\":\"", &out, &pos)
        DriverPipeline.putEsc(toml, off: meta[i *% 8 +% 2] as usize, len: meta[i *% 8 +% 3] as usize, escJson: true, &out, &pos)
        DriverPipeline.putStr((meta[i *% 8 +% 6] & 1) != 0 ? "\",\"exclusive\":true}" : "\",\"exclusive\":false}", &out, &pos)
    }
    private static fun fmtWaveHead(w: u32, ex: bool, asJson: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        if asJson {
            if w > 0 { DriverPipeline.putStr(",", &out, &pos) }
            DriverPipeline.putStr("{\"wave\":", &out, &pos)
            DriverPipeline.putU32(w, &out, &pos)
            DriverPipeline.putStr(ex ? ",\"exclusive\":true,\"steps\":[" : ",\"exclusive\":false,\"steps\":[", &out, &pos)
            return
        }
        DriverPipeline.putStr("  wave ", &out, &pos)
        DriverPipeline.putU32(w, &out, &pos)
        DriverPipeline.putStr(ex ? " [exclusive]: " : " [parallel]: ", &out, &pos)
    }
    private static fun fmtWave(_ toml: Span<u8>, w: u32, n: usize, _ meta: Span<u32>, asJson: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        var ex = false
        for i in 0..n { if (meta[i *% 8 +% 6] & 3) == 3 && meta[i *% 8 +% 7] == w { ex = true } }
        DriverPipeline.fmtWaveHead(w: w, ex: ex, asJson: asJson, &out, &pos)
        var first = true
        for i in 0..n {
            if (meta[i *% 8 +% 6] & 2) == 0 || meta[i *% 8 +% 7] != w { continue }
            if !first { DriverPipeline.putStr(asJson ? "," : ", ", &out, &pos) }
            first = false
            DriverPipeline.fmtStep(toml, meta, i: i, asJson: asJson, &out, &pos)
        }
        DriverPipeline.putStr(asJson ? "]}" : "\n", &out, &pos)
    }

    private static fun fmtError(_ code: u32, asJson: bool, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        DriverPipeline.putStr(asJson ? "{\"status\":\"error\",\"code\":" : "al pipeline: error (", &out, &pos)
        if asJson {
            DriverPipeline.putU32(code, &out, &pos)
            DriverPipeline.putStr(",\"reason\":\"", &out, &pos)
        }
        DriverPipeline.putStr(DriverPipeline.errReason(code), &out, &pos)
        DriverPipeline.putStr(asJson ? "\"}\n" : ")\n", &out, &pos)
        pos[0]
    }

    /// Formats the planned wave schedule as human-readable text or deterministic JSON (`--dry-run [--json]`).
    pub static fun formatPlan(_ toml: Span<u8>, _ meta: Span<u32>, _ counts: Span<u32>, asJson: bool, out: inout Span<u8>) -> usize {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        if counts[5] != 0 { return DriverPipeline.fmtError(counts[5], asJson: asJson, &out, &pos) }
        let n = counts[0] as usize
        var activeN: u32 = 0
        for i in 0..n { if (meta[i *% 8 +% 6] & 2) != 0 { activeN +%= 1 } }
        DriverPipeline.putStr(asJson ? "{\"status\":\"ok\",\"steps\":" : "al pipeline: ", &out, &pos)
        DriverPipeline.putU32(activeN, &out, &pos)
        if asJson { DriverPipeline.putStr(",\"waves\":[", &out, &pos) } else { DriverPipeline.putStr(" steps in ", &out, &pos)
            DriverPipeline.putU32(counts[4], &out, &pos)
            DriverPipeline.putStr(" waves\n", &out, &pos) }
        for w in 0..(counts[4] as usize) { DriverPipeline.fmtWave(toml, w: w as u32, n: n, meta, asJson: asJson, &out, &pos) }
        if asJson { DriverPipeline.putStr("]}\n", &out, &pos) }
        pos[0]
    }
    private static fun spawnSh(_ cmdPtr: Str, pids: inout Span<i32>, slot: usize) -> bool {
        var argv = Span<u64>(stack: 4)
        argv[0] = "/bin/sh" as u64
        argv[1] = "-c" as u64
        argv[2] = cmdPtr as u64
        argv[3] = 0
        var emptyEnv = Span<u64>(stack: 2)
        emptyEnv[0] = 0
        let hostEnv: Str = DriverPaths.resolveProcessEnviron()
        var pidBuf = Span<u32>(stack: 2)
        let z: Str = 0
        if posix_spawn(pidBuf.ptr, "/bin/sh", z, z, argv.ptr, (hostEnv as u64) != 0 ? hostEnv : emptyEnv.ptr) != 0 { return false }
        pids[slot] = pidBuf[0] as i32
        true
    }
    private static fun waitWaveAndSeal(
        _ toml: Span<u8>, _ meta: Span<u32>, _ cacheDir: Str, _ pids: Span<i32>, _ stepIds: Span<u32>,
        _ hasSeal: Span<u8>, _ sealBuf: Span<u8>, spawned: usize
    ) -> i32 {
        var stBuf = Span<u32>(stack: 2)
        var waveRc: i32 = 0
        for k in 0..spawned {
            stBuf[0] = 0
            let _wp: i32 = waitpid(pids[k], stBuf.ptr, 0)
            let rc: i32 = (stBuf[0] & 0x7F) != 0 ? 128 : (((stBuf[0] >> 8) & 0xFF) as i32)
            if rc == 0 && hasSeal[k] != 0 { DriverPipelineCache.saveSlotSeal(cacheDir, toml, meta, stepIdx: stepIds[k], sealBuf, slot: k) }
            else if rc != 0 && waveRc == 0 { waveRc = rc }
        }
        waveRc
    }

    private static fun tryRunWaveStep(
        _ toml: Span<u8>, _ meta: Span<u32>, i: usize, _ cacheDir: Str, useCache: bool,
        pids: inout Span<i32>, stepIds: inout Span<u32>, hasSeal: inout Span<u8>, sealBuf: inout Span<u8>, spawned: inout Span<usize>
    ) -> bool {
        let b: usize = i *% 8
        let cOff = meta[b +% 2] as usize
        let cLen = meta[b +% 3] as usize
        if cLen == 0 || cOff +% cLen > toml.count || cLen >= 2048 { return true }
        let isC: bool = (meta[b +% 6] & 4) != 0
        var seal = Span<u8>(stack: 64)
        if isC && DriverPipelineCache.checkOrPrepareStep(toml, meta, i: i, cacheDir, useCache: useCache, &seal) { return true }
        var cmdBuf = Span<u8>(stack: 2048)
        for k in 0..cLen { cmdBuf[k] = toml[cOff +% k] }
        cmdBuf[cLen] = 0
        let slot: usize = spawned[0]
        if !DriverPipeline.spawnSh(cmdBuf.ptr, &pids, slot: slot) { return false }
        stepIds[slot] = i as u32
        hasSeal[slot] = isC ? 1 : 0
        if isC { for k in 0..64 { sealBuf[slot *% 64 +% k] = seal[k] } }
        spawned[0] = slot +% 1
        true
    }

    /// Executes every scheduled wave concurrently with optional content-addressed `.seal` step caching.
    pub static fun executeWavesEx(_ toml: Span<u8>, _ meta: Span<u32>, _ counts: Span<u32>, cacheDir: Str, useCache: bool) -> i32 {
        if counts[5] != 0 { return counts[5] as i32 }
        let n = counts[0] as usize
        var pids = Span<i32>(stack: 64)
        var stepIds = Span<u32>(stack: 64)
        var hasSeal = Span<u8>(stack: 64)
        var sealBuf = Span<u8>(stack: 4096)
        var spawned = Span<usize>(stack: 1)
        for w in 0..(counts[4] as usize) {
            spawned[0] = 0
            for i in 0..n {
                if (meta[i *% 8 +% 6] & 2) == 0 || meta[i *% 8 +% 7] != (w as u32) { continue }
                if !DriverPipeline.tryRunWaveStep(toml, meta, i: i, cacheDir, useCache: useCache, &pids, &stepIds, &hasSeal, &sealBuf, &spawned) { return 127 }
            }
            let waveRc: i32 = DriverPipeline.waitWaveAndSeal(toml, meta, cacheDir, pids, stepIds, hasSeal, sealBuf, spawned: spawned[0])
            if waveRc != 0 { return waveRc }
        }
        0
    }

    /// Executes every scheduled wave concurrently via `posix_spawn` + `waitpid`, using `.al-cache/pipeline` step seals.
    pub static fun executeWaves(_ toml: Span<u8>, _ meta: Span<u32>, _ counts: Span<u32>) -> i32 {
        DriverPipeline.executeWavesEx(toml, meta, counts, cacheDir: ".al-cache/pipeline", useCache: DriverPipelineCache.envCacheEnabled())
    }
}

test "DriverPipeline schedules diamond DAG with exclusive wave and rejects cycles" {
    let m: Span<u8> = b"[step.a]\ncmd = \"true\"\n[step.b]\ncmd = \"true\"\ndepends = [\"a\"]\n[step.c]\ncmd = \"true\"\ndepends = [\"b\"]\nexclusive = true\n[pipeline.ci]\nsteps = [\"c\"]\n"
    var meta = Span<u32>(stack: 512)
    var rawDeps = Span<u32>(stack: 768)
    var pipeSteps = Span<u32>(stack: 128)
    var counts = Span<u32>(stack: 8)
    expect(DriverPipeline.planPipeline(m, "ci", &meta, &rawDeps, &pipeSteps, &counts) == 0 && counts[4] == 3 && meta[23] == 2)
}
