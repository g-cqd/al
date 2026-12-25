/// Zero-reflection JSON codec emitter for `CodableSynth` (`proven`).
///
/// Emits:
/// - `encodeJson(enc: inout JSONEncoder)` (heap-growing `StringBuilder` facade, backward-compatible)
/// - `encodeJsonBytes(out: inout Span<u8>, at start: usize = 0) -> usize` (zero-alloc `JSONBuilder` fast path with
///   compile-time pre-quoted key prefixes when all fields are required, or `JSONKeyedEncoder` when optionals exist)
/// - `decodeJsonAt(_ doc: Span<u8>, _ tape: Span<u64>, object: usize) throws(CodingError) -> T` (single-pass O(N))
/// - `decodeJson(_ doc: Span<u8>) throws(CodingError) -> T` (single-pass stack `JSONTape`)
proven mod compiler.emit.codable_synth_json

use compiler.ast.arena
use compiler.emit.synth_core
use compiler.lexer.lexer

/// Compact metadata passed to `CodableSynthJson` / `CodableSynthWire` helpers (keeps parameter lists lean).
pub struct CodableEmitCtx {
    pub let structTok: u64
    pub let fCount: usize
    pub let reqMask: u64
    pub let flags: u32
}

/// Stateless JSON encoder/decoder source emitter for `CodableSynth`.
pub struct CodableSynthJson {
    /// Emits source bytes for token `tok` into `out` (shared with `CodableSynthWire`).
    pub static fun putTok(_ src: Span<u8>, _ tok: u64, out: inout Span<u8>, pos: inout Span<usize>) {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if off <= src.count && len <= src.count -% off {
            SynthCore.pushSlice(src, lo: off, hi: off +% len, &out, &pos)
        }
    }

    /// Emits the type identifier of field declaration `fnNode` (shared with `CodableSynthWire`).
    pub static fun putTypeName(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let tn: u32 = AstArena.nodeA(ast, fnNode)
        let ti = tn != 0 ? (AstArena.nodeToken(ast, tn) as usize) : tokens.count
        if ti < tokens.count {
            CodableSynthJson.putTok(src, tokens[ti], &out, &pos)
        }
    }

    /// Returns `true` for signed integer field kinds (`i64`, `i32`, `i16`, `i8`, `isize`).
    pub static fun isSignedKind(_ k: u32) -> bool { (k >= 2 && k <= 5) || k == 11 }
    /// Returns `true` for unsigned integer field kinds (`u64`, `u32`, `u16`, `u8`, `usize`).
    pub static fun isUnsignedKind(_ k: u32) -> bool { k >= 6 && k <= 10 }
    /// Returns `true` for floating-point field kinds (`f64`, `f32`).
    pub static fun isFloatKind(_ k: u32) -> bool { k == 12 || k == 13 }

    private static fun emitOptArg(_ src: Span<u8>, fTok: u64, baseK: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"(self.", &out, &pos)
        CodableSynthJson.putTok(src, fTok, &out, &pos)
        if baseK == 1 { SynthCore.pushBytes(b" ?? false)", &out, &pos) }
        else if CodableSynthJson.isFloatKind(baseK) { SynthCore.pushBytes(b" ?? 0.0) as f64", &out, &pos) }
        else if CodableSynthJson.isUnsignedKind(baseK) { SynthCore.pushBytes(b" ?? 0) as u64", &out, &pos) }
        else { SynthCore.pushBytes(b" ?? 0) as i64", &out, &pos) }
    }

    private static fun emitReqArg(_ src: Span<u8>, fTok: u64, baseK: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"self.", &out, &pos)
        CodableSynthJson.putTok(src, fTok, &out, &pos)
        if CodableSynthJson.isSignedKind(baseK) { SynthCore.pushBytes(b" as i64", &out, &pos) }
        else if CodableSynthJson.isUnsignedKind(baseK) { SynthCore.pushBytes(b" as u64", &out, &pos) }
        else if CodableSynthJson.isFloatKind(baseK) { SynthCore.pushBytes(b" as f64", &out, &pos) }
    }

    private static fun emitFieldFnPrefix(_ baseK: u32, keyed: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(keyed ? b"_enc." : b"enc.", &out, &pos)
        if baseK == 1 { SynthCore.pushBytes(b"fieldBool(", &out, &pos) }
        else if CodableSynthJson.isSignedKind(baseK) { SynthCore.pushBytes(b"fieldI64(", &out, &pos) }
        else if CodableSynthJson.isUnsignedKind(baseK) { SynthCore.pushBytes(b"fieldU64(", &out, &pos) }
        else if CodableSynthJson.isFloatKind(baseK) { SynthCore.pushBytes(b"fieldF64(", &out, &pos) }
        else if baseK == 14 && keyed { SynthCore.pushBytes(b"fieldSubstring(", &out, &pos) }
        else if baseK == 15 { SynthCore.pushBytes(b"fieldString(", &out, &pos) }
        else { SynthCore.pushBytes(b"fieldI64(", &out, &pos) }
        if keyed { SynthCore.pushBytes(b"&out, b\"", &out, &pos) }
        else { SynthCore.pushBytes(b"b\"", &out, &pos) }
    }

    private static fun emitWrappedFieldCall(
        _ src: Span<u8>, fTok: u64, fk: u32, keyed: bool, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let baseK: u32 = fk & 0xFF
        let isOpt: bool = (fk & 0x100) != 0
        if isOpt {
            SynthCore.pushBytes(b"        if self.", &out, &pos)
            CodableSynthJson.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b" != nil {\n            ", &out, &pos)
        } else {
            SynthCore.pushBytes(b"        ", &out, &pos)
        }
        CodableSynthJson.emitFieldFnPrefix(baseK, keyed: keyed, &out, &pos)
        CodableSynthJson.putTok(src, fTok, &out, &pos)
        SynthCore.pushBytes(b"\", ", &out, &pos)
        if isOpt { CodableSynthJson.emitOptArg(src, fTok: fTok, baseK: baseK, &out, &pos) }
        else { CodableSynthJson.emitReqArg(src, fTok: fTok, baseK: baseK, &out, &pos) }
        if !keyed && CodableSynthJson.isFloatKind(baseK) {
            SynthCore.pushBytes(b", decimals: 6", &out, &pos)
        }
        SynthCore.pushBytes(isOpt ? b")\n        }\n" : b")\n", &out, &pos)
    }

    private static fun emitLegacyField(_ src: Span<u8>, fTok: u64, fk: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        let baseK: u32 = fk & 0xFF
        let isOpt: bool = (fk & 0x100) != 0
        if baseK == 16 && !isOpt {
            SynthCore.pushBytes(b"        enc.beginFieldObject(b\"", &out, &pos)
            CodableSynthJson.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b"\")\n        self.", &out, &pos)
            CodableSynthJson.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b".encodeJson(&enc)\n        enc.endObject()\n", &out, &pos)
            return
        }
        if baseK == 14 && !isOpt {
            SynthCore.pushBytes(b"        enc.fieldString(b\"", &out, &pos)
            CodableSynthJson.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b"\", b\"\")\n", &out, &pos)
            return
        }
        CodableSynthJson.emitWrappedFieldCall(src, fTok: fTok, fk: fk, keyed: false, &out, &pos)
    }

    /// Emits `pub fun encodeJson(enc: inout JSONEncoder)` (backward-compatible `StringBuilder` facade).
    pub static fun emitLegacyEncode(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fNodes: Span<u32>, _ fKinds: Span<u32>, fCount: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"    pub fun encodeJson(enc: inout JSONEncoder) {\n        enc.beginObject()\n", &out, &pos)
        for i in 0..fCount {
            let fTok: u64 = tokens[AstArena.nodeToken(ast, fNodes[i]) as usize]
            CodableSynthJson.emitLegacyField(src, fTok: fTok, fk: fKinds[i], &out, &pos)
        }
        SynthCore.pushBytes(b"        enc.endObject()\n    }\n", &out, &pos)
    }

    private static fun emitDirectSubstring(_ src: Span<u8>, fTok: u64, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"        _p = JSONKeyedEncoder.putQuotedSubstring(&out, at: _p, self.", &out, &pos)
        CodableSynthJson.putTok(src, fTok, &out, &pos)
        SynthCore.pushBytes(b")\n", &out, &pos)
    }

    private static fun emitDirectFastValue(
        _ src: Span<u8>, fTok: u64, baseK: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if baseK == 16 {
            SynthCore.pushBytes(b"        let _jn", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b": usize = self.", &out, &pos)
            CodableSynthJson.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b".encodeJsonBytes(&out, at: _p)\n        if _jn", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" == 0 { return 0 }\n        _p +%= _jn", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushByte('\n', &out, &pos)
            return
        }
        if baseK == 14 {
            CodableSynthJson.emitDirectSubstring(src, fTok: fTok, &out, &pos)
            return
        }
        if baseK == 15 {
            SynthCore.pushBytes(b"        _p = JSONBuilder.string(&out, at: _p, self.", &out, &pos)
            CodableSynthJson.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b", length: self.", &out, &pos)
            CodableSynthJson.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b".count)\n", &out, &pos)
            return
        }
        if baseK == 1 { SynthCore.pushBytes(b"        _p = JSONBuilder.boolean(&out, at: _p, ", &out, &pos) }
        else if CodableSynthJson.isSignedKind(baseK) { SynthCore.pushBytes(b"        _p = JSONBuilder.int64(&out, at: _p, ", &out, &pos) }
        else if CodableSynthJson.isUnsignedKind(baseK) { SynthCore.pushBytes(b"        _p = JSONBuilder.uint64(&out, at: _p, ", &out, &pos) }
        else { SynthCore.pushBytes(b"        _p = ScalarCodec.putF64(&out, at: _p, ", &out, &pos) }
        CodableSynthJson.emitReqArg(src, fTok: fTok, baseK: baseK, &out, &pos)
        SynthCore.pushBytes(b")\n", &out, &pos)
    }

    private static fun emitKeyedOptField(_ src: Span<u8>, fTok: u64, fk: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if (fk & 0xFF) == 16 && (fk & 0x100) == 0 {
            SynthCore.pushBytes(b"        _enc.beginFieldRawValue(&out, b\"", &out, &pos)
            CodableSynthJson.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b"\")\n        let _jn", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b": usize = self.", &out, &pos)
            CodableSynthJson.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b".encodeJsonBytes(&out, at: _enc.pos)\n        _enc.finishFieldRawValue(_jn", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" == 0 ? 0 : (_enc.pos +% _jn", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b"), cap: out.count)\n", &out, &pos)
            return
        }
        CodableSynthJson.emitWrappedFieldCall(src, fTok: fTok, fk: fk, keyed: true, &out, &pos)
    }

    /// Emits zero-alloc `pub fun encodeJsonBytes(out: inout Span<u8>, at start: usize = 0) -> usize`.
    /// Uses pre-quoted compile-time literal keys (`{"k":`, `,"k":`) when no optional fields exist.
    pub static fun emitFastEncode(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fNodes: Span<u32>, _ fKinds: Span<u32>, ctx: CodableEmitCtx,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"    pub fun encodeJsonBytes(out: inout Span<u8>, at start: usize = 0) -> usize {\n", &out, &pos)
        if (ctx.flags & 1) != 0 {
            SynthCore.pushBytes(b"        var _enc = JSONKeyedEncoder.begin(at: start)\n        _enc.beginObject(&out)\n", &out, &pos)
            for i in 0..ctx.fCount {
                let fTok: u64 = tokens[AstArena.nodeToken(ast, fNodes[i]) as usize]
                CodableSynthJson.emitKeyedOptField(src, fTok: fTok, fk: fKinds[i], idx: i, &out, &pos)
            }
            SynthCore.pushBytes(b"        _enc.endObject(&out)\n        _enc.overflowed ? 0 : (_enc.pos -% start)\n    }\n", &out, &pos)
            return
        }
        SynthCore.pushBytes(b"        var _p: usize = start\n", &out, &pos)
        if ctx.fCount == 0 {
            SynthCore.pushBytes(b"        _p = JSONBuilder.raw(&out, at: _p, b\"{}\")\n        _p > out.count ? 0 : (_p -% start)\n    }\n", &out, &pos)
            return
        }
        for i in 0..ctx.fCount {
            let fTok: u64 = tokens[AstArena.nodeToken(ast, fNodes[i]) as usize]
            SynthCore.pushBytes(i == 0 ? b"        _p = JSONBuilder.raw(&out, at: _p, b\"{\\\"" : b"        _p = JSONBuilder.raw(&out, at: _p, b\",\\\"", &out, &pos)
            CodableSynthJson.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b"\\\":\")\n", &out, &pos)
            CodableSynthJson.emitDirectFastValue(src, fTok: fTok, baseK: fKinds[i] & 0xFF, idx: i, &out, &pos)
        }
        SynthCore.pushBytes(b"        _p = JSONBuilder.byte(&out, at: _p, '}')\n        _p > out.count ? 0 : (_p -% start)\n    }\n", &out, &pos)
    }

    /// Emits default local variable declaration `var _fN: T = <zero>` (or `T? = nil`) for decode methods.
    pub static fun emitDecodeLocalVar(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, fk: u32, idx: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let baseK: u32 = fk & 0xFF
        SynthCore.pushBytes(b"        var _f", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b": ", &out, &pos)
        if baseK == 15 { SynthCore.pushBytes(b"Span<u8>", &out, &pos) }
        else { CodableSynthJson.putTypeName(src, tokens, ast, fnNode: fnNode, &out, &pos) }
        if (fk & 0x100) != 0 {
            SynthCore.pushBytes(b"? = nil\n", &out, &pos)
            return
        }
        if baseK == 1 { SynthCore.pushBytes(b" = false\n", &out, &pos) }
        else if CodableSynthJson.isFloatKind(baseK) { SynthCore.pushBytes(b" = 0.0\n", &out, &pos) }
        else if baseK == 14 { SynthCore.pushBytes(b" = Substring.empty\n", &out, &pos) }
        else if baseK == 15 { SynthCore.pushBytes(b" = b\"\"\n", &out, &pos) }
        else if baseK == 16 {
            SynthCore.pushBytes(b" = try ", &out, &pos)
            CodableSynthJson.putTypeName(src, tokens, ast, fnNode: fnNode, &out, &pos)
            SynthCore.pushBytes(b".decodeProto(b\"\", length: 0)\n", &out, &pos)
        } else { SynthCore.pushBytes(b" = 0\n", &out, &pos) }
    }

    private static fun narrowFnName(_ baseK: u32) -> Span<u8> {
        if baseK == 3 { return b"toI32" }
        if baseK == 4 { return b"toI16" }
        if baseK == 5 { return b"toI8" }
        if baseK == 7 { return b"toU32" }
        baseK == 8 ? b"toU16" : b"toU8"
    }

    /// Emits checked narrowing assignment from `_oN` into `_fN` (`throws CodingError.integerOverflow`).
    pub static fun emitNarrowCheck(baseK: u32, idx: usize, rawVarPrefix: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"                let _n", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" = ScalarCodec.", &out, &pos)
        SynthCore.pushBytes(CodableSynthJson.narrowFnName(baseK), &out, &pos)
        SynthCore.pushByte('(', &out, &pos)
        SynthCore.pushBytes(rawVarPrefix, &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" ?? 0)\n                if _n", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" == nil { throw CodingError.integerOverflow }\n                _f", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" = _n", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" ?? 0\n", &out, &pos)
    }

    /// Emits integer null-guard + cast/narrow assignment for decoded `_o<idx>` (shared by JSON/TOML/YAML).
    pub static fun emitDecodeNumTail(baseK: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"                if _o", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" == nil { throw CodingError.typeMismatch }\n", &out, &pos)
        if baseK == 2 || baseK == 6 || baseK == 10 || baseK == 11 {
            SynthCore.pushBytes(b"                _f", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" = (_o", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            let castTail: Span<u8> = baseK == 10 ? b" ?? 0) as usize\n" : (baseK == 11 ? b" ?? 0) as isize\n" : b" ?? 0)\n")
            SynthCore.pushBytes(castTail, &out, &pos)
        } else {
            CodableSynthJson.emitNarrowCheck(baseK: baseK, idx: idx, rawVarPrefix: b"_o", &out, &pos)
        }
    }

    /// Emits float null-guard + assignment for decoded `_o<idx>` (shared by JSON/TOML/YAML).
    pub static fun emitDecodeFloatTail(baseK: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"                if _o", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" == nil { throw CodingError.typeMismatch }\n                _f", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" = (_o", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(baseK == 13 ? b" ?? 0.0) as f32\n" : b" ?? 0.0)\n", &out, &pos)
    }

    /// Emits `CodingSlice` ok-guard + `Substring`/`Span<u8>` assignment for decoded `_s<idx>` (shared by JSON/TOML/YAML).
    pub static fun emitDecodeSliceTail(baseK: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"                if !_s", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b".ok { throw CodingError.typeMismatch }\n                _f", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(baseK == 14 ? b" = _s" : b" = doc[_s", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        if baseK == 14 {
            SynthCore.pushBytes(b".substring(doc)\n", &out, &pos)
        } else {
            SynthCore.pushBytes(b".start.._s", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b".end]\n", &out, &pos)
        }
    }

    private static fun emitDecodeNumSlot(baseK: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let isSigned: bool = CodableSynthJson.isSignedKind(baseK)
        SynthCore.pushBytes(b"                let _o", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(isSigned ? b": i64? = JSONDecoder.slotI64(doc, tape, at: _vi)\n" : b": u64? = JSONDecoder.slotU64(doc, tape, at: _vi)\n", &out, &pos)
        CodableSynthJson.emitDecodeNumTail(baseK: baseK, idx: idx, &out, &pos)
    }

    private static fun emitDecodeOtherSlot(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, baseK: u32, idx: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if baseK == 12 || baseK == 13 {
            SynthCore.pushBytes(b"                let _o", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b": f64? = JSONDecoder.slotF64(doc, tape, at: _vi)\n", &out, &pos)
            CodableSynthJson.emitDecodeFloatTail(baseK: baseK, idx: idx, &out, &pos)
        } else if baseK == 14 || baseK == 15 {
            SynthCore.pushBytes(b"                let _s", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b": CodingSlice = JSONDecoder.slotStringSlice(doc, tape, at: _vi)\n", &out, &pos)
            CodableSynthJson.emitDecodeSliceTail(baseK: baseK, idx: idx, &out, &pos)
        } else if baseK == 16 {
            SynthCore.pushBytes(b"                _f", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" = try ", &out, &pos)
            CodableSynthJson.putTypeName(src, tokens, ast, fnNode: fnNode, &out, &pos)
            SynthCore.pushBytes(b".decodeJsonAt(doc, tape, object: _vi)\n", &out, &pos)
        }
    }

    private static fun emitDecodeJsonBranchBody(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, fk: u32, idx: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let baseK: u32 = fk & 0xFF
        let isOpt: bool = (fk & 0x100) != 0
        if isOpt { SynthCore.pushBytes(b"                if !JSONDecoder.slotIsNull(tape, at: _vi) {\n", &out, &pos) }
        if baseK == 1 {
            SynthCore.pushBytes(b"                let _o", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b": bool? = JSONDecoder.slotBool(tape, at: _vi)\n                if _o", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" == nil { throw CodingError.typeMismatch }\n                _f", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" = _o", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(isOpt ? b"\n" : b" ?? false\n", &out, &pos)
        } else if CodableSynthJson.isSignedKind(baseK) || CodableSynthJson.isUnsignedKind(baseK) {
            CodableSynthJson.emitDecodeNumSlot(baseK: baseK, idx: idx, &out, &pos)
        } else {
            CodableSynthJson.emitDecodeOtherSlot(src, tokens, ast, fnNode: fnNode, baseK: baseK, idx: idx, &out, &pos)
        }
        if isOpt { SynthCore.pushBytes(b"                }\n", &out, &pos) }
        else {
            SynthCore.pushBytes(b"                _seen |= ", &out, &pos)
            SynthCore.pushUsize(1 << idx, &out, &pos)
            SynthCore.pushByte('\n', &out, &pos)
        }
    }

    /// Emits struct constructor return expression `StructName(f0: _f0, f1: _f1, ...)`.
    pub static fun emitStructReturn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, structTok: u64,
        _ fNodes: Span<u32>, fCount: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"        ", &out, &pos)
        CodableSynthJson.putTok(src, structTok, &out, &pos)
        SynthCore.pushByte('(', &out, &pos)
        for i in 0..fCount {
            if i > 0 { SynthCore.pushBytes(b", ", &out, &pos) }
            CodableSynthJson.putTok(src, tokens[AstArena.nodeToken(ast, fNodes[i]) as usize], &out, &pos)
            SynthCore.pushBytes(b": _f", &out, &pos)
            SynthCore.pushUsize(i, &out, &pos)
        }
        SynthCore.pushBytes(b")\n    }\n", &out, &pos)
    }

    /// Emits single-pass `decodeJsonAt` (`flags & 1`) and/or `decodeJson` (`flags & 2`).
    pub static fun emitDecode(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fNodes: Span<u32>, _ fKinds: Span<u32>, ctx: CodableEmitCtx,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if (ctx.flags & 1) != 0 {
            SynthCore.pushBytes(b"    pub static fun decodeJsonAt(_ doc: Span<u8>, _ tape: Span<u64>, object: usize) throws(CodingError) -> ", &out, &pos)
            CodableSynthJson.putTok(src, ctx.structTok, &out, &pos)
            SynthCore.pushBytes(b" {\n        if object >= tape.count || !JSONDecoder.slotIsObject(tape, at: object) { throw CodingError.typeMismatch }\n        let _cnt = TapeSlot.aux(tape[object]) as usize\n        var _i: usize = object +% 1\n        var _seen: u64 = 0\n", &out, &pos)
            for i in 0..ctx.fCount {
                CodableSynthJson.emitDecodeLocalVar(src, tokens, ast, fnNode: fNodes[i], fk: fKinds[i], idx: i, &out, &pos)
            }
            SynthCore.pushBytes(b"        for _ in 0.._cnt {\n            if _i +% 1 >= tape.count { break }\n            let _ks: u64 = tape[_i]\n            let _vi: usize = _i +% 1\n", &out, &pos)
            for i in 0..ctx.fCount {
                let fTok: u64 = tokens[AstArena.nodeToken(ast, fNodes[i]) as usize]
                SynthCore.pushBytes(i == 0 ? b"            if JSONDecoder.keyEquals(doc, keySlot: _ks, b\"" : b"            } else if JSONDecoder.keyEquals(doc, keySlot: _ks, b\"", &out, &pos)
                CodableSynthJson.putTok(src, fTok, &out, &pos)
                SynthCore.pushBytes(b"\") {\n", &out, &pos)
                CodableSynthJson.emitDecodeJsonBranchBody(src, tokens, ast, fnNode: fNodes[i], fk: fKinds[i], idx: i, &out, &pos)
            }
            if ctx.fCount > 0 { SynthCore.pushBytes(b"            }\n", &out, &pos) }
            SynthCore.pushBytes(b"            let _nx: usize = JSONDecoder.nextAfter(tape, at: _vi)\n            if _nx <= _i || _nx > tape.count { break }\n            _i = _nx\n        }\n", &out, &pos)
            if ctx.reqMask != 0 {
                SynthCore.pushBytes(b"        if (_seen & ", &out, &pos)
                SynthCore.pushUsize(ctx.reqMask as usize, &out, &pos)
                SynthCore.pushBytes(b") != ", &out, &pos)
                SynthCore.pushUsize(ctx.reqMask as usize, &out, &pos)
                SynthCore.pushBytes(b" { throw CodingError.missingKey }\n", &out, &pos)
            }
            CodableSynthJson.emitStructReturn(src, tokens, ast, structTok: ctx.structTok, fNodes, fCount: ctx.fCount, &out, &pos)
        }
        if (ctx.flags & 2) != 0 {
            SynthCore.pushBytes(b"    pub static fun decodeJson(_ doc: Span<u8>) throws(CodingError) -> ", &out, &pos)
            CodableSynthJson.putTok(src, ctx.structTok, &out, &pos)
            SynthCore.pushBytes(b" {\n        var _tape = Span<u64>(stack: 512)\n        var _stk = Span<u32>(stack: 64)\n        let _dec: JSONDecoder = JSONDecoder.parse(doc, &_tape, &_stk)\n        if !_dec.isValid { throw CodingError.invalidSyntax }\n        try ", &out, &pos)
            CodableSynthJson.putTok(src, ctx.structTok, &out, &pos)
            SynthCore.pushBytes(b".decodeJsonAt(doc, _tape, object: _dec.root)\n    }\n", &out, &pos)
        }
    }
}
