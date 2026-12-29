/// Unified Structured Diagnostic IR (`DiagBag`, BSOTA-27 `t804`/`t817`, `proven mod`).
///
/// Compact fixed-stride, zero-allocation (`no_alloc`, `no_recursion`, C11-seed-safe) diagnostic
/// collector powering Terminal Human, strict NDJSON, SARIF 2.1.0, and LSP (`publishDiagnostics` / `codeAction`).
///
/// Layout (`meta[0..4)` = `[count, textUsed, fileCount, overflowed]`; `records` = `20` `u32`/entry):
/// `[0]=sev`, `[1]=codeNum` (`+1000` => `W`, else `E`), `[2]=fileId`, `[3]=line`, `[4]=col`, `[5]=len`,
/// `[6..7]=msg`, `[8..9]=help`, `[10..15]=related(fid,ln,col,len,msg)`, `[16..17]=witness`,
/// `[18]=fixLoc(line<<16|col<<8|len)`, `[19]=fixText(off<<16|len)`.
proven mod compiler.lint.diag_bag

/// Pure verified `DiagBag` collector and unified Human / NDJSON / SARIF 2.1.0 / LSP renderers.
pub struct DiagBag {
    /// Fixed record stride (`20` `u32` words per diagnostic).
    pub static var recordStride: usize { 20 }
    /// Severity codes: error (`0`), warning (`1`), note (`2`); warning code offset (`1000`).
    pub static var sevError: u32 { 0 }
    pub static var sevWarning: u32 { 1 }
    pub static var sevNote: u32 { 2 }
    pub static var warnCodeBase: u32 { 1000 }

    /// Resets `meta[0..4)` to an empty bag (`0` diagnostics, `0` bytes used).
    pub static fun reset(meta: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires meta.count >= 4 } {
        for k in 0..4 { meta[k] = 0 }
    }
    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if pos[0] < out.count { out[pos[0]] = b
            pos[0] = pos[0] +% 1 }
    }
    private static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && s.count <= 65_536 } {
        var i: usize = 0
        while i < s.count invariant i <= s.count limit s.count - i { DiagBag.pushByte(s[i], &out, &pos)
            i += 1 }
    }
    private static fun pushSlice(_ s: Span<u8>, off: usize, len: usize, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && off <= s.count && len <= s.count && off + len <= s.count && len <= 65_536 } {
        var i: usize = 0
        while i < len invariant i <= len limit len - i { DiagBag.pushByte(s[off +% i], &out, &pos)
            i += 1 }
    }
    private static fun pushU32(_ v: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if v == 0 { DiagBag.pushByte(48, &out, &pos)
            return }
        var tmp = Span<u8>(stack: 24)
        var cnt: usize = 0
        var n: u32 = v
        for _step in 0..10 {
            if n == 0 { break }
            if cnt < 24 { tmp[cnt] = 48 +% ((n % 10) as u8)
                cnt +%= 1 }
            n = n / 10
        }
        var k: usize = cnt
        for _step in 0..10 {
            if k == 0 { break }
            k -%= 1
            if k < 24 { DiagBag.pushByte(tmp[k], &out, &pos) }
        }
    }
    private static fun pushCode(_ codeNum: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let isWarn: bool = codeNum >= DiagBag.warnCodeBase
        let num: u32 = isWarn ? (codeNum -% DiagBag.warnCodeBase) : codeNum
        let c: u32 = num <= 9999 ? num : 9999
        DiagBag.pushByte(isWarn ? 87 : 69, &out, &pos)
        DiagBag.pushByte(48 +% (((c / 1000) % 10) as u8), &out, &pos)
        DiagBag.pushByte(48 +% (((c / 100) % 10) as u8), &out, &pos)
        DiagBag.pushByte(48 +% (((c / 10) % 10) as u8), &out, &pos)
        DiagBag.pushByte(48 +% ((c % 10) as u8), &out, &pos)
    }
    private static fun pushJsonEscaped(_ s: Span<u8>, off: usize, len: usize, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && off <= s.count && len <= s.count && off + len <= s.count && len <= 65_536 } {
        var i: usize = 0
        while i < len invariant i <= len limit len - i {
            let b: u8 = s[off +% i]
            if b == 34 { DiagBag.pushBytes(b"\\\"", &out, &pos) }
            else if b == 92 { DiagBag.pushBytes(b"\\\\", &out, &pos) }
            else if b == 10 { DiagBag.pushBytes(b"\\n", &out, &pos) }
            else if b == 13 { DiagBag.pushBytes(b"\\r", &out, &pos) }
            else if b == 9 { DiagBag.pushBytes(b"\\t", &out, &pos) }
            else if b < 32 {
                let hi: u8 = (b >> 4) & 15
                let lo: u8 = b & 15
                DiagBag.pushBytes(b"\\u00", &out, &pos)
                DiagBag.pushByte(hi < 10 ? (48 +% hi) : (87 +% hi), &out, &pos)
                DiagBag.pushByte(lo < 10 ? (48 +% lo) : (87 +% lo), &out, &pos)
            } else { DiagBag.pushByte(b, &out, &pos) }
            i += 1
        }
    }
    private static fun appendArena(_ s: Span<u8>, text: inout Span<u8>, meta: inout Span<u32>, outOffLen: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires meta.count >= 4 && outOffLen.count >= 2 && s.count <= 65_536 } {
        let start = meta[1] as usize
        let avail: usize = start < text.count ? (text.count -% start) : 0
        let copyLen: usize = s.count <= avail ? s.count : avail
        var i: usize = 0
        while i < copyLen invariant i <= copyLen limit copyLen - i { text[start +% i] = s[i]
            i += 1 }
        meta[1] = (start +% copyLen) as u32
        outOffLen[0] = start as u32
        outOffLen[1] = copyLen as u32
    }

    /// Registers a file path in `(fileMeta, text)` and returns its `fileId` (`0`-based).
    pub static fun addFile(_ path: Span<u8>, fileMeta: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires meta.count >= 4 && path.count <= 4096 } {
        let fid = meta[2] as usize
        if fid *% 2 +% 2 > fileMeta.count { return 0 }
        var ol = Span<u32>(stack: 2)
        DiagBag.appendArena(path, &text, &meta, &ol)
        fileMeta[fid *% 2] = ol[0]
        fileMeta[fid *% 2 +% 1] = ol[1]
        meta[2] = (fid +% 1) as u32
        fid as u32
    }

    /// Appends one primary diagnostic record and returns its record index (or `0xFFFF_FFFF` if full).
    pub static fun push(
        severity: u32, codeNum: u32, fileId: u32, line: u32, col: u32, spanLen: u32,
        _ msg: Span<u8>, _ help: Span<u8>, records: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires meta.count >= 4 && msg.count <= 4096 && help.count <= 4096 } {
        let idx = meta[0] as usize
        let base: usize = idx *% DiagBag.recordStride
        if base +% DiagBag.recordStride > records.count { meta[3] = 1
            return 0xFFFF_FFFF }
        for k in 0..20 { records[base +% k] = 0 }
        var ol = Span<u32>(stack: 2)
        DiagBag.appendArena(msg, &text, &meta, &ol)
        records[base] = severity
        records[base +% 1] = codeNum
        records[base +% 2] = fileId
        records[base +% 3] = line > 0 ? line : 1
        records[base +% 4] = col > 0 ? col : 1
        records[base +% 5] = spanLen > 0 ? spanLen : 1
        records[base +% 6] = ol[0]
        records[base +% 7] = ol[1]
        if help.count > 0 { DiagBag.appendArena(help, &text, &meta, &ol)
            records[base +% 8] = ol[0]
            records[base +% 9] = ol[1] }
        meta[0] = (idx +% 1) as u32
        idx as u32
    }

    /// Attaches a secondary related span (`relFileId:relLine:relCol` + `relMsg`) to record `recIdx`.
    pub static fun attachRelated(recIdx: u32, relFileId: u32, relLine: u32, relCol: u32, relLen: u32, _ relMsg: Span<u8>, records: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires meta.count >= 4 && relMsg.count <= 4096 } {
        let base: usize = (recIdx as usize) *% DiagBag.recordStride
        if recIdx >= meta[0] || base +% DiagBag.recordStride > records.count { return }
        var ol = Span<u32>(stack: 2)
        DiagBag.appendArena(relMsg, &text, &meta, &ol)
        records[base +% 10] = relFileId
        records[base +% 11] = relLine > 0 ? relLine : 1
        records[base +% 12] = relCol > 0 ? relCol : 1
        records[base +% 13] = relLen > 0 ? relLen : 1
        records[base +% 14] = ol[0]
        records[base +% 15] = ol[1]
    }
    /// Attaches a verifier counterexample `witness` string to record `recIdx`.
    pub static fun attachWitness(recIdx: u32, _ witness: Span<u8>, records: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires meta.count >= 4 && witness.count <= 4096 } {
        let base: usize = (recIdx as usize) *% DiagBag.recordStride
        if recIdx >= meta[0] || base +% DiagBag.recordStride > records.count { return }
        var ol = Span<u32>(stack: 2)
        DiagBag.appendArena(witness, &text, &meta, &ol)
        records[base +% 16] = ol[0]
        records[base +% 17] = ol[1]
    }
    /// Attaches a `MachineApplicable` fix-it replacement (`fixLine:fixCol`, `fixLen`, `fixText`) to record `recIdx`.
    pub static fun attachFix(recIdx: u32, fixLine: u32, fixCol: u32, fixLen: u32, _ fixText: Span<u8>, records: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires meta.count >= 4 && fixText.count <= 4096 } {
        let base: usize = (recIdx as usize) *% DiagBag.recordStride
        if recIdx >= meta[0] || base +% DiagBag.recordStride > records.count { return }
        var ol = Span<u32>(stack: 2)
        DiagBag.appendArena(fixText, &text, &meta, &ol)
        let ln: u32 = fixLine <= 65_535 ? fixLine : 65_535
        let cl: u32 = fixCol <= 255 ? fixCol : 255
        let fl: u32 = fixLen <= 255 ? fixLen : 255
        records[base +% 18] = (ln << 16) | (cl << 8) | fl
        records[base +% 19] = ((ol[0] & 0xFFFF) << 16) | (ol[1] & 0xFFFF)
    }

    private static fun sevName(_ sev: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } { sev == DiagBag.sevError ? b"error" : (sev == DiagBag.sevWarning ? b"warning" : b"note") }
    private static fun pushTextSpan(offU: u32, lenU: u32, _ text: Span<u8>, jsonEsc: bool, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let off = offU as usize
        let len = lenU as usize
        if len == 0 || off > text.count || len > text.count || off +% len > text.count || len > 65_536 { return }
        if jsonEsc { DiagBag.pushJsonEscaped(text, off: off, len: len, &out, &pos) }
        else { DiagBag.pushSlice(text, off: off, len: len, &out, &pos) }
    }
    private static fun pushFilePath(fileId: u32, _ fileMeta: Span<u32>, _ text: Span<u8>, jsonEsc: bool, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let fBase: usize = (fileId as usize) *% 2
        if fBase +% 2 > fileMeta.count || fileMeta[fBase +% 1] == 0 { DiagBag.pushBytes(b"<input>", &out, &pos)
            return }
        DiagBag.pushTextSpan(fileMeta[fBase], fileMeta[fBase +% 1], text, jsonEsc: jsonEsc, &out, &pos)
    }
    private static fun pushTaggedLine(_ pfx: Span<u8>, offU: u32, lenU: u32, _ text: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && pfx.count <= 64 } {
        if lenU == 0 { return }
        DiagBag.pushBytes(pfx, &out, &pos)
        DiagBag.pushTextSpan(offU, lenU, text, jsonEsc: false, &out, &pos)
        DiagBag.pushByte(10, &out, &pos)
    }
    private static fun pushJsonField(_ key: Span<u8>, offU: u32, lenU: u32, _ text: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && key.count <= 64 } {
        if lenU == 0 { return }
        DiagBag.pushBytes(key, &out, &pos)
        DiagBag.pushTextSpan(offU, lenU, text, jsonEsc: true, &out, &pos)
        DiagBag.pushByte(34, &out, &pos)
    }
    private static fun findLineStart(_ src: Span<u8>, targetLine: u32) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 262_144 } {
        var cur: u32 = 1
        var i: usize = 0
        while i < src.count invariant i <= src.count limit src.count - i {
            if cur == targetLine { return i }
            if src[i] == 10 { cur +%= 1 }
            i += 1
        }
        src.count +% 1
    }
    private static fun findLineEnd(_ src: Span<u8>, from lo: usize) -> usize
    spec { effects no_alloc, no_recursion; requires lo <= src.count && src.count <= 262_144 } {
        var hi: usize = lo
        while hi < src.count && src[hi] != 10 invariant hi <= src.count && lo <= hi limit src.count - hi { hi += 1 }
        (hi > lo && src[hi -% 1] == 13) ? (hi -% 1) : hi
    }
    private static fun renderOneHumanSnippet(_ src: Span<u8>, line: u32, col: u32, spanLen: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && src.count <= 262_144 } {
        if src.count == 0 || line == 0 { return }
        let lo: usize = DiagBag.findLineStart(src, targetLine: line)
        if lo > src.count { return }
        let hi: usize = DiagBag.findLineEnd(src, from: lo)
        DiagBag.pushBytes(b"  |\n", &out, &pos)
        DiagBag.pushU32(line, &out, &pos)
        DiagBag.pushBytes(b" | ", &out, &pos)
        if hi >= lo && hi -% lo <= 65_536 { DiagBag.pushSlice(src, off: lo, len: hi -% lo, &out, &pos) }
        DiagBag.pushBytes(b"\n  | ", &out, &pos)
        let pad: usize = col > 1 ? ((col -% 1) <= 512 ? ((col -% 1) as usize) : 512) : 0
        for _p in 0..pad { DiagBag.pushByte(32, &out, &pos) }
        let carets: usize = spanLen > 0 ? (spanLen <= 256 ? (spanLen as usize) : 256) : 1
        for _c in 0..carets { DiagBag.pushByte(94, &out, &pos) }
        DiagBag.pushByte(10, &out, &pos)
    }
    private static fun renderOneHumanExtras(base: usize, _ records: Span<u32>, _ fileMeta: Span<u32>, _ text: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && base + 20 <= records.count } {
        if records[base +% 11] > 0 {
            DiagBag.pushBytes(b"  = note: ", &out, &pos)
            DiagBag.pushFilePath(fileId: records[base +% 10], fileMeta, text, jsonEsc: false, &out, &pos)
            DiagBag.pushByte(58, &out, &pos)
            DiagBag.pushU32(records[base +% 11], &out, &pos)
            DiagBag.pushByte(58, &out, &pos)
            DiagBag.pushU32(records[base +% 12], &out, &pos)
            DiagBag.pushTaggedLine(b": ", records[base +% 14], records[base +% 15], text, &out, &pos)
        }
        DiagBag.pushTaggedLine(b"  = witness: ", records[base +% 16], records[base +% 17], text, &out, &pos)
        DiagBag.pushTaggedLine(b"  = help: ", records[base +% 8], records[base +% 9], text, &out, &pos)
        if records[base +% 18] != 0 {
            DiagBag.pushTaggedLine(b"  = fix: ", records[base +% 19] >> 16, records[base +% 19] & 0xFFFF, text, &out, &pos)
        }
    }

    /// Renders every diagnostic in the bag as human-readable Elm/Rust-style terminal output.
    pub static fun renderHuman(_ records: Span<u32>, _ fileMeta: Span<u32>, _ text: Span<u8>, _ meta: Span<u32>, _ primarySrc: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires meta.count >= 4 && primarySrc.count <= 262_144 } {
        var pos = Span<usize>(stack: 1)
        let lim: usize = (meta[0] as usize) <= 512 ? (meta[0] as usize) : 512
        for i in 0..lim {
            let base: usize = i *% DiagBag.recordStride
            if base +% DiagBag.recordStride > records.count { break }
            DiagBag.pushBytes(DiagBag.sevName(records[base]), &out, &pos)
            DiagBag.pushByte(91, &out, &pos)
            DiagBag.pushCode(records[base +% 1], &out, &pos)
            DiagBag.pushTaggedLine(b"]: ", records[base +% 6], records[base +% 7], text, &out, &pos)
            DiagBag.pushBytes(b" --> ", &out, &pos)
            DiagBag.pushFilePath(fileId: records[base +% 2], fileMeta, text, jsonEsc: false, &out, &pos)
            DiagBag.pushByte(58, &out, &pos)
            DiagBag.pushU32(records[base +% 3], &out, &pos)
            DiagBag.pushByte(58, &out, &pos)
            DiagBag.pushU32(records[base +% 4], &out, &pos)
            DiagBag.pushByte(10, &out, &pos)
            if primarySrc.count > 0 && records[base +% 2] == 0 {
                DiagBag.renderOneHumanSnippet(primarySrc, line: records[base +% 3], col: records[base +% 4], spanLen: records[base +% 5], &out, &pos)
            }
            DiagBag.renderOneHumanExtras(base: base, records, fileMeta, text, &out, &pos)
        }
        pos[0]
    }
    private static fun renderOneNdjsonExtras(base: usize, _ records: Span<u32>, _ fileMeta: Span<u32>, _ text: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && base + 20 <= records.count } {
        DiagBag.pushJsonField(b",\"help\":\"", records[base +% 8], records[base +% 9], text, &out, &pos)
        DiagBag.pushJsonField(b",\"witness\":\"", records[base +% 16], records[base +% 17], text, &out, &pos)
        if records[base +% 11] > 0 {
            DiagBag.pushBytes(b",\"related\":[{\"file\":\"", &out, &pos)
            DiagBag.pushFilePath(fileId: records[base +% 10], fileMeta, text, jsonEsc: true, &out, &pos)
            DiagBag.pushBytes(b"\",\"line\":", &out, &pos)
            DiagBag.pushU32(records[base +% 11], &out, &pos)
            DiagBag.pushBytes(b",\"column\":", &out, &pos)
            DiagBag.pushU32(records[base +% 12], &out, &pos)
            DiagBag.pushBytes(b",\"length\":", &out, &pos)
            DiagBag.pushU32(records[base +% 13], &out, &pos)
            DiagBag.pushJsonField(b",\"message\":\"", records[base +% 14], records[base +% 15], text, &out, &pos)
            DiagBag.pushBytes(b"}]", &out, &pos)
        }
        if records[base +% 18] != 0 {
            let pk: u32 = records[base +% 18]
            DiagBag.pushBytes(b",\"fix\":{\"applicability\":\"MachineApplicable\",\"line\":", &out, &pos)
            DiagBag.pushU32(pk >> 16, &out, &pos)
            DiagBag.pushBytes(b",\"column\":", &out, &pos)
            DiagBag.pushU32((pk >> 8) & 0xFF, &out, &pos)
            DiagBag.pushBytes(b",\"length\":", &out, &pos)
            DiagBag.pushU32(pk & 0xFF, &out, &pos)
            DiagBag.pushJsonField(b",\"replacement\":\"", records[base +% 19] >> 16, records[base +% 19] & 0xFFFF, text, &out, &pos)
            DiagBag.pushByte(125, &out, &pos)
        }
    }

    /// Renders every diagnostic as strict newline-delimited JSON (one JSON object per line, zero stray text).
    pub static fun renderNdjson(_ records: Span<u32>, _ fileMeta: Span<u32>, _ text: Span<u8>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires meta.count >= 4 } {
        var pos = Span<usize>(stack: 1)
        let lim: usize = (meta[0] as usize) <= 512 ? (meta[0] as usize) : 512
        for i in 0..lim {
            let base: usize = i *% DiagBag.recordStride
            if base +% DiagBag.recordStride > records.count { break }
            DiagBag.pushBytes(b"{\"level\":\"", &out, &pos)
            DiagBag.pushBytes(DiagBag.sevName(records[base]), &out, &pos)
            DiagBag.pushBytes(b"\",\"code\":\"", &out, &pos)
            DiagBag.pushCode(records[base +% 1], &out, &pos)
            DiagBag.pushBytes(b"\",\"file\":\"", &out, &pos)
            DiagBag.pushFilePath(fileId: records[base +% 2], fileMeta, text, jsonEsc: true, &out, &pos)
            DiagBag.pushBytes(b"\",\"line\":", &out, &pos)
            DiagBag.pushU32(records[base +% 3], &out, &pos)
            DiagBag.pushBytes(b",\"column\":", &out, &pos)
            DiagBag.pushU32(records[base +% 4], &out, &pos)
            DiagBag.pushBytes(b",\"length\":", &out, &pos)
            DiagBag.pushU32(records[base +% 5], &out, &pos)
            DiagBag.pushJsonField(b",\"message\":\"", records[base +% 6], records[base +% 7], text, &out, &pos)
            DiagBag.renderOneNdjsonExtras(base: base, records, fileMeta, text, &out, &pos)
            DiagBag.pushBytes(b"}\n", &out, &pos)
        }
        pos[0]
    }
    private static fun pushSarifLoc(fileId: u32, ln: u32, col: u32, endCol: u32, _ fileMeta: Span<u32>, _ text: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        DiagBag.pushBytes(b"\"physicalLocation\":{\"artifactLocation\":{\"uri\":\"", &out, &pos)
        DiagBag.pushFilePath(fileId: fileId, fileMeta, text, jsonEsc: true, &out, &pos)
        DiagBag.pushBytes(b"\"},\"region\":{\"startLine\":", &out, &pos)
        DiagBag.pushU32(ln, &out, &pos)
        DiagBag.pushBytes(b",\"startColumn\":", &out, &pos)
        DiagBag.pushU32(col, &out, &pos)
        if endCol > 0 { DiagBag.pushBytes(b",\"endColumn\":", &out, &pos)
            DiagBag.pushU32(endCol, &out, &pos) }
        DiagBag.pushBytes(b"}}", &out, &pos)
    }
    private static fun pushMsgWithWitness(base: usize, _ records: Span<u32>, _ text: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && base + 20 <= records.count } {
        DiagBag.pushTextSpan(records[base +% 6], records[base +% 7], text, jsonEsc: true, &out, &pos)
        if records[base +% 17] > 0 {
            DiagBag.pushBytes(b" (witness: ", &out, &pos)
            DiagBag.pushTextSpan(records[base +% 16], records[base +% 17], text, jsonEsc: true, &out, &pos)
            DiagBag.pushByte(41, &out, &pos)
        }
    }
    private static fun renderOneSarif(base: usize, addComma: bool, _ records: Span<u32>, _ fileMeta: Span<u32>, _ text: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && base + 20 <= records.count } {
        if addComma { DiagBag.pushByte(44, &out, &pos) }
        DiagBag.pushBytes(b"{\"ruleId\":\"", &out, &pos)
        DiagBag.pushCode(records[base +% 1], &out, &pos)
        DiagBag.pushBytes(b"\",\"level\":\"", &out, &pos)
        DiagBag.pushBytes(DiagBag.sevName(records[base]), &out, &pos)
        DiagBag.pushBytes(b"\",\"message\":{\"text\":\"", &out, &pos)
        DiagBag.pushMsgWithWitness(base: base, records, text, &out, &pos)
        DiagBag.pushBytes(b"\"},\"locations\":[{", &out, &pos)
        DiagBag.pushSarifLoc(fileId: records[base +% 2], ln: records[base +% 3], col: records[base +% 4], endCol: records[base +% 4] +% records[base +% 5], fileMeta, text, &out, &pos)
        DiagBag.pushBytes(b"}]", &out, &pos)
        if records[base +% 11] > 0 {
            DiagBag.pushBytes(b",\"relatedLocations\":[{\"id\":1,", &out, &pos)
            DiagBag.pushSarifLoc(fileId: records[base +% 10], ln: records[base +% 11], col: records[base +% 12], endCol: 0, fileMeta, text, &out, &pos)
            DiagBag.pushBytes(b",\"message\":{\"text\":\"", &out, &pos)
            DiagBag.pushTextSpan(records[base +% 14], records[base +% 15], text, jsonEsc: true, &out, &pos)
            DiagBag.pushBytes(b"\"}}]", &out, &pos)
        }
        DiagBag.pushByte(125, &out, &pos)
    }

    /// Renders the entire bag as a standards-compliant SARIF 2.1.0 JSON document.
    pub static fun renderSarif(_ records: Span<u32>, _ fileMeta: Span<u32>, _ text: Span<u8>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires meta.count >= 4 } {
        var pos = Span<usize>(stack: 1)
        DiagBag.pushBytes(b"{\"version\":\"2.1.0\",\"runs\":[{\"tool\":{\"driver\":{\"name\":\"al\"}},\"results\":[", &out, &pos)
        let lim: usize = (meta[0] as usize) <= 512 ? (meta[0] as usize) : 512
        for i in 0..lim {
            let base: usize = i *% DiagBag.recordStride
            if base +% DiagBag.recordStride > records.count { break }
            DiagBag.renderOneSarif(base: base, addComma: i > 0, records, fileMeta, text, &out, &pos)
        }
        DiagBag.pushBytes(b"]}]}\n", &out, &pos)
        pos[0]
    }
    private static fun pushLspRange(ln1: u32, col1: u32, spanLen: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let ln0: u32 = ln1 > 0 ? (ln1 -% 1) : 0
        let ch0: u32 = col1 > 0 ? (col1 -% 1) : 0
        DiagBag.pushBytes(b"{\"start\":{\"line\":", &out, &pos)
        DiagBag.pushU32(ln0, &out, &pos)
        DiagBag.pushBytes(b",\"character\":", &out, &pos)
        DiagBag.pushU32(ch0, &out, &pos)
        DiagBag.pushBytes(b"},\"end\":{\"line\":", &out, &pos)
        DiagBag.pushU32(ln0, &out, &pos)
        DiagBag.pushBytes(b",\"character\":", &out, &pos)
        DiagBag.pushU32(ch0 +% (spanLen > 0 ? spanLen : 1), &out, &pos)
        DiagBag.pushBytes(b"}}", &out, &pos)
    }

    /// Renders `DiagBag` as an LSP 3.17 `textDocument/publishDiagnostics` JSON-RPC notification.
    pub static fun renderLspDiagnostics(_ uri: Span<u8>, _ records: Span<u32>, _ text: Span<u8>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires meta.count >= 4 && uri.count <= 4096 } {
        var pos = Span<usize>(stack: 1)
        DiagBag.pushBytes(b"{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/publishDiagnostics\",\"params\":{\"uri\":\"", &out, &pos)
        DiagBag.pushJsonEscaped(uri, off: 0, len: uri.count, &out, &pos)
        DiagBag.pushBytes(b"\",\"diagnostics\":[", &out, &pos)
        let lim: usize = (meta[0] as usize) <= 512 ? (meta[0] as usize) : 512
        for i in 0..lim {
            let base: usize = i *% DiagBag.recordStride
            if base +% DiagBag.recordStride > records.count { break }
            if i > 0 { DiagBag.pushByte(44, &out, &pos) }
            DiagBag.pushBytes(b"{\"range\":", &out, &pos)
            DiagBag.pushLspRange(ln1: records[base +% 3], col1: records[base +% 4], spanLen: records[base +% 5], &out, &pos)
            DiagBag.pushBytes(b",\"severity\":", &out, &pos)
            DiagBag.pushU32(records[base] +% 1, &out, &pos)
            DiagBag.pushBytes(b",\"code\":\"", &out, &pos)
            DiagBag.pushCode(records[base +% 1], &out, &pos)
            DiagBag.pushBytes(b"\",\"source\":\"al lsp\",\"message\":\"", &out, &pos)
            DiagBag.pushMsgWithWitness(base: base, records, text, &out, &pos)
            DiagBag.pushBytes(b"\"}", &out, &pos)
        }
        DiagBag.pushBytes(b"]}}", &out, &pos)
        pos[0]
    }

    /// Renders `MachineApplicable` fixes in `DiagBag` as an LSP 3.17 `textDocument/codeAction` JSON-RPC reply.
    pub static fun renderLspCodeActions(reqId: u32, _ uri: Span<u8>, _ records: Span<u32>, _ text: Span<u8>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires meta.count >= 4 && uri.count <= 4096 } {
        var pos = Span<usize>(stack: 1)
        DiagBag.pushBytes(b"{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        DiagBag.pushU32(reqId, &out, &pos)
        DiagBag.pushBytes(b",\"result\":[", &out, &pos)
        let lim: usize = (meta[0] as usize) <= 512 ? (meta[0] as usize) : 512
        var emitted: usize = 0
        for i in 0..lim {
            let base: usize = i *% DiagBag.recordStride
            if base +% DiagBag.recordStride > records.count { break }
            let pk: u32 = records[base +% 18]
            if pk == 0 { continue }
            if emitted > 0 { DiagBag.pushByte(44, &out, &pos) }
            DiagBag.pushBytes(b"{\"title\":\"al fix [", &out, &pos)
            DiagBag.pushCode(records[base +% 1], &out, &pos)
            DiagBag.pushBytes(b"]\",\"kind\":\"quickfix\",\"isPreferred\":true,\"edit\":{\"changes\":{\"", &out, &pos)
            DiagBag.pushJsonEscaped(uri, off: 0, len: uri.count, &out, &pos)
            DiagBag.pushBytes(b"\":[{\"range\":", &out, &pos)
            DiagBag.pushLspRange(ln1: pk >> 16, col1: (pk >> 8) & 0xFF, spanLen: pk & 0xFF, &out, &pos)
            DiagBag.pushJsonField(b",\"newText\":\"", records[base +% 19] >> 16, records[base +% 19] & 0xFFFF, text, &out, &pos)
            DiagBag.pushBytes(b"}]}}}", &out, &pos)
            emitted +%= 1
        }
        DiagBag.pushBytes(b"]}", &out, &pos)
        pos[0]
    }
}

test "DiagBag stores records and renders human, NDJSON, SARIF 2.1.0, and LSP" {
    var records = Span<u32>(stack: 160)
    var fileMeta = Span<u32>(stack: 16)
    var text = Span<u8>(stack: 1024)
    var meta = Span<u32>(stack: 4)
    DiagBag.reset(&meta)
    let f0: u32 = DiagBag.addFile(b"demo.al", &fileMeta, &text, &meta)
    let r0: u32 = DiagBag.push(severity: DiagBag.sevError, codeNum: 201, fileId: f0, line: 2, col: 5, spanLen: 6, b"postcondition failed", b"add requires", &records, &text, &meta)
    DiagBag.attachWitness(recIdx: r0, b"a = 0 => result = -20", &records, &text, &meta)
    DiagBag.attachFix(recIdx: r0, fixLine: 2, fixCol: 5, fixLen: 6, b"a >= 20", &records, &text, &meta)
    var out = Span<u8>(stack: 2048)
    let nh: usize = DiagBag.renderHuman(records, fileMeta, text, meta, b"mod demo\n    ensures result >= 0\n", &out)
    let nj: usize = DiagBag.renderNdjson(records, fileMeta, text, meta, &out)
    let ns: usize = DiagBag.renderSarif(records, fileMeta, text, meta, &out)
    let nl: usize = DiagBag.renderLspDiagnostics(b"file:///demo.al", records, text, meta, &out)
    let na: usize = DiagBag.renderLspCodeActions(reqId: 7, b"file:///demo.al", records, text, meta, &out)
    expect(r0 == 0 && meta[0] == 1 && nh > 40 && nj > 60 && ns > 90 && nl > 80 && na > 80)
}
