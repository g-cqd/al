/// Formally verified Swift-style `Codable`, `Encodable`, `Decodable` & `@derive(Codable)` zero-reflection synthesizer (`proven`).
///
/// Synthesizes zero-allocation, single-pass O(N) codecs for structs conforming to `: Codable`, `: Encodable`,
/// `: Decodable`, or `@derive(Codable)`:
/// - Format-aware zero-bloat generation from module imports (`al.std.encoding.{codable,json,protobuf,toml_codec,yaml_codec}`)
/// - Validates unique `@field(N)` tags (`1..=255`) and enforces the CT-6 secret firewall (rejects `secret`/`Secret` fields)
/// - Supports all scalar widths (`bool`, `i8..i64`, `isize`, `u8..u64`, `usize`, `f32`, `f64`), `Substring`/`Span<u8>`,
///   optional fields (`T?`), nested `Codable` structs, and per-method manual overrides.
proven mod compiler.emit.codable_synth

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.codable_synth_json
use compiler.emit.codable_synth_wire
use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.parser.cursor

/// Zero-reflection Swift-style `Codable` / `Encodable` / `Decodable` synthesizer (`proven`).
pub struct CodableSynth {
    private static fun putTok(_ src: Span<u8>, _ tok: u64, out: inout Span<u8>, pos: inout Span<usize>) {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if off <= src.count && len <= src.count -% off {
            SynthCore.pushSlice(src, lo: off, hi: off +% len, &out, &pos)
        }
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains `: Codable`, `: Encodable`, or `: Decodable`.
    pub static fun containsCodableConformance(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 10 || off > src.count || len > src.count -% off { return false }
        let end: usize = off +% len
        var i: usize = off
        for i +% 8 < end limit 262_144 {
            if src[i] == '/' && src[i +% 1] == '/' {
                i = SynthCore.findByte(src, from: i, hi: end, ch: '\n') +% 1
                continue
            }
            if src[i] == ':' || src[i] == ',' {
                let ts: usize = SynthCore.skipHorizWs(src, pos0: i +% 1, hi: end)
                if SynthCore.matchAt(src, at: ts, hi: end, b"Codable")
                    || SynthCore.matchAt(src, at: ts, hi: end, b"Encodable")
                    || SynthCore.matchAt(src, at: ts, hi: end, b"Decodable")
                {
                    return true
                }
            }
            i +%= 1
        }
        false
    }

    private static fun hasUseLine(_ src: Span<u8>, _ modPath: Span<u8>) -> bool {
        var lineStart: usize = 0
        for lineStart < src.count limit 2048 {
            let le: usize = SynthCore.findByte(src, from: lineStart, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: le)
            if SynthCore.matchAt(src, at: p, hi: le, b"use ") {
                let ms: usize = SynthCore.skipHorizWs(src, pos0: p +% 4, hi: le)
                let me: usize = ms +% modPath.count
                if me <= le && SynthCore.matchAt(src, at: ms, hi: le, modPath) {
                    if me == le || src[me] == ' ' || src[me] == '\t' || src[me] == '\r' { return true }
                }
            }
            lineStart = le < src.count ? (le +% 1) : src.count
        }
        false
    }

    /// Detects active serialization formats from module `use` imports.
    /// Bits: `1=JSON_LEGACY`, `2=JSON_FAST`, `4=PROTO_ENC`, `8=PROTO_DEC`, `16=TOML`, `32=YAML`.
    pub static fun detectFormats(_ src: Span<u8>) -> u32 {
        if CodableSynth.hasUseLine(src, b"al.std.encoding.codable") || CodableSynth.hasUseLine(src, b"al.std.encoding") {
            return 63
        }
        var mask: u32 = 0
        if CodableSynth.hasUseLine(src, b"al.std.encoding.json") { mask |= 3 }
        if CodableSynth.hasUseLine(src, b"al.std.encoding.json.codec") { mask |= 1 }
        if CodableSynth.hasUseLine(src, b"al.std.encoding.json.codable") { mask |= 2 }
        if CodableSynth.hasUseLine(src, b"al.std.encoding.protobuf") { mask |= 12 }
        if CodableSynth.hasUseLine(src, b"al.std.encoding.protobuf.codec") { mask |= 4 }
        if CodableSynth.hasUseLine(src, b"al.std.encoding.protobuf.codable") { mask |= 12 }
        if CodableSynth.hasUseLine(src, b"al.std.encoding.toml_codec") { mask |= 16 }
        if CodableSynth.hasUseLine(src, b"al.std.encoding.yaml_codec") { mask |= 32 }
        mask == 0 ? 5 : mask
    }

    private static fun intFieldKind(_ src: Span<u8>, _ tk: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tk, b"i64") { return 2 }
        if AstArena.tokenMatches(src, tk, b"i32") { return 3 }
        if AstArena.tokenMatches(src, tk, b"i16") { return 4 }
        if AstArena.tokenMatches(src, tk, b"i8") { return 5 }
        if AstArena.tokenMatches(src, tk, b"u64") { return 6 }
        if AstArena.tokenMatches(src, tk, b"u32") { return 7 }
        if AstArena.tokenMatches(src, tk, b"u16") { return 8 }
        if AstArena.tokenMatches(src, tk, b"u8") { return 9 }
        if AstArena.tokenMatches(src, tk, b"usize") { return 10 }
        AstArena.tokenMatches(src, tk, b"isize") ? 11 : 0
    }

    private static fun nonIntFieldKind(_ src: Span<u8>, _ tk: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tk, b"bool") { return 1 }
        if AstArena.tokenMatches(src, tk, b"f64") { return 12 }
        if AstArena.tokenMatches(src, tk, b"f32") { return 13 }
        if AstArena.tokenMatches(src, tk, b"Substring") { return 14 }
        if AstArena.tokenMatches(src, tk, b"Str") || AstArena.tokenMatches(src, tk, b"Span") { return 15 }
        let off: usize = tokenOffset(tk)
        (off < src.count && src[off] >= 'A' && src[off] <= 'Z') ? 16 : 0
    }

    private static fun spanFieldKind(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32, optBit: u32, secBit: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let elemN: u32 = AstArena.nodeA(ast, typeNode)
        if elemN == 0 { return 0x200 }
        let eti = AstArena.nodeToken(ast, elemN) as usize
        if eti >= tokens.count { return 0x200 }
        AstArena.tokenMatches(src, tokens[eti], b"u8") ? (15 | optBit | secBit) : 0x200
    }

    /// Classifies a field's type node:
    /// low 8 bits: `1=bool, 2..5=i64..i8, 6..9=u64..u8, 10=usize, 11=isize, 12=f64, 13=f32, 14=Substring, 15=Str/Span, 16=NestedStruct`
    /// bit 8 (`0x100`): optional `T?`; bit 9 (`0x200`): `secret`/`Secret` (CT-6 forbidden).
    pub static fun fieldTypeKind(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        guard typeNode != 0 else { return 0 }
        let taux: u32 = AstArena.nodeAux(ast, typeNode)
        let optBit: u32 = (taux & 32) != 0 ? 0x100 : 0
        let secBit: u32 = (taux & 2) != 0 ? 0x200 : 0
        let ti = AstArena.nodeToken(ast, typeNode) as usize
        guard ti < tokens.count else { return secBit }
        let tk: u64 = tokens[ti]
        if AstArena.tokenMatches(src, tk, b"Secret") { return 0x200 }
        if AstArena.tokenMatches(src, tk, b"Span") { return CodableSynth.spanFieldKind(src, tokens, ast, typeNode: typeNode, optBit: optBit, secBit: secBit) }
        let ik: u32 = CodableSynth.intFieldKind(src, tk)
        let base: u32 = ik != 0 ? ik : CodableSynth.nonIntFieldKind(src, tk)
        base | optBit | secBit
    }

    private static fun findStructByTok(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, typeTok: u64
    ) -> u32 {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        let tOff: usize = tokenOffset(typeTok)
        let tLen: usize = tokenLength(typeTok)
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) != AstKind.structDeclaration() { continue }
            let ti = AstArena.nodeToken(ast, d) as usize
            if ti < tokens.count && tokenLength(tokens[ti]) == tLen
                && SynthCore.sliceEq(src, aLo: tokenOffset(tokens[ti]), aHi: tokenOffset(tokens[ti]) +% tLen, bLo: tOff, bHi: tOff +% tLen)
            {
                return d
            }
        }
        0
    }

    private static fun scanStructFieldsForSecret(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, structNode: u32, work: inout Span<u32>, tailBox: inout Span<usize>
    ) -> bool {
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) != AstKind.fieldDeclaration() { continue }
            let ft: u32 = AstArena.nodeA(ast, m)
            let fk: u32 = CodableSynth.fieldTypeKind(src, tokens, ast, typeNode: ft)
            if (AstArena.nodeAux(ast, m) & 32) != 0 || (fk & 0x200) != 0 { return true }
            if (fk & 0xFF) == 16 && ft != 0 && (AstArena.nodeToken(ast, ft) as usize) < tokens.count {
                let child: u32 = CodableSynth.findStructByTok(src, tokens, ast, extra, moduleRoot: moduleRoot, typeTok: tokens[AstArena.nodeToken(ast, ft) as usize])
                if child != 0 {
                    if tailBox[0] >= work.count { return true }
                    work[tailBox[0]] = child
                    tailBox[0] +%= 1
                }
            }
        }
        false
    }

    private static fun nestedStructHasSecret(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, typeTok: u64
    ) -> bool {
        let first: u32 = CodableSynth.findStructByTok(src, tokens, ast, extra, moduleRoot: moduleRoot, typeTok: typeTok)
        if first == 0 { return false }
        var work = Span<u32>(stack: 16)
        var tailBox = Span<usize>(stack: 1)
        work[0] = first
        tailBox[0] = 1
        var head: usize = 0
        for _ in 0..16 {
            if head >= tailBox[0] { return false }
            let cur: u32 = work[head]
            head +%= 1
            if CodableSynth.scanStructFieldsForSecret(src, tokens, ast, extra, moduleRoot: moduleRoot, structNode: cur, &work, &tailBox) {
                return true
            }
        }
        head < tailBox[0]
    }

    private static fun structCodingMode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, d: u32) -> u32 {
        if (AstArena.nodeAux(ast, d) & 4) != 0 { return 0 }
        var mode: u32 = (AstArena.nodeAux(ast, d) & 0x4000) != 0 ? 3 : 0
        let mOff = AstArena.nodeA(ast, d) as usize
        let mCnt = AstArena.nodeB(ast, d) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.conformanceDeclaration() && AstArena.nodeAux(ast, m) == 0 {
                let ti = AstArena.nodeToken(ast, m) as usize
                if ti < tokens.count {
                    if AstArena.tokenMatches(src, tokens[ti], b"Codable") { mode |= 3 }
                    else if AstArena.tokenMatches(src, tokens[ti], b"Encodable") { mode |= 1 }
                    else if AstArena.tokenMatches(src, tokens[ti], b"Decodable") { mode |= 2 }
                }
            }
        }
        mode
    }

    private static fun collectStructFields(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, structNode: u32,
        fieldNodes: inout Span<u32>, fieldTags: inout Span<u32>, fieldKinds: inout Span<u32>, outCount: inout Span<usize>
    ) -> bool {
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        var seen = Span<u64>(stack: 4)
        var nextTag: u32 = 1
        var n: usize = 0
        for i in 0..mCnt {
            if mOff +% i >= extra.count { break }
            let m: u32 = extra[mOff +% i]
            if AstArena.nodeKind(ast, m) != AstKind.fieldDeclaration() { continue }
            guard n < 63 && n < fieldNodes.count else { return false }
            let fAux: u32 = AstArena.nodeAux(ast, m)
            let ft: u32 = AstArena.nodeA(ast, m)
            let fk: u32 = CodableSynth.fieldTypeKind(src, tokens, ast, typeNode: ft)
            guard (fAux & 32) == 0 && (fk & 0x200) == 0 else { return false }
            if (fk & 0xFF) == 16 && ft != 0 && (AstArena.nodeToken(ast, ft) as usize) < tokens.count {
                guard !CodableSynth.nestedStructHasSecret(src, tokens, ast, extra, moduleRoot: moduleRoot, typeTok: tokens[AstArena.nodeToken(ast, ft) as usize]) else { return false }
            }
            let rawTag: u32 = (fAux >> 8) & 0xFF
            let tag: u32 = rawTag != 0 ? rawTag : nextTag
            guard tag > 0 && tag <= 255 else { return false }
            let wi = (tag >> 6) as usize
            let bit: u64 = 1 << ((tag & 63) as u64)
            guard (seen[wi] & bit) == 0 else { return false }
            seen[wi] |= bit
            nextTag = tag +% 1
            fieldNodes[n] = m
            fieldTags[n] = tag
            fieldKinds[n] = fk
            n +%= 1
        }
        outCount[0] = n
        true
    }

    private static fun structDefinesMethod(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, structTok: u64, _ fnName: Span<u8>
    ) -> bool {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        let sOff: usize = tokenOffset(structTok)
        let sLen: usize = tokenLength(structTok)
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) != AstKind.structDeclaration() { continue }
            let ti = AstArena.nodeToken(ast, d) as usize
            if ti >= tokens.count || tokenLength(tokens[ti]) != sLen { continue }
            if !SynthCore.sliceEq(src, aLo: tokenOffset(tokens[ti]), aHi: tokenOffset(tokens[ti]) +% sLen, bLo: sOff, bHi: sOff +% sLen) { continue }
            let mOff = AstArena.nodeA(ast, d) as usize
            let mCnt = AstArena.nodeB(ast, d) as usize
            for j in 0..mCnt {
                if mOff +% j >= extra.count { break }
                let m: u32 = extra[mOff +% j]
                if AstArena.nodeKind(ast, m) == AstKind.funDeclaration() {
                    let mt = AstArena.nodeToken(ast, m) as usize
                    if mt < tokens.count && AstArena.tokenMatches(src, tokens[mt], fnName) { return true }
                }
            }
        }
        false
    }

    private static fun emitJsonSection(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ fNodes: Span<u32>, _ fKinds: Span<u32>, _ meta: Span<u64>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let moduleRoot = meta[0] as u32
        let structTok: u64 = meta[1]
        let fCount = meta[2] as usize
        let reqMask: u64 = meta[3]
        let mode = meta[5] as u32
        let fmtMask = meta[6] as u32
        let wantEnc: bool = (mode & 1) != 0
        if wantEnc && (fmtMask & 1) != 0 && !CodableSynth.structDefinesMethod(src, tokens, ast, extra, moduleRoot: moduleRoot, structTok: structTok, b"encodeJson") {
            CodableSynthJson.emitLegacyEncode(src, tokens, ast, fNodes, fKinds, fCount: fCount, &out, &pos)
        }
        if wantEnc && (fmtMask & 2) != 0 && !CodableSynth.structDefinesMethod(src, tokens, ast, extra, moduleRoot: moduleRoot, structTok: structTok, b"encodeJsonBytes") {
            CodableSynthJson.emitFastEncode(src, tokens, ast, fNodes, fKinds, ctx: CodableEmitCtx(structTok: structTok, fCount: fCount, reqMask: reqMask, flags: meta[7] as u32), &out, &pos)
        }
        if (mode & 2) != 0 && (fmtMask & 2) != 0 {
            let wAt: u32 = !CodableSynth.structDefinesMethod(src, tokens, ast, extra, moduleRoot: moduleRoot, structTok: structTok, b"decodeJsonAt") ? 1 : 0
            let wTop: u32 = !CodableSynth.structDefinesMethod(src, tokens, ast, extra, moduleRoot: moduleRoot, structTok: structTok, b"decodeJson") ? 2 : 0
            if (wAt | wTop) != 0 {
                CodableSynthJson.emitDecode(src, tokens, ast, fNodes, fKinds, ctx: CodableEmitCtx(structTok: structTok, fCount: fCount, reqMask: reqMask, flags: wAt | wTop), &out, &pos)
            }
        }
    }

    private static fun emitProtoSection(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ fNodes: Span<u32>, _ fTags: Span<u32>, _ fKinds: Span<u32>, _ meta: Span<u64>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let moduleRoot = meta[0] as u32
        let structTok: u64 = meta[1]
        let fCount = meta[2] as usize
        let mode = meta[5] as u32
        let fmtMask = meta[6] as u32
        if (mode & 1) != 0 && (fmtMask & 4) != 0 && !CodableSynth.structDefinesMethod(src, tokens, ast, extra, moduleRoot: moduleRoot, structTok: structTok, b"encodeProto") {
            CodableSynthWire.emitProtoEncode(src, tokens, ast, fNodes, fTags, fKinds, fCount: fCount, &out, &pos)
        }
        if (mode & 2) != 0 && (fmtMask & 8) != 0 && !CodableSynth.structDefinesMethod(src, tokens, ast, extra, moduleRoot: moduleRoot, structTok: structTok, b"decodeProto") {
            CodableSynthWire.emitProtoDecode(src, tokens, ast, fNodes, fTags, fKinds, ctx: CodableEmitCtx(structTok: structTok, fCount: fCount, reqMask: meta[3], flags: 0), &out, &pos)
        }
    }

    private static fun emitTomlSection(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ fNodes: Span<u32>, _ fKinds: Span<u32>, _ meta: Span<u64>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if meta[8] != 0 || ((meta[6] as u32) & 16) == 0 { return }
        let moduleRoot = meta[0] as u32
        let structTok: u64 = meta[1]
        let mode = meta[5] as u32
        let f1: u32 = ((mode & 1) != 0 && !CodableSynth.structDefinesMethod(src, tokens, ast, extra, moduleRoot: moduleRoot, structTok: structTok, b"encodeToml")) ? 1 : 0
        let f2: u32 = ((mode & 2) != 0 && !CodableSynth.structDefinesMethod(src, tokens, ast, extra, moduleRoot: moduleRoot, structTok: structTok, b"decodeTomlSection")) ? 2 : 0
        let f4: u32 = ((mode & 2) != 0 && !CodableSynth.structDefinesMethod(src, tokens, ast, extra, moduleRoot: moduleRoot, structTok: structTok, b"decodeToml")) ? 4 : 0
        if (f1 | f2 | f4) != 0 {
            CodableSynthWire.emitToml(src, tokens, ast, fNodes, fKinds, ctx: CodableEmitCtx(structTok: structTok, fCount: meta[2] as usize, reqMask: meta[4], flags: f1 | f2 | f4), &out, &pos)
        }
    }

    private static fun emitYamlSection(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ fNodes: Span<u32>, _ fKinds: Span<u32>, _ meta: Span<u64>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if meta[8] != 0 || ((meta[6] as u32) & 32) == 0 { return }
        let moduleRoot = meta[0] as u32
        let structTok: u64 = meta[1]
        let mode = meta[5] as u32
        let y1: u32 = ((mode & 1) != 0 && !CodableSynth.structDefinesMethod(src, tokens, ast, extra, moduleRoot: moduleRoot, structTok: structTok, b"encodeYaml")) ? 1 : 0
        let y2: u32 = ((mode & 2) != 0 && !CodableSynth.structDefinesMethod(src, tokens, ast, extra, moduleRoot: moduleRoot, structTok: structTok, b"decodeYaml")) ? 2 : 0
        if (y1 | y2) != 0 {
            CodableSynthWire.emitYaml(src, tokens, ast, fNodes, fKinds, ctx: CodableEmitCtx(structTok: structTok, fCount: meta[2] as usize, reqMask: meta[4], flags: y1 | y2), &out, &pos)
        }
    }

    private static fun emitStructCodecs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ fNodes: Span<u32>, _ fTags: Span<u32>, _ fKinds: Span<u32>, _ meta: Span<u64>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let startPos: usize = pos[0]
        SynthCore.pushBytes(b"extend ", &out, &pos)
        CodableSynth.putTok(src, meta[1], &out, &pos)
        SynthCore.pushBytes(b" {\n", &out, &pos)
        let bodyStart: usize = pos[0]
        CodableSynth.emitJsonSection(src, tokens, ast, extra, fNodes, fKinds, meta, &out, &pos)
        CodableSynth.emitProtoSection(src, tokens, ast, extra, fNodes, fTags, fKinds, meta, &out, &pos)
        CodableSynth.emitTomlSection(src, tokens, ast, extra, fNodes, fKinds, meta, &out, &pos)
        CodableSynth.emitYamlSection(src, tokens, ast, extra, fNodes, fKinds, meta, &out, &pos)
        if pos[0] == bodyStart { pos[0] = startPos }
        else { SynthCore.pushBytes(b"}\n", &out, &pos) }
    }

    private static fun fillFieldMasks(_ fKinds: Span<u32>, fCount: usize, meta: inout Span<u64>) {
        var reqMask: u64 = 0
        var flatReqMask: u64 = 0
        var hasOpt: u64 = 0
        var hasNested: u64 = 0
        for i in 0..fCount {
            let fk: u32 = fKinds[i]
            if (fk & 0x100) != 0 { hasOpt = 1 }
            else {
                reqMask |= (1 as u64) << (i as u64)
                if (fk & 0xFF) != 16 { flatReqMask |= (1 as u64) << (i as u64) }
            }
            if (fk & 0xFF) == 16 { hasNested = 1 }
        }
        meta[3] = reqMask
        meta[4] = flatReqMask
        meta[7] = hasOpt
        meta[8] = hasNested
    }

    /// Synthesizes all `: Codable` / `: Encodable` / `: Decodable` / `@derive(Codable)` structs in `moduleRoot`.
    /// Sets `stats[0]` = synthesized struct count, `stats[1]` = error count (duplicate `@field(N)` or CT-6 `secret` field).
    pub static fun synthesizeModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32,
        out: inout Span<u8>, pos: inout Span<usize>, stats: inout Span<u32>
    ) {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        let fmtMask: u32 = CodableSynth.detectFormats(src)
        var fNodes = Span<u32>(stack: 64)
        var fTags = Span<u32>(stack: 64)
        var fKinds = Span<u32>(stack: 64)
        var fCnt = Span<usize>(stack: 1)
        var meta = Span<u64>(stack: 9)
        meta[0] = moduleRoot as u64
        meta[6] = fmtMask as u64
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) != AstKind.structDeclaration() || (AstArena.nodeAux(ast, d) & 32) != 0 { continue }
            let mode: u32 = CodableSynth.structCodingMode(src, tokens, ast, extra, d: d)
            if mode == 0 { continue }
            if !CodableSynth.collectStructFields(src, tokens, ast, extra, moduleRoot: moduleRoot, structNode: d, &fNodes, &fTags, &fKinds, &fCnt) {
                stats[1] +%= 1
                continue
            }
            let stTok = AstArena.nodeToken(ast, d) as usize
            if stTok < tokens.count {
                meta[1] = tokens[stTok]
                meta[2] = fCnt[0] as u64
                meta[5] = mode as u64
                CodableSynth.fillFieldMasks(fKinds, fCount: fCnt[0], &meta)
                CodableSynth.emitStructCodecs(src, tokens, ast, extra, fNodes, fTags, fKinds, meta, &out, &pos)
                stats[0] +%= 1
            }
        }
    }
}

test "CodableSynth handles : Codable / : Encodable / : Decodable + @derive(Codable), rejects dup @field & secret" {
    let goodSrc: Span<u8> = b"mod m\nuse al.std.encoding.codable\npub struct User: Codable {\n    @field(1) pub let id: u64\n    @field(2) pub let active: bool\n    @field(7) pub let score: i64\n}\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(goodSrc, &toks, &scratch)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(goodSrc, toks[0..tn], &ast, &extra, &st)
    expect(st[3] == 0)
    var out = Span<u8>(stack: 16_384)
    var pos = Span<usize>(stack: 1)
    var stats = Span<u32>(stack: 2)
    CodableSynth.synthesizeModule(goodSrc, toks[0..tn], ast, extra, moduleRoot: root, &out, &pos, &stats)
    expect(stats[0] == 1 && stats[1] == 0 && pos[0] > 1000)

    let dupSrc: Span<u8> = b"mod m\n@derive(Codable)\npub struct Bad {\n    @field(2) pub let a: u64\n    @field(2) pub let b: u64\n}\n"
    let tn2: usize = al_lex_tokenize(dupSrc, &toks, &scratch)
    let root2: u32 = AstModParser.parseModule(dupSrc, toks[0..tn2], &ast, &extra, &st)
    pos[0] = 0
    stats[0] = 0
    stats[1] = 0
    CodableSynth.synthesizeModule(dupSrc, toks[0..tn2], ast, extra, moduleRoot: root2, &out, &pos, &stats)
    expect(stats[0] == 0 && stats[1] == 1)

    let secSrc: Span<u8> = b"mod m\npub struct KeyBox: Codable {\n    pub let key: secret u64\n}\n"
    let tn3: usize = al_lex_tokenize(secSrc, &toks, &scratch)
    let root3: u32 = AstModParser.parseModule(secSrc, toks[0..tn3], &ast, &extra, &st)
    pos[0] = 0
    stats[0] = 0
    stats[1] = 0
    CodableSynth.synthesizeModule(secSrc, toks[0..tn3], ast, extra, moduleRoot: root3, &out, &pos, &stats)
    expect(stats[0] == 0 && stats[1] == 1)
}
