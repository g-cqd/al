/// Zero-reflection Protobuf, TOML, and YAML codec emitter for `CodableSynth` (`proven`).
///
/// Emits single-pass zero-allocation fast paths:
/// - Protobuf: `encodeProto(out: inout Span<u8>) -> usize` + zero-index `decodeProto(_ buf: Span<u8>, length: usize) throws(CodingError) -> T`
/// - TOML: `encodeToml(out: inout Span<u8>, at start: usize = 0) -> usize` + single-pass `decodeTomlSection` / `decodeToml`
/// - YAML: `encodeYaml(out: inout Span<u8>, at start: usize = 0, depth: usize = 0) -> usize` + single-pass `decodeYaml`
proven mod compiler.emit.codable_synth_wire

use compiler.ast.arena
use compiler.emit.codable_synth_json
use compiler.emit.synth_core
use compiler.lexer.lexer

/// Stateless Protobuf, TOML, and YAML encoder/decoder source emitter for `CodableSynth`.
pub struct CodableSynthWire {
    private static fun putTok(_ src: Span<u8>, _ tok: u64, out: inout Span<u8>, pos: inout Span<usize>) {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if off <= src.count && len <= src.count -% off {
            SynthCore.pushSlice(src, lo: off, hi: off +% len, &out, &pos)
        }
    }

    private static fun putTypeName(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let tn: u32 = AstArena.nodeA(ast, fnNode)
        let ti = tn != 0 ? (AstArena.nodeToken(ast, tn) as usize) : tokens.count
        if ti < tokens.count { CodableSynthWire.putTok(src, tokens[ti], &out, &pos) }
    }

    private static fun isSigned(_ k: u32) -> bool { (k >= 2 && k <= 5) || k == 11 }
    private static fun isUnsigned(_ k: u32) -> bool { k >= 6 && k <= 10 }

    private static fun emitProtoPutCall(_ baseK: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if baseK == 1 { SynthCore.pushBytes(b": bool = enc.putBool(&out, field: ", &out, &pos) }
        else if CodableSynthWire.isSigned(baseK) { SynthCore.pushBytes(b": bool = enc.putSInt64(&out, field: ", &out, &pos) }
        else if baseK == 12 { SynthCore.pushBytes(b": bool = ProtoStream.putF64(&enc, &out, field: ", &out, &pos) }
        else if baseK == 13 { SynthCore.pushBytes(b": bool = ProtoStream.putF32(&enc, &out, field: ", &out, &pos) }
        else if baseK == 14 { SynthCore.pushBytes(b": bool = ProtoStream.putSubstring(&enc, &out, field: ", &out, &pos) }
        else if baseK == 15 { SynthCore.pushBytes(b": bool = enc.putBytes(&out, field: ", &out, &pos) }
        else { SynthCore.pushBytes(b": bool = enc.putVarint(&out, field: ", &out, &pos) }
    }

    private static fun emitProtoValExpr(_ src: Span<u8>, fTok: u64, baseK: u32, isOpt: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        if isOpt {
            SynthCore.pushBytes(b"(self.", &out, &pos)
            CodableSynthWire.putTok(src, fTok, &out, &pos)
            if baseK == 1 { SynthCore.pushBytes(b" ?? false)", &out, &pos) }
            else if baseK == 12 || baseK == 13 { SynthCore.pushBytes(b" ?? 0.0)", &out, &pos) }
            else if CodableSynthWire.isSigned(baseK) { SynthCore.pushBytes(b" ?? 0) as i64", &out, &pos) }
            else { SynthCore.pushBytes(b" ?? 0) as u64", &out, &pos) }
            return
        }
        SynthCore.pushBytes(b"self.", &out, &pos)
        CodableSynthWire.putTok(src, fTok, &out, &pos)
        if CodableSynthWire.isSigned(baseK) { SynthCore.pushBytes(b" as i64", &out, &pos) }
        else if CodableSynthWire.isUnsigned(baseK) { SynthCore.pushBytes(b" as u64", &out, &pos) }
    }

    private static fun emitProtoNestedEnc(_ src: Span<u8>, fTok: u64, tag: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"        var _sub", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" = Span<u8>(stack: 256)\n        let _sn", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b": usize = self.", &out, &pos)
        CodableSynthWire.putTok(src, fTok, &out, &pos)
        SynthCore.pushBytes(b".encodeProto(&_sub", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b")\n        let _p", &out, &pos)
        SynthCore.pushUsize(tag as usize, &out, &pos)
        SynthCore.pushBytes(b": bool = ProtoStream.putSubmessage(&enc, &out, field: ", &out, &pos)
        SynthCore.pushUsize(tag as usize, &out, &pos)
        SynthCore.pushBytes(b", _sub", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b", length: _sn", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b")\n", &out, &pos)
    }

    private static fun emitProtoEncField(_ src: Span<u8>, fTok: u64, tag: u32, fk: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let baseK: u32 = fk & 0xFF
        let isOpt: bool = (fk & 0x100) != 0
        if baseK == 16 && !isOpt {
            CodableSynthWire.emitProtoNestedEnc(src, fTok: fTok, tag: tag, idx: idx, &out, &pos)
            return
        }
        if isOpt {
            SynthCore.pushBytes(b"        if self.", &out, &pos)
            CodableSynthWire.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b" != nil {\n            ", &out, &pos)
        } else {
            SynthCore.pushBytes(b"        ", &out, &pos)
        }
        SynthCore.pushBytes(b"let _p", &out, &pos)
        SynthCore.pushUsize(tag as usize, &out, &pos)
        CodableSynthWire.emitProtoPutCall(baseK, &out, &pos)
        SynthCore.pushUsize(tag as usize, &out, &pos)
        SynthCore.pushBytes(b", ", &out, &pos)
        CodableSynthWire.emitProtoValExpr(src, fTok: fTok, baseK: baseK, isOpt: isOpt, &out, &pos)
        SynthCore.pushBytes(isOpt ? b")\n        }\n" : b")\n", &out, &pos)
    }

    /// Emits `pub fun encodeProto(out: inout Span<u8>) -> usize`.
    pub static fun emitProtoEncode(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fNodes: Span<u32>, _ fTags: Span<u32>, _ fKinds: Span<u32>, fCount: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"    pub fun encodeProto(out: inout Span<u8>) -> usize {\n        var enc: ProtoEncoder = ProtoEncoder.begin()\n", &out, &pos)
        for i in 0..fCount {
            let fTok: u64 = tokens[AstArena.nodeToken(ast, fNodes[i]) as usize]
            CodableSynthWire.emitProtoEncField(src, fTok: fTok, tag: fTags[i], fk: fKinds[i], idx: i, &out, &pos)
        }
        SynthCore.pushBytes(b"        enc.overflowed ? 0 : enc.pos\n    }\n", &out, &pos)
    }

    private static fun emitProtoDecScalar(baseK: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if baseK == 1 {
            SynthCore.pushBytes(b"                    if _tok.wireType != WireType.varint { throw CodingError.typeMismatch }\n                    _f", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" = _tok.value != 0\n", &out, &pos)
            return
        }
        if CodableSynthWire.isSigned(baseK) {
            SynthCore.pushBytes(b"                    if _tok.wireType != WireType.varint { throw CodingError.typeMismatch }\n                    let _zz", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b": i64 = ProtoStream.unzigzag64(_tok.value)\n", &out, &pos)
            if baseK == 2 || baseK == 11 {
                SynthCore.pushBytes(b"                    _f", &out, &pos)
                SynthCore.pushUsize(idx, &out, &pos)
                SynthCore.pushBytes(b" = _zz", &out, &pos)
                SynthCore.pushUsize(idx, &out, &pos)
                SynthCore.pushBytes(baseK == 11 ? b" as isize\n" : b"\n", &out, &pos)
            } else {
                CodableSynthJson.emitNarrowCheck(baseK: baseK, idx: idx, rawVarPrefix: b"(_zz", &out, &pos)
            }
            return
        }
        SynthCore.pushBytes(b"                    if _tok.wireType != WireType.varint { throw CodingError.typeMismatch }\n", &out, &pos)
        if baseK == 6 || baseK == 10 {
            SynthCore.pushBytes(b"                    _f", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(baseK == 10 ? b" = _tok.value as usize\n" : b" = _tok.value\n", &out, &pos)
        } else {
            let fnNm: Span<u8> = baseK == 7 ? b"toU32" : (baseK == 8 ? b"toU16" : b"toU8")
            SynthCore.pushBytes(b"                    let _nr", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" = ScalarCodec.", &out, &pos)
            SynthCore.pushBytes(fnNm, &out, &pos)
            SynthCore.pushBytes(b"(_tok.value)\n                    if _nr", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" == nil { throw CodingError.integerOverflow }\n                    _f", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" = _nr", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" ?? 0\n", &out, &pos)
        }
    }

    private static fun emitProtoDecNarrowSigned(baseK: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let fnNm: Span<u8> = baseK == 3 ? b"toI32" : (baseK == 4 ? b"toI16" : b"toI8")
        SynthCore.pushBytes(b"                    if _tok.wireType != WireType.varint { throw CodingError.typeMismatch }\n                    let _nr", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" = ScalarCodec.", &out, &pos)
        SynthCore.pushBytes(fnNm, &out, &pos)
        SynthCore.pushBytes(b"(ProtoStream.unzigzag64(_tok.value))\n                    if _nr", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" == nil { throw CodingError.integerOverflow }\n                    _f", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" = _nr", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(b" ?? 0\n", &out, &pos)
    }

    private static fun emitProtoDecOther(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, baseK: u32, idx: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if baseK == 12 || baseK == 13 {
            SynthCore.pushBytes(baseK == 12 ? b"                    if _tok.wireType != WireType.fixed64 { throw CodingError.typeMismatch }\n                    _f" : b"                    if _tok.wireType != WireType.fixed32 { throw CodingError.typeMismatch }\n                    _f", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(baseK == 12 ? b" = ProtoStream.bitsToF64(_tok.value)\n" : b" = ProtoStream.bitsToF32(_tok.value)\n", &out, &pos)
        } else if baseK == 14 || baseK == 15 {
            SynthCore.pushBytes(b"                    if _tok.wireType != WireType.lengthDelimited { throw CodingError.typeMismatch }\n                    _f", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(baseK == 14 ? b" = Substring.fromRange(buf, from: _tok.payloadStart, to: _tok.payloadEnd)\n" : b" = buf[_tok.payloadStart.._tok.payloadEnd]\n", &out, &pos)
        } else if baseK == 16 {
            SynthCore.pushBytes(b"                    if _tok.wireType != WireType.lengthDelimited { throw CodingError.typeMismatch }\n                    _f", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" = try ", &out, &pos)
            CodableSynthWire.putTypeName(src, tokens, ast, fnNode: fnNode, &out, &pos)
            SynthCore.pushBytes(b".decodeProto(buf[_tok.payloadStart.._tok.payloadEnd], length: _tok.payloadEnd -% _tok.payloadStart)\n", &out, &pos)
        }
    }

    /// Emits zero-index single-pass `decodeProto(_ buf: Span<u8>, length: usize) throws(CodingError) -> T`.
    pub static fun emitProtoDecode(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fNodes: Span<u32>, _ fTags: Span<u32>, _ fKinds: Span<u32>, ctx: CodableEmitCtx,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"    pub static fun decodeProto(_ buf: Span<u8>, length: usize) throws(CodingError) -> ", &out, &pos)
        CodableSynthWire.putTok(src, ctx.structTok, &out, &pos)
        SynthCore.pushBytes(b" {\n        if length > buf.count { throw CodingError.invalidSyntax }\n        var _pos: usize = 0\n", &out, &pos)
        for i in 0..ctx.fCount {
            CodableSynthJson.emitDecodeLocalVar(src, tokens, ast, fnNode: fNodes[i], fk: fKinds[i], idx: i, &out, &pos)
        }
        SynthCore.pushBytes(b"        for _pos < length limit 65_536 {\n            let _tok: ProtoFieldToken = ProtoStream.nextField(buf, at: _pos, end: length)\n            if _tok.status != WireStatus.ok || _tok.nextPos <= _pos { throw CodingError.invalidSyntax }\n            switch _tok.fieldNumber {\n", &out, &pos)
        for i in 0..ctx.fCount {
            let baseK: u32 = fKinds[i] & 0xFF
            SynthCore.pushBytes(b"                case ", &out, &pos)
            SynthCore.pushUsize(fTags[i] as usize, &out, &pos)
            SynthCore.pushBytes(b" {\n", &out, &pos)
            if baseK >= 3 && baseK <= 5 { CodableSynthWire.emitProtoDecNarrowSigned(baseK: baseK, idx: i, &out, &pos) }
            else if baseK <= 11 { CodableSynthWire.emitProtoDecScalar(baseK: baseK, idx: i, &out, &pos) }
            else { CodableSynthWire.emitProtoDecOther(src, tokens, ast, fnNode: fNodes[i], baseK: baseK, idx: i, &out, &pos) }
            SynthCore.pushBytes(b"                }\n", &out, &pos)
        }
        SynthCore.pushBytes(b"                default {}\n            }\n            _pos = _tok.nextPos\n        }\n", &out, &pos)
        CodableSynthJson.emitStructReturn(src, tokens, ast, structTok: ctx.structTok, fNodes, fCount: ctx.fCount, &out, &pos)
    }

    private static fun emitKvMethodPrefix(_ baseK: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if baseK == 1 { SynthCore.pushBytes(b"_enc.fieldBool(&out, b\"", &out, &pos) }
        else if CodableSynthWire.isSigned(baseK) { SynthCore.pushBytes(b"_enc.fieldI64(&out, b\"", &out, &pos) }
        else if CodableSynthWire.isUnsigned(baseK) { SynthCore.pushBytes(b"_enc.fieldU64(&out, b\"", &out, &pos) }
        else if baseK == 12 || baseK == 13 { SynthCore.pushBytes(b"_enc.fieldF64(&out, b\"", &out, &pos) }
        else if baseK == 14 { SynthCore.pushBytes(b"_enc.fieldSubstring(&out, b\"", &out, &pos) }
        else { SynthCore.pushBytes(b"_enc.fieldString(&out, b\"", &out, &pos) }
    }

    private static fun emitKvEncField(_ src: Span<u8>, fTok: u64, fk: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        let baseK: u32 = fk & 0xFF
        let isOpt: bool = (fk & 0x100) != 0
        if baseK == 16 { return }
        if isOpt {
            SynthCore.pushBytes(b"        if self.", &out, &pos)
            CodableSynthWire.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b" != nil {\n            ", &out, &pos)
        } else { SynthCore.pushBytes(b"        ", &out, &pos) }
        CodableSynthWire.emitKvMethodPrefix(baseK, &out, &pos)
        CodableSynthWire.putTok(src, fTok, &out, &pos)
        SynthCore.pushBytes(b"\", ", &out, &pos)
        CodableSynthWire.emitProtoValExpr(src, fTok: fTok, baseK: baseK, isOpt: isOpt, &out, &pos)
        if baseK == 12 || baseK == 13 { SynthCore.pushBytes(b" as f64", &out, &pos) }
        SynthCore.pushBytes(isOpt ? b")\n        }\n" : b")\n", &out, &pos)
    }

    private static fun emitKvDecNum(_ decCls: Span<u8>, baseK: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let isS: bool = CodableSynthWire.isSigned(baseK)
        SynthCore.pushBytes(b"                let _o", &out, &pos)
        SynthCore.pushUsize(idx, &out, &pos)
        SynthCore.pushBytes(isS ? b": i64? = " : b": u64? = ", &out, &pos)
        SynthCore.pushBytes(decCls, &out, &pos)
        SynthCore.pushBytes(isS ? b".entryI64(doc, _e)\n                if _o" : b".entryU64(doc, _e)\n                if _o", &out, &pos)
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

    private static fun emitKvDecOther(_ decCls: Span<u8>, baseK: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if baseK == 12 || baseK == 13 {
            SynthCore.pushBytes(b"                let _o", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b": f64? = ", &out, &pos)
            SynthCore.pushBytes(decCls, &out, &pos)
            SynthCore.pushBytes(b".entryF64(doc, _e)\n                if _o", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" == nil { throw CodingError.typeMismatch }\n                _f", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" = (_o", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(baseK == 13 ? b" ?? 0.0) as f32\n" : b" ?? 0.0)\n", &out, &pos)
            return
        }
        if baseK == 14 || baseK == 15 {
            SynthCore.pushBytes(b"                let _s", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b": CodingSlice = ", &out, &pos)
            SynthCore.pushBytes(decCls, &out, &pos)
            SynthCore.pushBytes(b".entryStringSlice(doc, _e)\n                if !_s", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b".ok { throw CodingError.typeMismatch }\n                _f", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(baseK == 14 ? b" = _s" : b" = doc[_s", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            if baseK == 14 { SynthCore.pushBytes(b".substring(doc)\n", &out, &pos) }
            else {
                SynthCore.pushBytes(b".start.._s", &out, &pos)
                SynthCore.pushUsize(idx, &out, &pos)
                SynthCore.pushBytes(b".end]\n", &out, &pos)
            }
        }
    }

    private static fun emitKvDecBranch(_ decCls: Span<u8>, fk: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let baseK: u32 = fk & 0xFF
        let isOpt: bool = (fk & 0x100) != 0
        if baseK == 1 {
            SynthCore.pushBytes(b"                let _o", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b": bool? = ", &out, &pos)
            SynthCore.pushBytes(decCls, &out, &pos)
            SynthCore.pushBytes(b".entryBool(doc, _e)\n                if _o", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" == nil { throw CodingError.typeMismatch }\n                _f", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(b" = _o", &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
            SynthCore.pushBytes(isOpt ? b"\n" : b" ?? false\n", &out, &pos)
        } else if CodableSynthWire.isSigned(baseK) || CodableSynthWire.isUnsigned(baseK) {
            CodableSynthWire.emitKvDecNum(decCls, baseK: baseK, idx: idx, &out, &pos)
        } else {
            CodableSynthWire.emitKvDecOther(decCls, baseK: baseK, idx: idx, &out, &pos)
        }
        if !isOpt {
            SynthCore.pushBytes(b"                _seen |= ", &out, &pos)
            SynthCore.pushUsize(1 << idx, &out, &pos)
            SynthCore.pushByte('\n', &out, &pos)
        }
    }

    private static fun emitKvMatchLoop(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fNodes: Span<u32>, _ fKinds: Span<u32>, fCount: usize, _ decCls: Span<u8>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var first = true
        for i in 0..fCount {
            if (fKinds[i] & 0xFF) == 16 { continue }
            let fTok: u64 = tokens[AstArena.nodeToken(ast, fNodes[i]) as usize]
            SynthCore.pushBytes(first ? b"                if " : b"                } else if ", &out, &pos)
            first = false
            SynthCore.pushBytes(decCls, &out, &pos)
            SynthCore.pushBytes(b".entryKeyEquals(doc, _e, b\"", &out, &pos)
            CodableSynthWire.putTok(src, fTok, &out, &pos)
            SynthCore.pushBytes(b"\") {\n", &out, &pos)
            CodableSynthWire.emitKvDecBranch(decCls, fk: fKinds[i], idx: i, &out, &pos)
        }
        if !first { SynthCore.pushBytes(b"                }\n", &out, &pos) }
    }

    private static fun emitReqMaskGuard(reqMask: u64, out: inout Span<u8>, pos: inout Span<usize>) {
        if reqMask == 0 { return }
        SynthCore.pushBytes(b"        if (_seen & ", &out, &pos)
        SynthCore.pushUsize(reqMask as usize, &out, &pos)
        SynthCore.pushBytes(b") != ", &out, &pos)
        SynthCore.pushUsize(reqMask as usize, &out, &pos)
        SynthCore.pushBytes(b" { throw CodingError.missingKey }\n", &out, &pos)
    }

    /// Emits TOML `encodeToml` (`flags & 1`), `decodeTomlSection` (`flags & 2`), and/or `decodeToml` (`flags & 4`).
    pub static fun emitToml(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fNodes: Span<u32>, _ fKinds: Span<u32>, ctx: CodableEmitCtx,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if (ctx.flags & 1) != 0 {
            SynthCore.pushBytes(b"    pub fun encodeToml(out: inout Span<u8>, at start: usize = 0) -> usize {\n        var _enc = TOMLEncoder.begin(at: start)\n", &out, &pos)
            for i in 0..ctx.fCount {
                CodableSynthWire.emitKvEncField(src, fTok: tokens[AstArena.nodeToken(ast, fNodes[i]) as usize], fk: fKinds[i], &out, &pos)
            }
            SynthCore.pushBytes(b"        _enc.overflowed ? 0 : (_enc.pos -% start)\n    }\n", &out, &pos)
        }
        if (ctx.flags & 2) != 0 {
            SynthCore.pushBytes(b"    pub static fun decodeTomlSection(_ doc: Span<u8>, section: Span<u8>) throws(CodingError) -> ", &out, &pos)
            CodableSynthWire.putTok(src, ctx.structTok, &out, &pos)
            SynthCore.pushBytes(b" {\n        var _inSec: bool = section.count == 0\n        var _pos: usize = 0\n        var _seen: u64 = 0\n", &out, &pos)
            for i in 0..ctx.fCount {
                CodableSynthJson.emitDecodeLocalVar(src, tokens, ast, fnNode: fNodes[i], fk: fKinds[i], idx: i, &out, &pos)
            }
            SynthCore.pushBytes(b"        for _pos < doc.count limit 65_536 {\n            let _e: TOMLEntry = TOML.nextEntry(doc, from: _pos, end: doc.count)\n            if _e.kind == TOMLLineKind.eof { break }\n            if _e.kind == TOMLLineKind.invalid { throw CodingError.invalidSyntax }\n            if _e.kind == TOMLLineKind.table || _e.kind == TOMLLineKind.arrayTable {\n                _inSec = section.count > 0 && TOMLDecoder.tableMatches(doc, _e, section)\n            } else if _inSec && _e.kind == TOMLLineKind.keyValue {\n", &out, &pos)
            CodableSynthWire.emitKvMatchLoop(src, tokens, ast, fNodes, fKinds, fCount: ctx.fCount, b"TOMLDecoder", &out, &pos)
            SynthCore.pushBytes(b"            }\n            _pos = _e.nextOffset\n        }\n", &out, &pos)
            CodableSynthWire.emitReqMaskGuard(reqMask: ctx.reqMask, &out, &pos)
            CodableSynthJson.emitStructReturn(src, tokens, ast, structTok: ctx.structTok, fNodes, fCount: ctx.fCount, &out, &pos)
        }
        if (ctx.flags & 4) != 0 {
            SynthCore.pushBytes(b"    pub static fun decodeToml(_ doc: Span<u8>) throws(CodingError) -> ", &out, &pos)
            CodableSynthWire.putTok(src, ctx.structTok, &out, &pos)
            SynthCore.pushBytes(b" {\n        try ", &out, &pos)
            CodableSynthWire.putTok(src, ctx.structTok, &out, &pos)
            SynthCore.pushBytes(b".decodeTomlSection(doc, section: b\"\")\n    }\n", &out, &pos)
        }
    }

    /// Emits YAML `encodeYaml` (`flags & 1`) and/or single-pass `decodeYaml` (`flags & 2`).
    pub static fun emitYaml(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fNodes: Span<u32>, _ fKinds: Span<u32>, ctx: CodableEmitCtx,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if (ctx.flags & 1) != 0 {
            SynthCore.pushBytes(b"    pub fun encodeYaml(out: inout Span<u8>, at start: usize = 0, depth: usize = 0) -> usize {\n        var _enc = YAMLEncoder.begin(at: start, depth: depth)\n", &out, &pos)
            for i in 0..ctx.fCount {
                CodableSynthWire.emitKvEncField(src, fTok: tokens[AstArena.nodeToken(ast, fNodes[i]) as usize], fk: fKinds[i], &out, &pos)
            }
            SynthCore.pushBytes(b"        _enc.overflowed ? 0 : (_enc.pos -% start)\n    }\n", &out, &pos)
        }
        if (ctx.flags & 2) != 0 {
            SynthCore.pushBytes(b"    pub static fun decodeYaml(_ doc: Span<u8>) throws(CodingError) -> ", &out, &pos)
            CodableSynthWire.putTok(src, ctx.structTok, &out, &pos)
            SynthCore.pushBytes(b" {\n        var _pos: usize = 0\n        var _seen: u64 = 0\n", &out, &pos)
            for i in 0..ctx.fCount {
                CodableSynthJson.emitDecodeLocalVar(src, tokens, ast, fnNode: fNodes[i], fk: fKinds[i], idx: i, &out, &pos)
            }
            SynthCore.pushBytes(b"        for _pos < doc.count limit 65_536 {\n            let _e: YAMLEntry = YAML.nextEntry(doc, from: _pos, end: doc.count)\n            if _e.kind == YAMLLineKind.eof { break }\n            if _e.kind == YAMLLineKind.invalid { throw CodingError.invalidSyntax }\n            if _e.kind == YAMLLineKind.mapping && _e.indent == 0 {\n", &out, &pos)
            CodableSynthWire.emitKvMatchLoop(src, tokens, ast, fNodes, fKinds, fCount: ctx.fCount, b"YAMLDecoder", &out, &pos)
            SynthCore.pushBytes(b"            }\n            _pos = _e.nextOffset\n        }\n", &out, &pos)
            CodableSynthWire.emitReqMaskGuard(reqMask: ctx.reqMask, &out, &pos)
            CodableSynthJson.emitStructReturn(src, tokens, ast, structTok: ctx.structTok, fNodes, fCount: ctx.fCount, &out, &pos)
        }
    }
}
