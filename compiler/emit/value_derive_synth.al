/// Formally verified `@derive(Equatable)` & `@derive(Hashable)` compiler synthesizer (`proven`).
///
/// Walks `@derive(Equatable)` (`aux & 0x1000`) and `@derive(Hashable)` (`aux & 0x2000`) structs and
/// emits zero-reflection `extend <Struct>` methods:
/// - `pub operator fun ==(self, _ other: <Struct>) -> bool` (field-by-field equality; `!=` derived automatically)
/// - `pub fun hash(into hasher: inout Hasher)` (type-exact `Hasher.combine*` calls; nested structs delegate `.hash(into: &hasher)`)
proven mod compiler.emit.value_derive_synth

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.parser.cursor

/// Zero-reflection `@derive(Equatable)` & `@derive(Hashable)` synthesizer (`proven`).
pub struct ValueDeriveSynth {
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

    private static fun collectFields(_ ast: Span<u32>, _ extra: Span<u32>, structNode: u32, fieldNodes: inout Span<u32>) -> usize {
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        var n: usize = 0
        for i in 0..mCnt {
            if mOff +% i >= extra.count || n >= fieldNodes.count {
                break
            }
            let m: u32 = extra[mOff +% i]
            if AstArena.nodeKind(ast, m) == AstKind.fieldDeclaration() {
                fieldNodes[n] = m
                n +%= 1
            }
        }
        n
    }

    /// Classifies a field type for `Hasher.combine*` dispatch (`1=u8`, `2=u32/u16`, `3=u64`, `4=usize`, `5=i32/i8/i16`, `6=i64`, `7=bool`, `8=Span`, `0=nested Hashable`).
    pub static fun hashFieldKind(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 8
    } {
        guard typeNode != 0 else {
            return 0
        }
        let ti = AstArena.nodeToken(ast, typeNode) as usize
        guard ti < tokens.count else {
            return 0
        }
        let tk: u64 = tokens[ti]
        if AstArena.tokenMatches(src, tk, b"u8") {
            return 1
        }
        if AstArena.tokenMatches(src, tk, b"u32") || AstArena.tokenMatches(src, tk, b"u16") {
            return 2
        }
        if AstArena.tokenMatches(src, tk, b"u64") {
            return 3
        }
        if AstArena.tokenMatches(src, tk, b"usize") {
            return 4
        }
        if AstArena.tokenMatches(src, tk, b"i32") || AstArena.tokenMatches(src, tk, b"i16") || AstArena.tokenMatches(src, tk, b"i8") {
            return 5
        }
        if AstArena.tokenMatches(src, tk, b"i64") {
            return 6
        }
        if AstArena.tokenMatches(src, tk, b"bool") {
            return 7
        }
        if AstArena.tokenMatches(src, tk, b"Span") {
            return 8
        }
        0
    }

    private static fun emitEquatable(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, structTok: u64,
        _ fNodes: Span<u32>, fCount: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        ValueDeriveSynth.putStr("extend ", &out, &pos)
        ValueDeriveSynth.putTok(src, structTok, &out, &pos)
        ValueDeriveSynth.putStr(" {\n    pub operator fun ==(self, _ other: ", &out, &pos)
        ValueDeriveSynth.putTok(src, structTok, &out, &pos)
        ValueDeriveSynth.putStr(") -> bool {\n        ", &out, &pos)
        if fCount == 0 {
            ValueDeriveSynth.putStr("true", &out, &pos)
        } else {
            for i in 0..fCount {
                let fTok: u64 = tokens[AstArena.nodeToken(ast, fNodes[i]) as usize]
                if i > 0 {
                    ValueDeriveSynth.putStr(" && ", &out, &pos)
                }
                ValueDeriveSynth.putStr("self.", &out, &pos)
                ValueDeriveSynth.putTok(src, fTok, &out, &pos)
                ValueDeriveSynth.putStr(" == other.", &out, &pos)
                ValueDeriveSynth.putTok(src, fTok, &out, &pos)
            }
        }
        ValueDeriveSynth.putStr("\n    }\n}\n", &out, &pos)
    }

    private static fun emitHashField(
        _ src: Span<u8>, fTok: u64, hk: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        switch hk {
            case 1 { ValueDeriveSynth.putStr("        hasher.combineU8(self.", &out, &pos) }
            case 2 { ValueDeriveSynth.putStr("        hasher.combineU32(self.", &out, &pos) }
            case 3 { ValueDeriveSynth.putStr("        hasher.combineU64(self.", &out, &pos) }
            case 4 { ValueDeriveSynth.putStr("        hasher.combineUsize(self.", &out, &pos) }
            case 5 { ValueDeriveSynth.putStr("        hasher.combineI32(self.", &out, &pos) }
            case 6 { ValueDeriveSynth.putStr("        hasher.combineI64(self.", &out, &pos) }
            case 7 { ValueDeriveSynth.putStr("        hasher.combineBool(self.", &out, &pos) }
            case 8 { ValueDeriveSynth.putStr("        hasher.combineBytes(self.", &out, &pos) }
            default {
                ValueDeriveSynth.putStr("        self.", &out, &pos)
                ValueDeriveSynth.putTok(src, fTok, &out, &pos)
                ValueDeriveSynth.putStr(".hash(into: &hasher)\n", &out, &pos)
                return
            }
        }
        ValueDeriveSynth.putTok(src, fTok, &out, &pos)
        if hk == 2 {
            ValueDeriveSynth.putStr(" as u32", &out, &pos)
        }
        else if hk == 5 {
            ValueDeriveSynth.putStr(" as i32", &out, &pos)
        }
        ValueDeriveSynth.putStr(")\n", &out, &pos)
    }

    private static fun emitHashable(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, structTok: u64,
        _ fNodes: Span<u32>, fCount: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        ValueDeriveSynth.putStr("extend ", &out, &pos)
        ValueDeriveSynth.putTok(src, structTok, &out, &pos)
        ValueDeriveSynth.putStr(" {\n    pub fun hash(into hasher: inout Hasher) {\n", &out, &pos)
        for i in 0..fCount {
            let fn0: u32 = fNodes[i]
            let fTok: u64 = tokens[AstArena.nodeToken(ast, fn0) as usize]
            let hk: u32 = ValueDeriveSynth.hashFieldKind(src, tokens, ast, typeNode: AstArena.nodeA(ast, fn0))
            ValueDeriveSynth.emitHashField(src, fTok: fTok, hk: hk, &out, &pos)
        }
        ValueDeriveSynth.putStr("    }\n}\n", &out, &pos)
    }

    /// Synthesizes `@derive(Equatable)` (`wantEq`) and/or `@derive(Hashable)` (`wantHash`) for structs in `moduleRoot`.
    /// Increments `stats[0]` for each synthesized Equatable and `stats[1]` for each synthesized Hashable.
    pub static fun synthesizeModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32,
        wantEq: bool, wantHash: bool, out: inout Span<u8>, pos: inout Span<usize>, stats: inout Span<u32>
    ) {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        var fNodes = Span<u32>(stack: 64)
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) != AstKind.structDeclaration() {
                continue
            }
            let aux: u32 = AstArena.nodeAux(ast, d)
            let doEq: bool = wantEq && (aux & 0x1000) != 0
            let doHash: bool = wantHash && (aux & 0x2000) != 0
            if !doEq && !doHash {
                continue
            }
            let stTok = AstArena.nodeToken(ast, d) as usize
            if stTok >= tokens.count {
                continue
            }
            let fc: usize = ValueDeriveSynth.collectFields(ast, extra, structNode: d, &fNodes)
            if doEq {
                ValueDeriveSynth.emitEquatable(src, tokens, ast, structTok: tokens[stTok], fNodes, fCount: fc, &out, &pos)
                stats[0] +%= 1
            }
            if doHash {
                ValueDeriveSynth.emitHashable(src, tokens, ast, structTok: tokens[stTok], fNodes, fCount: fc, &out, &pos)
                stats[1] +%= 1
            }
        }
    }
}

test "ValueDeriveSynth synthesizes @derive(Equatable, Hashable) operator == and Hasher.combine methods" {
    let src: Span<u8> = b"mod m\n@derive(Equatable, Hashable)\npub struct Point {\n    pub let x: i64\n    pub let y: u32\n    pub let ok: bool\n}\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    expect(root != 0 && st[3] == 0)
    var out = Span<u8>(stack: 2048)
    var pos = Span<usize>(stack: 1)
    var stats = Span<u32>(stack: 2)
    ValueDeriveSynth.synthesizeModule(src, toks[0..tn], ast, extra, moduleRoot: root, wantEq: true, wantHash: true, &out, &pos, &stats)
    expect(stats[0] == 1 && stats[1] == 1 && pos[0] > 160)
}
