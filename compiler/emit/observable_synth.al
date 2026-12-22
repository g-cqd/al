/// Formally verified `@derive(Observable)` + `@ObservationIgnored` synthesizer (`proven`).
///
/// Walks every `@derive(Observable)` struct (`aux & 0x8000 != 0`), excludes `@ObservationIgnored`
/// fields (`field aux & 0x0040 != 0`), rejects structs with `> 64` tracked fields fail-closed, and
/// emits zero-allocation `ObservationRegistrar` keyPath masks, tracked getters (`get_<field>`), and
/// equality early-cutoff mutating setters (`set_<field>`) for `var` fields.
proven mod compiler.emit.observable_synth

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.parser.cursor

/// Zero-reflection `@derive(Observable)` reactive property synthesizer (`proven`).
pub struct ObservableSynth {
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

    private static fun putCapTok(_ src: Span<u8>, _ tok: u64, out: inout Span<u8>, pos: inout Span<usize>) {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        for i in 0..len {
            if off +% i < src.count && pos[0] < out.count {
                let b: u8 = src[off +% i]
                out[pos[0]] = (i == 0 && b >= 'a' && b <= 'z') ? (b -% 32) : b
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

    /// Returns `true` when the field's type token is a primitive scalar supporting `==` early-cutoff.
    pub static fun isEquatableScalar(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        guard typeNode != 0 else {
            return false
        }
        let ti = AstArena.nodeToken(ast, typeNode) as usize
        guard ti < tokens.count else {
            return false
        }
        let tk: u64 = tokens[ti]
        AstArena.tokenMatches(src, tk, b"bool")
            || AstArena.tokenMatches(src, tk, b"u64")
            || AstArena.tokenMatches(src, tk, b"u32")
            || AstArena.tokenMatches(src, tk, b"i64")
            || AstArena.tokenMatches(src, tk, b"i32")
            || AstArena.tokenMatches(src, tk, b"usize")
            || AstArena.tokenMatches(src, tk, b"f32")
            || AstArena.tokenMatches(src, tk, b"f64")
    }

    private static fun collectTrackedFields(
        _ ast: Span<u32>, _ extra: Span<u32>, structNode: u32,
        fieldNodes: inout Span<u32>, outCount: inout Span<usize>
    ) -> bool {
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        var n: usize = 0
        for i in 0..mCnt {
            if mOff +% i >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% i]
            if AstArena.nodeKind(ast, m) != AstKind.fieldDeclaration() {
                continue
            }
            if (AstArena.nodeAux(ast, m) & 64) != 0 {
                continue
            }
            guard n < 64 && n < fieldNodes.count else {
                return false
            }
            fieldNodes[n] = m
            n +%= 1
        }
        outCount[0] = n
        true
    }

    private static fun emitFieldAccessors(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, structTok: u64,
        fieldNode: u32, bitIdx: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let fTok: u64 = tokens[AstArena.nodeToken(ast, fieldNode) as usize]
        let tyNode: u32 = AstArena.nodeA(ast, fieldNode)
        let tyTokIdx = AstArena.nodeToken(ast, tyNode) as usize
        if tyNode == 0 || tyTokIdx >= tokens.count {
            return
        }
        let tyTok: u64 = tokens[tyTokIdx]
        let isVar: bool = (AstArena.nodeAux(ast, fieldNode) & 2) != 0

        ObservableSynth.putStr("    pub static fun keyPath", &out, &pos)
        ObservableSynth.putCapTok(src, fTok, &out, &pos)
        ObservableSynth.putStr("() -> u64 { (1 as u64) << ", &out, &pos)
        ObservableSynth.putU32(bitIdx, &out, &pos)
        ObservableSynth.putStr(" }\n", &out, &pos)

        ObservableSynth.putStr("    pub fun get", &out, &pos)
        ObservableSynth.putCapTok(src, fTok, &out, &pos)
        ObservableSynth.putStr("(registrar: inout ObservationRegistrar) -> ", &out, &pos)
        ObservableSynth.putTok(src, tyTok, &out, &pos)
        ObservableSynth.putStr(" {\n        registrar.access(fieldMask: ", &out, &pos)
        ObservableSynth.putTok(src, structTok, &out, &pos)
        ObservableSynth.putStr(".keyPath", &out, &pos)
        ObservableSynth.putCapTok(src, fTok, &out, &pos)
        ObservableSynth.putStr("())\n        self.", &out, &pos)
        ObservableSynth.putTok(src, fTok, &out, &pos)
        ObservableSynth.putStr("\n    }\n", &out, &pos)

        if !isVar {
            return
        }
        ObservableSynth.putStr("    pub mutating fun set", &out, &pos)
        ObservableSynth.putCapTok(src, fTok, &out, &pos)
        ObservableSynth.putStr("(_ newValue: ", &out, &pos)
        ObservableSynth.putTok(src, tyTok, &out, &pos)
        ObservableSynth.putStr(", registrar: inout ObservationRegistrar) {\n", &out, &pos)
        if ObservableSynth.isEquatableScalar(src, tokens, ast, typeNode: tyNode) {
            ObservableSynth.putStr("        if self.", &out, &pos)
            ObservableSynth.putTok(src, fTok, &out, &pos)
            ObservableSynth.putStr(" == newValue { return }\n", &out, &pos)
        }
        ObservableSynth.putStr("        let mask: u64 = ", &out, &pos)
        ObservableSynth.putTok(src, structTok, &out, &pos)
        ObservableSynth.putStr(".keyPath", &out, &pos)
        ObservableSynth.putCapTok(src, fTok, &out, &pos)
        ObservableSynth.putStr("()\n        registrar.willSet(fieldMask: mask)\n        self.", &out, &pos)
        ObservableSynth.putTok(src, fTok, &out, &pos)
        ObservableSynth.putStr(" = newValue\n        registrar.didSet(fieldMask: mask)\n    }\n", &out, &pos)
    }

    private static fun emitStructObservable(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, structTok: u64,
        _ fNodes: Span<u32>, fCount: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        ObservableSynth.putStr("extend ", &out, &pos)
        ObservableSynth.putTok(src, structTok, &out, &pos)
        ObservableSynth.putStr(" {\n    pub static fun trackedFieldCount() -> usize { ", &out, &pos)
        ObservableSynth.putU32(fCount as u32, &out, &pos)
        ObservableSynth.putStr(" }\n", &out, &pos)
        for i in 0..fCount {
            ObservableSynth.emitFieldAccessors(src, tokens, ast, structTok: structTok, fieldNode: fNodes[i], bitIdx: i as u32, &out, &pos)
        }
        ObservableSynth.putStr("}\n", &out, &pos)
    }

    /// Synthesizes all `@derive(Observable)` structs in `moduleRoot`.
    /// Increments `stats[0]` per synthesized struct and `stats[1]` per error (`> 64` tracked fields).
    pub static fun synthesizeModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32,
        out: inout Span<u8>, pos: inout Span<usize>, stats: inout Span<u32>
    ) {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        var fNodes = Span<u32>(stack: 64)
        var fCnt = Span<usize>(stack: 1)
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) != AstKind.structDeclaration() {
                continue
            }
            if (AstArena.nodeAux(ast, d) & 0x8000) == 0 {
                continue
            }
            if !ObservableSynth.collectTrackedFields(ast, extra, structNode: d, &fNodes, &fCnt) {
                stats[1] +%= 1
                continue
            }
            let stTok = AstArena.nodeToken(ast, d) as usize
            if stTok < tokens.count {
                ObservableSynth.emitStructObservable(src, tokens, ast, structTok: tokens[stTok], fNodes, fCount: fCnt[0], &out, &pos)
                stats[0] +%= 1
            }
        }
    }
}

test "ObservableSynth handles @derive(Observable), @ObservationIgnored & multi-derive @derive(Codable, Observable)" {
    let src: Span<u8> = b"mod m\n@derive(Codable, Observable)\npub struct CounterModel {\n    pub var count: i64\n    pub let id: u64\n    @ObservationIgnored var scratch: u64\n}\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    expect(st[3] == 0)
    var out = Span<u8>(stack: 4096)
    var pos = Span<usize>(stack: 1)
    var stats = Span<u32>(stack: 2)
    ObservableSynth.synthesizeModule(src, toks[0..tn], ast, extra, moduleRoot: root, &out, &pos, &stats)
    expect(stats[0] == 1 && stats[1] == 0 && pos[0] > 300)
}
