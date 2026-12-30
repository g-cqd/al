/// Ground-truth oracle test suite for `al.std.formal.lean4.ndjson_stream` (Slice L6 / `t1293`).
///
/// Verifies:
/// 1. Real `lean4export 3.1.0` streams (all `in`/`il`/`ie` kinds incl. `mdata` transparent alias,
///    `10^20` `BigNat` `natVal`, valid UTF-16 surrogate pair `\ud83d\ude80`, key-order flexibility).
/// 2. All 6 declaration kinds (`axiom`, `def` w/ `hints`/`safety`, `opaque`, `thm`, `quot`, `inductive`).
/// 3. `lean4export 3.0.0` legacy array-wrapped `"def":[...]` / `"inductiveVals"` compatibility.
/// 4. Multi-chunk streaming across 64B SIMD `movemask64` boundaries (chunk sizes `7`, `63`, `64`, `65`).
/// 5. All 10+ adversarial malformed cases failing closed with `0` leaks under `--sanitize=all --check-leaks`.
proven mod tests.lean4_ndjson_stream_oracle

use al.std.formal.lean4.arena
use al.std.formal.lean4.levels
use al.std.formal.lean4.ndjson_stream

/// Helper running `feedAll` on `doc` and returning `(ok ? 0 : wire.errorCode)`.
pub struct RejectProbe: Sendable {
    pub static fun checkReject(_ doc: Span<u8>) -> u32 {
        var names = NameTable.create()
        var levels = LevelArena(capacity: 128)
        var exprs = ExprArena.create()
        var decls = DeclTable.create()
        var wire = NdjsonWire.create()
        let ok = NdjsonStream.feedAll(&wire, &names, &levels, &exprs, &decls, doc)
        let rc: u32 = ok ? 0 : (wire.errorCode != 0 ? wire.errorCode : 99)
        names.deallocate()
        levels.deallocate()
        exprs.deallocate()
        decls.deallocate()
        wire.deallocate()
        rc
    }
}

test "1. Real lean4export 3.1.0: meta, names, levels, all 11 exprs + mdata + 10^20 BigNat + emoji surrogate pair + key order" {
    var names = NameTable.create()
    var levels = LevelArena(capacity: 256)
    var exprs = ExprArena.create()
    var decls = DeclTable.create()
    var wire = NdjsonWire.create()
    let doc: Span<u8> = b"{\"meta\":{\"exporter\":{\"name\":\"lean4export\",\"version\":\"3.1.0\"},\"format\":{\"version\":\"3.1.0\"}}}\n{\"str\":{\"pre\":0,\"str\":\"Nat\"},\"in\":1}\n{\"in\":2,\"num\":{\"pre\":1,\"i\":42}}\n{\"in\":3,\"str\":{\"pre\":0,\"str\":\"u\"}}\n{\"succ\":0,\"il\":1}\n{\"il\":2,\"param\":3}\n{\"il\":3,\"max\":[1,2]}\n{\"il\":4,\"imax\":[2,1]}\n{\"ie\":0,\"bvar\":0}\n{\"sort\":2,\"ie\":1}\n{\"ie\":2,\"const\":{\"name\":1,\"us\":[1,2]}}\n{\"ie\":3,\"app\":{\"fn\":2,\"arg\":0}}\n{\"ie\":4,\"lam\":{\"name\":3,\"type\":1,\"body\":3,\"binderInfo\":\"default\"}}\n{\"ie\":5,\"forallE\":{\"name\":3,\"type\":1,\"body\":3,\"binderInfo\":\"implicit\"}}\n{\"ie\":6,\"letE\":{\"name\":3,\"type\":1,\"value\":2,\"body\":0,\"nondep\":false}}\n{\"ie\":7,\"proj\":{\"typeName\":1,\"idx\":0,\"struct\":2}}\n{\"ie\":8,\"natVal\":\"100000000000000000000\"}\n{\"ie\":9,\"strVal\":\"A\\ud83d\\ude80B\"}\n{\"ie\":10,\"mdata\":{\"expr\":9,\"data\":{\"k\":\"v\"}}}\n"
    let ok = NdjsonStream.feedAll(&wire, &names, &levels, &exprs, &decls, doc)
    expect(ok && wire.errorCode == 0 && wire.formatMajor == 3 && wire.formatMinor == 1)
    expect(names.count() == 4 && names.kind(2) == 2 && names.numValue(2) == 42)
    expect(wire.wireExprCount() == 11)
    // Sort with level param `u` sets hasLevelParam
    expect(ExprHandle.tag(wire.wireExpr(1)) == ExprHandle.tagSort && ExprHandle.hasLevelParam(wire.wireExpr(1)))
    // Const carries 2 levels & hasLevelParam
    expect(ExprHandle.tag(wire.wireExpr(2)) == ExprHandle.tagConst && exprs.constLevelCount(wire.wireExpr(2)) == 2 && ExprHandle.hasLevelParam(wire.wireExpr(2)))
    // App/Lam/ForallE/LetE/Proj tags & looseBVarRange
    expect(ExprHandle.tag(wire.wireExpr(3)) == ExprHandle.tagApp && ExprHandle.looseBVarRange(wire.wireExpr(3)) == 1)
    expect(ExprHandle.tag(wire.wireExpr(4)) == ExprHandle.tagLam && ExprHandle.looseBVarRange(wire.wireExpr(4)) == 0)
    expect(ExprHandle.tag(wire.wireExpr(5)) == ExprHandle.tagForallE && ExprHandle.tag(wire.wireExpr(6)) == ExprHandle.tagLetE)
    expect(ExprHandle.tag(wire.wireExpr(7)) == ExprHandle.tagProj)
    // 10^20 BigNat > 2^64 -> 3 limbs, natToU64 == nil!
    let natId = exprs.payloadA(wire.wireExpr(8)) as u32
    expect(ExprHandle.tag(wire.wireExpr(8)) == ExprHandle.tagNatLit && wire.natLimbCount(natId) == 3 && wire.natToU64(natId) == nil)
    // Valid surrogate pair \ud83d\ude80 -> 4 UTF-8 bytes + 'A' + 'B' = 6 bytes!
    expect(ExprHandle.tag(wire.wireExpr(9)) == ExprHandle.tagStrLit && exprs.payloadB(wire.wireExpr(9)) == 6)
    // mdata transparently aliases wireExpr(9)!
    expect(wire.wireExpr(10) == wire.wireExpr(9))
    names.deallocate()
    levels.deallocate()
    exprs.deallocate()
    decls.deallocate()
    wire.deallocate()
}

test "2. All 6 declaration kinds (axiom, def+hints, opaque, thm, quot, inductive) + 3.0.0 array wrappers" {
    var names = NameTable.create()
    var levels = LevelArena(capacity: 256)
    var exprs = ExprArena.create()
    var decls = DeclTable.create()
    var wire = NdjsonWire.create()
    let doc: Span<u8> = b"{\"meta\":{\"format\":{\"version\":\"3.0.0\"}}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"u\"}}\n{\"in\":2,\"str\":{\"pre\":0,\"str\":\"Ax\"}}\n{\"in\":3,\"str\":{\"pre\":0,\"str\":\"Def1\"}}\n{\"in\":4,\"str\":{\"pre\":0,\"str\":\"Op1\"}}\n{\"in\":5,\"str\":{\"pre\":0,\"str\":\"Thm1\"}}\n{\"in\":6,\"str\":{\"pre\":0,\"str\":\"Quot\"}}\n{\"in\":7,\"str\":{\"pre\":0,\"str\":\"Nat\"}}\n{\"in\":8,\"str\":{\"pre\":7,\"str\":\"zero\"}}\n{\"in\":9,\"str\":{\"pre\":7,\"str\":\"rec\"}}\n{\"il\":1,\"succ\":0}\n{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"sort\":1}\n{\"axiom\":{\"name\":2,\"levelParams\":[1],\"type\":0,\"isUnsafe\":false}}\n{\"def\":[{\"name\":3,\"levelParams\":[],\"type\":1,\"value\":0,\"hints\":{\"regular\":7},\"safety\":\"safe\",\"all\":[3]}]}\n{\"opaque\":{\"name\":4,\"levelParams\":[],\"type\":1,\"value\":0,\"isUnsafe\":false,\"all\":[4]}}\n{\"thm\":[{\"name\":5,\"levelParams\":[],\"type\":0,\"value\":0,\"all\":[5]}]}\n{\"quot\":{\"name\":6,\"levelParams\":[1],\"type\":1,\"kind\":\"lift\"}}\n{\"inductive\":{\"inductiveVals\":[{\"name\":7,\"levelParams\":[],\"type\":1,\"numParams\":0,\"numIndices\":0,\"all\":[7],\"ctors\":[8],\"numNested\":0,\"isRec\":true,\"isUnsafe\":false}],\"constructorVals\":[{\"name\":8,\"levelParams\":[],\"type\":1,\"induct\":7,\"cidx\":0,\"numParams\":0,\"numFields\":0,\"isUnsafe\":false}],\"recursorVals\":[{\"name\":9,\"levelParams\":[1],\"type\":1,\"all\":[7],\"numParams\":0,\"numIndices\":0,\"numMotives\":1,\"numMinors\":1,\"rules\":[],\"k\":false,\"isUnsafe\":false}]}}\n"
    let ok = NdjsonStream.feedAll(&wire, &names, &levels, &exprs, &decls, doc)
    expect(ok && wire.formatMajor == 3 && wire.formatMinor == 0 && decls.count() == 8)
    expect(decls.kindAt(0) == DeclKind.axiomDecl && decls.lpCountAt(0) == 1 && decls.lpAt(0, 0) == 1)
    expect(decls.kindAt(1) == DeclKind.defDecl && (decls.auxAAt(1) & 0xFFFF_FFFF) == 2 && (decls.auxAAt(1) >> 32) == 7)
    expect(decls.kindAt(2) == DeclKind.opaqueDecl && decls.kindAt(3) == DeclKind.thmDecl)
    expect(decls.kindAt(4) == DeclKind.quotDecl && decls.auxAAt(4) == 2)
    expect(decls.kindAt(5) == DeclKind.indType && decls.kindAt(6) == DeclKind.indCtor && decls.kindAt(7) == DeclKind.indRec)
    expect(decls.findByName(7) == 5 && decls.findByName(8) == 6 && decls.findByName(9) == 7)
    names.deallocate()
    levels.deallocate()
    exprs.deallocate()
    decls.deallocate()
    wire.deallocate()
}

test "3. Multi-chunk SIMD 64B streaming across arbitrary split boundaries (7, 63, 64, 65 bytes)" {
    let doc: Span<u8> = b"{\"meta\":{\"format\":{\"version\":\"3.1.0\"}}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"AlphaVeryLongIdentifierNameForSimd64ByteBoundaryTesting\"}}\n{\"in\":2,\"str\":{\"pre\":1,\"str\":\"BetaSegment\"}}\n{\"il\":1,\"succ\":0}\n{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"sort\":1}\n{\"def\":{\"name\":2,\"levelParams\":[],\"type\":1,\"value\":0,\"hints\":\"abbrev\",\"safety\":\"safe\",\"all\":[2]}}\n"
    let steps: Span<usize> = [7, 19, 63, 64, 65]
    for si in 0..steps.count {
        let step = steps[si]
        var names = NameTable.create()
        var levels = LevelArena(capacity: 128)
        var exprs = ExprArena.create()
        var decls = DeclTable.create()
        var wire = NdjsonWire.create()
        var pos: usize = 0
        var ok = true
        while pos < doc.count && ok limit 1024 {
            let end = (pos +% step) < doc.count ? (pos +% step) : doc.count
            ok = NdjsonStream.feedChunk(&wire, &names, &levels, &exprs, &decls, doc[pos..end])
            pos = end
        }
        if ok { ok = NdjsonStream.finish(&wire, &names, &levels, &exprs, &decls) }
        expect(ok && names.count() == 3 && decls.count() == 1 && decls.auxAAt(0) == 1)
        names.deallocate()
        levels.deallocate()
        exprs.deallocate()
        decls.deallocate()
        wire.deallocate()
    }
}

test "4. Adversarial fail-closed rejection suite (all 12 malformed cases, 0 leaks)" {
    // 1. Dangling in prefix
    expect(RejectProbe.checkReject(b"{\"in\":1,\"str\":{\"pre\":99,\"str\":\"x\"}}\n") == DeclKind.errDanglingRef)
    // 2. Self-cycle in Name (in:1, pre:1)
    expect(RejectProbe.checkReject(b"{\"in\":1,\"str\":{\"pre\":1,\"str\":\"loop\"}}\n") == DeclKind.errDanglingRef)
    // 3. Dangling il & self-cycle in Level
    expect(RejectProbe.checkReject(b"{\"il\":1,\"succ\":99}\n") == DeclKind.errDanglingRef)
    expect(RejectProbe.checkReject(b"{\"il\":1,\"succ\":1}\n") == DeclKind.errDanglingRef)
    // 4. Dangling ie & self-cycle in Expr
    expect(RejectProbe.checkReject(b"{\"ie\":0,\"app\":{\"fn\":99,\"arg\":0}}\n") == DeclKind.errDanglingRef)
    expect(RejectProbe.checkReject(b"{\"ie\":0,\"app\":{\"fn\":0,\"arg\":0}}\n") == DeclKind.errDanglingRef)
    // 5. Duplicate wire ID & referencing an unbound sparse gap (sparse in:2 is valid per con-leche, but pre:1 unbound & dup in:2 reject!)
    expect(RejectProbe.checkReject(b"{\"in\":2,\"str\":{\"pre\":0,\"str\":\"ok\"}}\n{\"in\":2,\"str\":{\"pre\":0,\"str\":\"dup\"}}\n") == DeclKind.errDanglingRef)
    expect(RejectProbe.checkReject(b"{\"in\":2,\"str\":{\"pre\":0,\"str\":\"ok\"}}\n{\"in\":3,\"str\":{\"pre\":1,\"str\":\"gap\"}}\n") == DeclKind.errDanglingRef)
    // 6. Lone high UTF-16 surrogate in Name.str & strVal
    expect(RejectProbe.checkReject(b"{\"in\":1,\"str\":{\"pre\":0,\"str\":\"bad\\ud800surr\"}}\n") != 0)
    expect(RejectProbe.checkReject(b"{\"ie\":0,\"strVal\":\"bad\\ud800surr\"}\n") != 0)
    // 7. Lone low surrogate & reversed surrogate pair
    expect(RejectProbe.checkReject(b"{\"ie\":0,\"strVal\":\"bad\\udc00low\"}\n") != 0)
    expect(RejectProbe.checkReject(b"{\"ie\":0,\"strVal\":\"rev\\udc00\\ud800\"}\n") != 0)
    // 8. Truncated JSON line
    expect(RejectProbe.checkReject(b"{\"in\":1,\"str\":{\"pre\":0,\"str\":\"trunc") == DeclKind.errSyntax)
    // 9. Duplicate declaration name
    expect(RejectProbe.checkReject(b"{\"in\":1,\"str\":{\"pre\":0,\"str\":\"Dup\"}}\n{\"il\":1,\"succ\":0}\n{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"sort\":1}\n{\"def\":{\"name\":1,\"levelParams\":[],\"type\":1,\"value\":0}}\n{\"def\":{\"name\":1,\"levelParams\":[],\"type\":1,\"value\":0}}\n") == DeclKind.errDuplicateDecl)
    // 10. Unknown top-level tag
    expect(RejectProbe.checkReject(b"{\"bogus_tag\":123}\n") == DeclKind.errUnknownTag)
}
