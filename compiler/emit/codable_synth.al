/// Formally verified `@derive(Codable)` & `@field(N)` zero-reflection JSON + Protobuf codec synthesizer (`proven`).
///
/// Walks `@derive(Codable)` structs (`aux & 0x4000 != 0`), validates unique `@field(N)` tags (`1..=255`,
/// failing closed on duplicates), and emits canonical pure-`al` `extend <Struct>` codecs backed by
/// `JSONEncoder`/`JSONCodec` and `ProtoEncoder`/`ProtoCodec` — zero runtime reflection.
proven mod compiler.emit.codable_synth

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.parser.cursor

/// Zero-reflection `@derive(Codable)` JSON & Protobuf synthesizer (`proven`).
pub struct CodableSynth {
    private static fun putStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = 0
        for pos[0] < out.count limit 256 {
            let b: u8 = unsafe { UnsafeRawBuffer.stringByte(s, at: i as u64) }
            if b == 0 {
                break
            }
            out[pos[0]] = b
            pos[0] +%= 1
            i +%= 1
        }
    }

    private static fun putTok(_ src: Span<u8>, _ tok: u64, out: inout Span<u8>, pos: inout Span<usize>) {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        for i in 0..len {
            if off +% i < src.count && pos[0] < out.count {
                out[pos[0]] = src[off +% i]
                pos[0] +%= 1
            }
        }
    }

    private static fun putU32(_ v: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        var tmp = Span<u8>(stack: 12)
        var n: usize = 0
        var x: u32 = v
        if x == 0 {
            tmp[0] = '0'
            n = 1
        } else {
            for x > 0 && n < 12 limit 12 {
                tmp[n] = ('0' as u8) +% ((x % 10) as u8)
                x = x / 10
                n +%= 1
            }
        }
        var k: usize = n
        for k > 0 && pos[0] < out.count limit 12 {
            k -%= 1
            out[pos[0]] = tmp[k]
            pos[0] +%= 1
        }
    }

    /// Classifies a field's type token: `1=bool`, `2=signed int`, `3=unsigned int`, `4=Str/Span<u8>`, `0=other`.
    pub static fun fieldTypeKind(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 4
    } {
        guard typeNode != 0 else {
            return 0
        }
        let ti = AstArena.nodeToken(ast, typeNode) as usize
        guard ti < tokens.count else {
            return 0
        }
        let tk: u64 = tokens[ti]
        if AstArena.tokenMatches(src, tk, b"bool") {
            return 1
        }
        if AstArena.tokenMatches(src, tk, b"i64") || AstArena.tokenMatches(src, tk, b"i32") {
            return 2
        }
        if AstArena.tokenMatches(src, tk, b"u64") || AstArena.tokenMatches(src, tk, b"u32")
            || AstArena.tokenMatches(src, tk, b"usize")
        {
            return 3
        }
        if AstArena.tokenMatches(src, tk, b"Str") || AstArena.tokenMatches(src, tk, b"Span") {
            return 4
        }
        0
    }

    private static fun collectStructFields(
        _ ast: Span<u32>, _ extra: Span<u32>, structNode: u32,
        fieldNodes: inout Span<u32>, fieldTags: inout Span<u32>, outCount: inout Span<usize>
    ) -> bool {
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        var seen = Span<u64>(stack: 4)
        var nextTag: u32 = 1
        var n: usize = 0
        for i in 0..mCnt {
            if mOff +% i >= extra.count || n >= fieldNodes.count {
                break
            }
            let m: u32 = extra[mOff +% i]
            if AstArena.nodeKind(ast, m) != AstKind.fieldDeclaration() {
                continue
            }
            let fAux: u32 = AstArena.nodeAux(ast, m)
            guard (fAux & 32) == 0 else {
                return false
            }
            let rawTag: u32 = (fAux >> 8) & 0xFF
            let tag: u32 = rawTag != 0 ? rawTag : nextTag
            guard tag > 0 && tag <= 255 else {
                return false
            }
            let wi = (tag >> 6) as usize
            let bit: u64 = 1 << ((tag & 63) as u64)
            guard (seen[wi] & bit) == 0 else {
                return false
            }
            seen[wi] |= bit
            nextTag = tag +% 1
            fieldNodes[n] = m
            fieldTags[n] = tag
            n +%= 1
        }
        outCount[0] = n
        true
    }

    private static fun emitJsonEncodeField(
        _ src: Span<u8>, fTok: u64, tk: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if tk == 1 {
            CodableSynth.putStr("        enc.fieldBool(b\"", &out, &pos)
            CodableSynth.putTok(src, fTok, &out, &pos)
            CodableSynth.putStr("\", self.", &out, &pos)
            CodableSynth.putTok(src, fTok, &out, &pos)
            CodableSynth.putStr(")\n", &out, &pos)
        } else if tk == 4 {
            CodableSynth.putStr("        enc.fieldString(b\"", &out, &pos)
            CodableSynth.putTok(src, fTok, &out, &pos)
            CodableSynth.putStr("\", self.", &out, &pos)
            CodableSynth.putTok(src, fTok, &out, &pos)
            CodableSynth.putStr(")\n", &out, &pos)
        } else if tk == 3 {
            CodableSynth.putStr("        enc.fieldU64(b\"", &out, &pos)
            CodableSynth.putTok(src, fTok, &out, &pos)
            CodableSynth.putStr("\", self.", &out, &pos)
            CodableSynth.putTok(src, fTok, &out, &pos)
            CodableSynth.putStr(" as u64)\n", &out, &pos)
        } else {
            CodableSynth.putStr("        enc.fieldI64(b\"", &out, &pos)
            CodableSynth.putTok(src, fTok, &out, &pos)
            CodableSynth.putStr("\", self.", &out, &pos)
            CodableSynth.putTok(src, fTok, &out, &pos)
            CodableSynth.putStr(" as i64)\n", &out, &pos)
        }
    }

    private static fun emitProtoEncodeField(
        _ src: Span<u8>, fTok: u64, tag: u32, tk: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if tk == 1 {
            CodableSynth.putStr("        let _p", &out, &pos)
            CodableSynth.putU32(tag, &out, &pos)
            CodableSynth.putStr(": bool = enc.putBool(&out, field: ", &out, &pos)
        } else if tk == 2 {
            CodableSynth.putStr("        let _p", &out, &pos)
            CodableSynth.putU32(tag, &out, &pos)
            CodableSynth.putStr(": bool = enc.putSInt64(&out, field: ", &out, &pos)
        } else if tk == 4 {
            CodableSynth.putStr("        let _p", &out, &pos)
            CodableSynth.putU32(tag, &out, &pos)
            CodableSynth.putStr(": bool = enc.putBytes(&out, field: ", &out, &pos)
        } else {
            CodableSynth.putStr("        let _p", &out, &pos)
            CodableSynth.putU32(tag, &out, &pos)
            CodableSynth.putStr(": bool = enc.putVarint(&out, field: ", &out, &pos)
        }
        CodableSynth.putU32(tag, &out, &pos)
        CodableSynth.putStr(", self.", &out, &pos)
        CodableSynth.putTok(src, fTok, &out, &pos)
        if tk == 3 {
            CodableSynth.putStr(" as u64", &out, &pos)
        }
        else if tk == 2 {
            CodableSynth.putStr(" as i64", &out, &pos)
        }
        CodableSynth.putStr(")\n", &out, &pos)
    }

    private static fun emitStructCodecs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, structTok: u64,
        _ fNodes: Span<u32>, _ fTags: Span<u32>, fCount: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        CodableSynth.putStr("extend ", &out, &pos)
        CodableSynth.putTok(src, structTok, &out, &pos)
        CodableSynth.putStr(" {\n    pub fun encodeJson(enc: inout JSONEncoder) {\n        enc.beginObject()\n", &out, &pos)
        for i in 0..fCount {
            let fn0: u32 = fNodes[i]
            let fTok: u64 = tokens[AstArena.nodeToken(ast, fn0) as usize]
            let tk: u32 = CodableSynth.fieldTypeKind(src, tokens, ast, typeNode: AstArena.nodeA(ast, fn0))
            CodableSynth.emitJsonEncodeField(src, fTok: fTok, tk: tk, &out, &pos)
        }
        CodableSynth.putStr("        enc.endObject()\n    }\n\n    pub fun encodeProto(out: inout Span<u8>) -> usize {\n        var enc: ProtoEncoder = ProtoEncoder.begin()\n", &out, &pos)
        for i in 0..fCount {
            let fn0: u32 = fNodes[i]
            let fTok: u64 = tokens[AstArena.nodeToken(ast, fn0) as usize]
            let tk: u32 = CodableSynth.fieldTypeKind(src, tokens, ast, typeNode: AstArena.nodeA(ast, fn0))
            CodableSynth.emitProtoEncodeField(src, fTok: fTok, tag: fTags[i], tk: tk, &out, &pos)
        }
        CodableSynth.putStr("        enc.overflowed ? 0 : enc.pos\n    }\n}\n", &out, &pos)
    }

    /// Synthesizes all `@derive(Codable)` structs in `moduleRoot`.
    /// Sets `stats[0]` = synthesized struct count, `stats[1]` = duplicate-tag error count (`0` = valid).
    pub static fun synthesizeModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32,
        out: inout Span<u8>, pos: inout Span<usize>, stats: inout Span<u32>
    ) {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        var fNodes = Span<u32>(stack: 64)
        var fTags = Span<u32>(stack: 64)
        var fCnt = Span<usize>(stack: 1)
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) != AstKind.structDeclaration() {
                continue
            }
            if (AstArena.nodeAux(ast, d) & 0x4000) == 0 {
                continue
            }
            if !CodableSynth.collectStructFields(ast, extra, structNode: d, &fNodes, &fTags, &fCnt) {
                stats[1] +%= 1
                continue
            }
            let stTok = AstArena.nodeToken(ast, d) as usize
            if stTok < tokens.count {
                CodableSynth.emitStructCodecs(src, tokens, ast, structTok: tokens[stTok], fNodes, fTags, fCount: fCnt[0], &out, &pos)
                stats[0] +%= 1
            }
        }
    }
}

test "CodableSynth parses @derive(Codable) + @field(N), synthesizes JSON+Proto codecs and rejects duplicate tags" {
    let goodSrc: Span<u8> = b"mod m\n@derive(Codable)\npub struct User {\n    @field(1) pub let id: u64\n    @field(2) pub let active: bool\n    @field(7) pub let score: i64\n}\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(goodSrc, &toks, &scratch)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(goodSrc, toks[0..tn], &ast, &extra, &st)
    expect(st[3] == 0)
    var out = Span<u8>(stack: 4096)
    var pos = Span<usize>(stack: 1)
    var stats = Span<u32>(stack: 2)
    CodableSynth.synthesizeModule(goodSrc, toks[0..tn], ast, extra, moduleRoot: root, &out, &pos, &stats)
    expect(stats[0] == 1 && stats[1] == 0 && pos[0] > 180)

    let dupSrc: Span<u8> = b"mod m\n@derive(Codable)\npub struct Bad {\n    @field(2) pub let a: u64\n    @field(2) pub let b: u64\n}\n"
    let tn2: usize = al_lex_tokenize(dupSrc, &toks, &scratch)
    let root2: u32 = AstModParser.parseModule(dupSrc, toks[0..tn2], &ast, &extra, &st)
    pos[0] = 0
    stats[0] = 0
    stats[1] = 0
    CodableSynth.synthesizeModule(dupSrc, toks[0..tn2], ast, extra, moduleRoot: root2, &out, &pos, &stats)
    expect(stats[0] == 0 && stats[1] == 1)
}
