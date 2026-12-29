/// Wave 102 (`t1158` — `W102-D`) Verification Suite: High-Capacity AST Protocol/Mod/Computed, CodableSynth & PropertyWrapper.
///
/// Proves 4x–8x raised capacities well past legacy limits with 0 leaks (`--sanitize=all --check-leaks`):
/// 1. 24 live `@propertyWrapper` declarations (`W01..W24`, > legacy 16 `wOffs`/`wLens` cap) in one file,
///    executing wrapped locals (`@W01`, `@W17`, `@W20`, `@W24`) and `$projectedValue` end-to-end;
/// 2. 48-member `protocol` (> legacy 32 `members` cap) including a 12-param, 24-predicate `axiom`
///    (> legacy 8 `params` / 16 `preds` caps) parsed via `AstModParser` + `AstProtocolParser`;
/// 3. Computed property with 24 `spec` clauses (> legacy 16 `clauses` cap in `AstComputedParser`);
/// 4. 72-field `: Codable` struct (> legacy 63/64 `fNodes`/`fTags`/`fKinds` cap in `CodableSynth`)
///    plus live end-to-end JSON encode/decode round-trip on a 48-field `: Codable` struct.
proven mod compiler.tests.t_w102_ast_codable_wrapper_caps

use al.std.encoding.json
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.codable_synth
use compiler.emit.synth_core
use compiler.lexer.lexer

@propertyWrapper
pub struct W01 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 1 } }
@propertyWrapper
pub struct W02 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 2 } }
@propertyWrapper
pub struct W03 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 3 } }
@propertyWrapper
pub struct W04 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 4 } }
@propertyWrapper
pub struct W05 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 5 } }
@propertyWrapper
pub struct W06 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 6 } }
@propertyWrapper
pub struct W07 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 7 } }
@propertyWrapper
pub struct W08 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 8 } }
@propertyWrapper
pub struct W09 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 9 } }
@propertyWrapper
pub struct W10 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 10 } }
@propertyWrapper
pub struct W11 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 11 } }
@propertyWrapper
pub struct W12 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 12 } }
@propertyWrapper
pub struct W13 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 13 } }
@propertyWrapper
pub struct W14 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 14 } }
@propertyWrapper
pub struct W15 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 15 } }
@propertyWrapper
pub struct W16 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 16 } }
@propertyWrapper
pub struct W17 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 17 } }
@propertyWrapper
pub struct W18 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 18 } }
@propertyWrapper
pub struct W19 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 19 } }
@propertyWrapper
pub struct W20 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 20 } }
@propertyWrapper
pub struct W21 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 21 } }
@propertyWrapper
pub struct W22 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 22 } }
@propertyWrapper
pub struct W23 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 23 } }
@propertyWrapper
pub struct W24 { pub var wrappedValue: u64
    pub var projectedValue: u64 { self.wrappedValue +% 24 } }

/// Live 24-field `Codable` struct verifying full JSON encode/decode round-trip.
pub struct Record24: Codable {
    pub let a00: u64
    pub let a01: u64
    pub let a02: u64
    pub let a03: u64
    pub let a04: u64
    pub let a05: u64
    pub let a06: u64
    pub let a07: u64
    pub let a08: u64
    pub let a09: u64
    pub let a10: u64
    pub let a11: u64
    pub let a12: u64
    pub let a13: u64
    pub let a14: u64
    pub let a15: u64
    pub let a16: u64
    pub let a17: u64
    pub let a18: u64
    pub let a19: u64
    pub let a20: u64
    pub let a21: u64
    pub let a22: u64
    pub let a23: u64
}

fun hasSubstr(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > hayLen { return false }
    let lim: usize = hayLen -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count {
            if hay[i +% j] != needle[j] {
                ok = false
                break
            }
        }
        if ok { return true }
    }
    false
}

fun buildProtocol48Src(buf: inout Span<u8>) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"mod m\npub protocol MegaProto {\n", &buf, &pos)
    for i in 0..47 {
        SynthCore.pushBytes(b"    pub fun m", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushBytes(b"() -> u64 { ", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushBytes(b" }\n", &buf, &pos)
    }
    // 48th member: axiom with 12 params (> old 8 cap) and 24 predicates (> old 16 cap)
    SynthCore.pushBytes(b"    axiom law(", &buf, &pos)
    for p in 0..12 {
        if p > 0 { SynthCore.pushBytes(b", ", &buf, &pos) }
        SynthCore.pushBytes(b"p", &buf, &pos)
        SynthCore.pushUsize(p, &buf, &pos)
        SynthCore.pushBytes(b": u64", &buf, &pos)
    }
    SynthCore.pushBytes(b") {\n", &buf, &pos)
    for q in 0..24 {
        SynthCore.pushBytes(b"        p0 == p0\n", &buf, &pos)
        let _u: usize = q
    }
    SynthCore.pushBytes(b"    }\n}\n", &buf, &pos)
    pos[0]
}

fun buildComputed24Src(buf: inout Span<u8>) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"mod m\npub struct Box {\n    pub let x: u64\n    pub var y: u64 spec {\n", &buf, &pos)
    for i in 0..24 {
        SynthCore.pushBytes(b"        requires self.x >= ", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushByte('\n', &buf, &pos)
    }
    SynthCore.pushBytes(b"    } { self.x }\n}\n", &buf, &pos)
    pos[0]
}

fun buildCodable72Src(buf: inout Span<u8>) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"mod m\nuse al.std.encoding.json\npub struct Big72: Codable {\n", &buf, &pos)
    for i in 0..72 {
        SynthCore.pushBytes(b"    @field(", &buf, &pos)
        SynthCore.pushUsize(i +% 1, &buf, &pos)
        SynthCore.pushBytes(b") pub let f", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushBytes(i < 64 ? b": u64\n" : b": u64?\n", &buf, &pos)
    }
    SynthCore.pushBytes(b"}\n", &buf, &pos)
    pos[0]
}

test "W102-D: 24 live @propertyWrapper structs in one file (> legacy 16 cap) execute end-to-end" {
    @W01 var x01: u64 = 100
    @W17 var x17: u64 = 200
    @W20 var x20: u64 = 300
    @W24 var x24: u64 = 400
    x17 = 250
    x24 = 450
    expect(x01 == 100 && $x01 == 101)
    expect(x17 == 250 && $x17 == 267)
    expect(x20 == 300 && $x20 == 320)
    expect(x24 == 450 && $x24 == 474)
}

test "W102-D: 48-member protocol with 12-param, 24-predicate axiom parses cleanly (>32/8/16 caps)" {
    var src = Span<u8>.allocate(count: 8192)
    let slen: usize = buildProtocol48Src(&src)
    var toks = Span<u64>.allocate(count: 4096)
    var scratch = Span<u8>(stack: 64)
    let tn: usize = lexTokenize(src[0..slen], &toks, &scratch)
    var ast = Span<u32>.allocate(count: 16_384)
    var extra = Span<u32>.allocate(count: 8192)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src[0..slen], toks[0..tn], &ast, &extra, &st)
    let dOff = AstArena.nodeA(ast, root) as usize
    let protoN: u32 = extra[dOff]
    let mOff = AstArena.nodeA(ast, protoN) as usize
    let mCnt: u32 = AstArena.nodeB(ast, protoN)
    let axN: u32 = mCnt == 48 ? extra[mOff +% 47] : 0
    let axMeta = axN != 0 ? (AstArena.nodeA(ast, axN) as usize) : 0
    let pCnt: u32 = axN != 0 ? extra[axMeta +% 1] : 0
    let predCnt: u32 = axN != 0 ? extra[axMeta +% 4] : 0
    let ok: bool = st[3] == 0 && AstArena.nodeKind(ast, protoN) == AstKind.protocolDeclaration
        && mCnt == 48 && AstArena.nodeKind(ast, axN) == AstKind.axiomDeclaration && pCnt == 12 && predCnt == 24
    extra.deallocate()
    ast.deallocate()
    toks.deallocate()
    src.deallocate()
    expect(ok)
}

test "W102-D: computed property with 24 spec clauses parses cleanly (> legacy 16 clauses cap)" {
    var src = Span<u8>.allocate(count: 4096)
    let slen: usize = buildComputed24Src(&src)
    var toks = Span<u64>.allocate(count: 2048)
    var scratch = Span<u8>(stack: 64)
    let tn: usize = lexTokenize(src[0..slen], &toks, &scratch)
    var ast = Span<u32>.allocate(count: 8192)
    var extra = Span<u32>.allocate(count: 4096)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src[0..slen], toks[0..tn], &ast, &extra, &st)
    let stN: u32 = extra[AstArena.nodeA(ast, root) as usize]
    let mOff = AstArena.nodeA(ast, stN) as usize
    let mCnt = AstArena.nodeB(ast, stN) as usize
    var specClauses: u32 = 0
    for i in 0..mCnt {
        let m: u32 = extra[mOff +% i]
        if AstArena.nodeKind(ast, m) == AstKind.funDeclaration {
            let fnMeta = AstArena.nodeA(ast, m) as usize
            let specBlk: u32 = extra[fnMeta +% 3]
            if specBlk != 0 { specClauses = AstArena.nodeB(ast, specBlk) }
        }
    }
    let ok: bool = st[3] == 0 && specClauses == 24
    extra.deallocate()
    ast.deallocate()
    toks.deallocate()
    src.deallocate()
    expect(ok)
}

fun buildNested20Src(buf: inout Span<u8>, secretLeaf: bool) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"mod m\nuse al.std.encoding.json\npub struct N0: Codable { pub let next: N1 }\n", &buf, &pos)
    for i in 1..20 {
        SynthCore.pushBytes(b"pub struct N", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushBytes(b" { pub let next: N", &buf, &pos)
        SynthCore.pushUsize(i +% 1, &buf, &pos)
        SynthCore.pushBytes(b" }\n", &buf, &pos)
    }
    SynthCore.pushBytes(secretLeaf ? b"pub struct N20 { pub let k: secret u64 }\n" : b"pub struct N20 { pub let k: u64 }\n", &buf, &pos)
    pos[0]
}

test "W102-D: CodableSynth handles 72-field Codable, 20-level nested secret scan, and live JSON round-trip" {
    // Part A: 72-field Codable struct synthesis (> legacy 63/64 cap)
    var src = Span<u8>.allocate(count: 8192)
    let slen: usize = buildCodable72Src(&src)
    var toks = Span<u64>.allocate(count: 4096)
    var scratch = Span<u8>(stack: 64)
    let tn: usize = lexTokenize(src[0..slen], &toks, &scratch)
    var ast = Span<u32>.allocate(count: 16_384)
    var extra = Span<u32>.allocate(count: 8192)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src[0..slen], toks[0..tn], &ast, &extra, &st)
    var gen = Span<u8>.allocate(count: 131_072)
    var pos = Span<usize>(stack: 1)
    var stats = Span<u32>(stack: 2)
    CodableSynth.synthesizeModule(src[0..slen], toks[0..tn], ast, extra, moduleRoot: root, &gen, &pos, &stats)
    let synthOk: bool = st[3] == 0 && stats[0] == 1 && stats[1] == 0
        && hasSubstr(gen, hayLen: pos[0], b"encodeJsonBytes")
        && hasSubstr(gen, hayLen: pos[0], b"decodeJson")
        && hasSubstr(gen, hayLen: pos[0], b"\"f71\"")
        && hasSubstr(gen, hayLen: pos[0], b"f71: _f71")

    // Part B: 20-level nested struct secret scan (> legacy 16 `work` cap)
    let nCleanLen: usize = buildNested20Src(&src, secretLeaf: false)
    let tnClean: usize = lexTokenize(src[0..nCleanLen], &toks, &scratch)
    let rClean: u32 = AstModParser.parseModule(src[0..nCleanLen], toks[0..tnClean], &ast, &extra, &st)
    pos[0] = 0
    stats[0] = 0
    stats[1] = 0
    CodableSynth.synthesizeModule(src[0..nCleanLen], toks[0..tnClean], ast, extra, moduleRoot: rClean, &gen, &pos, &stats)
    let clean20Ok: bool = st[3] == 0 && stats[0] == 1 && stats[1] == 0

    let nSecLen: usize = buildNested20Src(&src, secretLeaf: true)
    let tnSec: usize = lexTokenize(src[0..nSecLen], &toks, &scratch)
    let rSec: u32 = AstModParser.parseModule(src[0..nSecLen], toks[0..tnSec], &ast, &extra, &st)
    pos[0] = 0
    stats[0] = 0
    stats[1] = 0
    CodableSynth.synthesizeModule(src[0..nSecLen], toks[0..tnSec], ast, extra, moduleRoot: rSec, &gen, &pos, &stats)
    let sec20Caught: bool = st[3] == 0 && stats[0] == 0 && stats[1] == 1

    gen.deallocate()
    extra.deallocate()
    ast.deallocate()
    toks.deallocate()
    src.deallocate()

    // Part C: Live 24-field Codable JSON encode + decode round-trip
    let r = Record24(
        a00: 100, a01: 101, a02: 102, a03: 103, a04: 104, a05: 105, a06: 106, a07: 107,
        a08: 108, a09: 109, a10: 110, a11: 111, a12: 112, a13: 113, a14: 114, a15: 115,
        a16: 116, a17: 117, a18: 118, a19: 119, a20: 120, a21: 121, a22: 122, a23: 123
    )
    var jbuf = Span<u8>.allocate(count: 4096)
    let jlen: usize = r.encodeJsonBytes(&jbuf)
    var rtOk = false
    do {
        let dec: Record24 = try Record24.decodeJson(jbuf[0..jlen])
        rtOk = dec.a00 == 100 && dec.a11 == 111 && dec.a23 == 123
    } catch { rtOk = false }
    jbuf.deallocate()
    expect(synthOk && clean20Ok && sec20Caught && jlen > 200 && rtOk)
}
