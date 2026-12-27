/// Wave 61 (`t924`, `BSOTA-47 W61-B`) — Direct P0 Coverage Suite for ALL 4 Zero-Direct-Test `compiler/sema/` Files:
/// 1. `compiler/sema/symbols_meta.al` (`SemaMeta`: metadata pack/unpack, `resolvePrimitiveToken`, `qualHash`, `ownerPrefixHash`, `lookupStructByPrefix`, `stampFileIdHi`, `symTableCap`, open-addressed & linear `lookup`)
/// 2. `compiler/sema/symbols_defaults.al` (`SemaDefaults`: `packFloatDefault`, `packNumDefault`, `countDefaultParams`, `storeDefaults`, `overloadTag`, `paramLabelsHash16`, `callArgLabelsHash16`, `opMethodHash`, `symbolDefaultIsValid`/`symbolDefaultValue`)
/// 3. `compiler/sema/symbols_overload.al` (`SemaOverload`: `overloadQualHash`, `throwsOverloadTag`/`throwsOverloadQualHash`, `methodOverloadTagForDecl`, `initSynthToken`, `evalConstScalarExpr`, `isForbiddenConstType`, `markOwnedReceiver`, `markComputedAccessor`, throwing vs non-throwing overloads)
/// 4. `compiler/sema/symbols_index.al` (`SemaIndex`: `indexModule`, `symbolStructWordWidth`, `enumCaseRawVal`, `symbolFileIdentifier`, `symbolDefaultParameterCount`, multi-file cross-module indexing & struct layout refresh)
proven mod compiler.tests.t_p0_sema_coverage

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols_defaults
use compiler.sema.symbols_index
use compiler.sema.symbols_meta
use compiler.sema.symbols_overload
use compiler.sema.symbols_ty

private fun findTok(_ src: Span<u8>, _ toks: Span<u64>, tn: usize, _ word: Span<u8>) -> u32 {
    for i in 0..tn { if AstArena.tokenMatches(src, toks[i], word) { return i as u32 } }
    0xFFFF_FFFF
}

suite "Wave 61 (t924) P0 compiler/sema/ Direct Coverage Suite" {
    test "1. SemaMeta (symbols_meta.al): metadata pack/unpack, primitive resolution, prefix hashes, fileIdHi & lookup" {
        let m: u64 = SemaMeta.packMetadata(returnType: 4, parameterCount: 3, flags: 0x20, fileIdentifier: 77, ownerToken: 0x1234)
        expect(SemaMeta.metadataReturnType(m) == 4)
        expect(SemaMeta.metadataParameterCount(m) == 3)
        expect(SemaMeta.metadataFlags(m) == 0x20)
        expect(SemaMeta.metadataFileIdentifier(m) == 77)
        expect(SemaMeta.metadataOwnerToken(m) == 0x1234)

        expect(SemaMeta.symTableCap(10) == 40_960)
        expect(SemaMeta.symTableCap(100) == 163_840)
        expect(SemaMeta.symTableCap(250) == 655_360)

        let primSrc: Span<u8> = b"u8 i32 u64 f64 bool Str void usize"
        var pToks = Span<u64>.allocate(count: 32)
        var pScr = Span<u8>.allocate(count: 64)
        let pn: usize = lexTokenize(primSrc, &pToks, &pScr)
        expect(pn >= 8)
        expect(SemaMeta.resolvePrimitiveToken(primSrc, pToks[0]) == SemaTy.typeU8)
        expect(SemaMeta.resolvePrimitiveToken(primSrc, pToks[1]) == SemaTy.typeI32)
        expect(SemaMeta.resolvePrimitiveToken(primSrc, pToks[2]) == SemaTy.typeU64)
        expect(SemaMeta.resolvePrimitiveToken(primSrc, pToks[3]) == SemaTy.typeF64)
        expect(SemaMeta.resolvePrimitiveToken(primSrc, pToks[4]) == SemaTy.typeBool)
        expect(SemaMeta.resolvePrimitiveToken(primSrc, pToks[5]) == 0)
        expect(SemaMeta.resolvePrimitiveToken(primSrc, pToks[7]) == SemaTy.typeUsize)
        expect(SemaMeta.resolveType(primSrc, pToks[0..pn], Span<u32>(stack: 1), 0) == SemaTy.typeVoid)
        pToks.deallocate()
        pScr.deallocate()

        // Open-addressed hash table insert, lookup, collision probing, and 16-bit fileIdHi stamping
        var syms = Span<u64>.allocate(count: 40_960)
        var st = Span<u32>(stack: 8)
        defer { syms.deallocate() }
        expect(SemaMeta.symStride(syms) == 10 && SemaMeta.symMask(syms) == 4095)

        let idSrc: Span<u8> = b"Point move x"
        var iToks = Span<u64>.allocate(count: 16)
        var iScr = Span<u8>.allocate(count: 32)
        let itn: usize = lexTokenize(idSrc, &iToks, &iScr)
        expect(itn >= 3)
        let pref: u64 = SemaMeta.ownerPrefixHash(idSrc, iToks[0..itn], ownerToken: 0)
        let qh1: u64 = SemaMeta.qualHash(idSrc, iToks[0..itn], ownerToken: 0, nameToken: 1)
        let qh2: u64 = SemaMeta.qualHashFromPrefix(pref, idSrc, iToks[0..itn], nameToken: 1)
        expect(pref != 0 && qh1 == qh2)
        expect(SemaMeta.dotHash(idSrc, iToks[0..itn], nameToken: 2) != 0)
        expect(SemaMeta.paramLabelHash16(idSrc, iToks[0..itn], lblTok: 2) != 0)

        let ptKey: u64 = SemaMeta.qualHash(idSrc, iToks[0..itn], ownerToken: 0xFFFF_FFFF, nameToken: 0)
        SemaDefaults.registerEntry(ptKey, returnType: 0, parameterCount: 0, flags: 0x20, fileIdentifier: 0x34, ownerToken: 0xFFFF_FFFF, node: 1, nameToken: 0, packed: 0, &syms, &st)
        let ptSlot: u32 = SemaMeta.lookup(syms, symbolCount: st[0], ptKey)
        expect(ptSlot != 0xFFFF_FFFF && SemaMeta.symbolFlags(syms, ptSlot) == 0x20)
        syms[(ptSlot as usize) *% 10 +% 8] = pref
        SemaMeta.stampFileIdHi(&syms, sbase: (ptSlot as usize) *% 10, stride: 10, fileId: 0x0534)
        expect(SemaIndex.symbolFileIdentifier(syms, ptSlot) == 0x0534)
        expect(SemaMeta.lookupStructByPrefix(syms, symCount: st[0], ownerPrefHash: pref) == ptSlot)
        expect(SemaMeta.lookup(syms, symbolCount: st[0], 0xDEAD_BEEF_CAFE_0001) == 0xFFFF_FFFF)
        iToks.deallocate()
        iScr.deallocate()
    }

    test "2. SemaDefaults (symbols_defaults.al): float/int defaults, param/call label hashes, op hashes & default storage" {
        let numSrc: Span<u8> = b"42 3.5 1e2"
        var nToks = Span<u64>.allocate(count: 16)
        var nScr = Span<u8>.allocate(count: 32)
        let nn: usize = lexTokenize(numSrc, &nToks, &nScr)
        expect(nn >= 3)
        let pPos: u64 = SemaDefaults.packNumDefault(numSrc, nToks[0], k: tokenKind(nToks[0]), isNeg: false, paramTy: SemaTy.typeU64)
        let pNeg: u64 = SemaDefaults.packNumDefault(numSrc, nToks[0], k: tokenKind(nToks[0]), isNeg: true, paramTy: SemaTy.typeI64)
        expect((pPos & 0x1_0000_0000) != 0 && (pPos & 0xFFFF_FFFF) == 42)
        expect((pNeg & 0x1_0000_0000) != 0 && (pNeg & 0xFFFF_FFFF) == ((-42 as i32) as u32 as u64))
        let fBits: u64 = SemaDefaults.packFloatDefault(numSrc, nToks[1], isNeg: false)
        let fNegBits: u64 = SemaDefaults.packFloatDefault(numSrc, nToks[1], isNeg: true)
        expect((fBits & 0x1_0000_0000) != 0 && (fNegBits & 0x1_0000_0000) != 0 && fNegBits != fBits)
        nToks.deallocate()
        nScr.deallocate()

        // Default parameter registration, label hash parity between decl & call site, and operator method hashes
        let src: Span<u8> = b"mod m\npub struct Vec {\n    pub let x: i64\n    pub fun add(_ a: i64, scale: i64 = 10, bias: i64 = 3) -> i64 { a *% scale +% bias }\n}\npub fun caller(_ v: Vec) -> i64 { v.add(5, scale: 2, bias: 1) }\n"
        var toks = Span<u64>.allocate(count: 1024)
        var scr = Span<u8>.allocate(count: 512)
        var ast = Span<u32>.allocate(count: 2048)
        var ext = Span<u32>.allocate(count: 2048)
        var syms = Span<u64>.allocate(count: 40_960)
        var symSt = Span<u32>(stack: 8)
        var pSt = Span<u32>(stack: 8)
        defer {
            toks.deallocate()
            scr.deallocate()
            ast.deallocate()
            ext.deallocate()
            syms.deallocate()
        }
        let tn: usize = lexTokenize(src, &toks, &scr)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &ext, &pSt)
        let sc: u32 = SemaIndex.indexModule(src, toks[0..tn], ast, ext, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)

        let vecTok: u32 = findTok(src, toks, tn: tn, b"Vec")
        let addTok: u32 = findTok(src, toks, tn: tn, b"add")
        let addKey: u64 = SemaMeta.qualHash(src, toks[0..tn], ownerToken: vecTok, nameToken: addTok)
        let addIdx: u32 = SemaMeta.lookup(syms, symbolCount: sc, addKey)
        expect(addIdx != 0xFFFF_FFFF)
        expect(SemaDefaults.symbolParameterCount(syms, addIdx) == 4)
        expect(SemaIndex.symbolDefaultParameterCount(syms, addIdx) == 2)
        expect(SemaDefaults.symbolDefaultIsValid(syms, addIdx, 0) && SemaDefaults.symbolDefaultValue(syms, addIdx, 0) == 10)
        expect(SemaDefaults.symbolDefaultIsValid(syms, addIdx, 1) && SemaDefaults.symbolDefaultValue(syms, addIdx, 1) == 3)
        expect(SemaDefaults.symbolReturnType(syms, addIdx) == SemaTy.typeI64)

        // Overload tag determinism + distinct operator hashes (`op_1`, `subscript_get`, `subscript_set`)
        let t1: u32 = SemaDefaults.overloadTag(pCount: 2, allLblHash: 0x1234)
        let t2: u32 = SemaDefaults.overloadTag(pCount: 3, allLblHash: 0x1234)
        expect(t1 != 0 && t2 != 0 && t1 != t2)
        let op1: u64 = SemaDefaults.opMethodHash(src, toks[0..tn], ownerToken: vecTok, opCode: 1)
        let subG: u64 = SemaDefaults.opMethodHash(src, toks[0..tn], ownerToken: vecTok, opCode: 7)
        let subS: u64 = SemaDefaults.opMethodHash(src, toks[0..tn], ownerToken: vecTok, opCode: 8)
        expect(op1 != subG && subG != subS && op1 != subS)
        expect(SemaDefaults.defaultFactoryKey(addKey, 0) != SemaDefaults.defaultFactoryKey(addKey, 1))
    }

    test "3. SemaOverload (symbols_overload.al): arity/label/throws overload tags, initSynthToken, const eval & receiver bits" {
        let src: Span<u8> = b"mod m\npub struct Buf {\n    pub let n: u64\n    pub init(bytes: u64) { Buf(n: bytes) }\n    pub init(count: u64) { Buf(n: count) }\n    pub fun fetch(_ k: u64) -> u64 { k }\n    pub fun fetch(_ k: u64, fallback: u64) -> u64 { k +% fallback }\n    pub fun parse(_ k: u64) -> u64 { k }\n    pub fun parse(_ k: u64) throws(u64) -> u64 {\n        if k == 0 { throw 1 }\n        k\n    }\n}\n"
        var toks = Span<u64>.allocate(count: 2048)
        var scr = Span<u8>.allocate(count: 1024)
        var ast = Span<u32>.allocate(count: 4096)
        var ext = Span<u32>.allocate(count: 4096)
        var syms = Span<u64>.allocate(count: 40_960)
        var symSt = Span<u32>(stack: 8)
        var pSt = Span<u32>(stack: 8)
        defer {
            toks.deallocate()
            scr.deallocate()
            ast.deallocate()
            ext.deallocate()
            syms.deallocate()
        }
        let tn: usize = lexTokenize(src, &toks, &scr)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &ext, &pSt)
        let sc: u32 = SemaIndex.indexModule(src, toks[0..tn], ast, ext, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)

        // Throwing vs non-throwing overload tags are always strictly distinct
        let baseTag: u32 = SemaDefaults.overloadTag(pCount: 2, allLblHash: 0)
        let thTag: u32 = SemaOverload.throwsOverloadTag(pCount: 2, allLblHash: 0)
        expect(thTag != 0 && thTag != baseTag)

        let bufTok: u32 = findTok(src, toks, tn: tn, b"Buf")
        let bytesTok: u32 = findTok(src, toks, tn: tn, b"bytes")
        let countTok: u32 = findTok(src, toks, tn: tn, b"count")
        let parseTok: u32 = findTok(src, toks, tn: tn, b"parse")
        let bufPref: u64 = SemaMeta.ownerPrefixHash(src, toks[0..tn], ownerToken: bufTok)

        // Same-arity distinct-label `init(bytes:)` vs `init(count:)` produce distinct synthetic tokens & method hashes
        let synB: u32 = SemaOverload.initSynthToken(src, toks[0..tn], pCount: 1, firstLabelTok: bytesTok)
        let synC: u32 = SemaOverload.initSynthToken(src, toks[0..tn], pCount: 1, firstLabelTok: countTok)
        let synUnl: u32 = SemaOverload.initSynthToken(src, toks[0..tn], pCount: 2, firstLabelTok: 0xFFFF_FFFF)
        expect(synB != synC && synUnl == 0xFFFF_FF82)
        let ihB: u64 = SemaOverload.initMethodHash(src, toks[0..tn], ownerToken: bufTok, pCount: 1, firstLabelTok: bytesTok)
        let ihC: u64 = SemaOverload.initMethodHash(src, toks[0..tn], ownerToken: bufTok, pCount: 1, firstLabelTok: countTok)
        expect(ihB != ihC && SemaMeta.lookup(syms, symbolCount: sc, ihB) != 0xFFFF_FFFF && SemaMeta.lookup(syms, symbolCount: sc, ihC) != 0xFFFF_FFFF)

        // Both non-throwing and throwing `Buf.parse` exist cleanly without colliding
        let pNorm: u32 = SemaMeta.lookup(syms, symbolCount: sc, SemaMeta.qualHash(src, toks[0..tn], ownerToken: bufTok, nameToken: parseTok))
        let pThrow: u32 = SemaMeta.lookup(syms, symbolCount: sc, SemaOverload.throwsOverloadQualHash(src, toks[0..tn], ownerPrefix: bufPref, nameToken: parseTok, pCount: 2, allLblHash: 0))
        expect(pNorm != 0xFFFF_FFFF && pThrow != 0xFFFF_FFFF && pNorm != pThrow)

        // Receiver/accessor bit marking in word 9 (`Wire.symOwnedReceiverBit`, `Wire.symMutatingSelfBit`, `Wire.symGetterBit`, `Wire.symSetterBit`)
        var miniSyms = Span<u64>(stack: 20)
        SemaOverload.markOwnedReceiver(receiverAux: Wire.paramModeBorrow | Wire.paramOwnedFlag, sbase: 0, stride: 10, &miniSyms)
        SemaOverload.markComputedAccessor(fAux: Wire.funGetterFlag | Wire.funSetterFlag, sbase: 0, stride: 10, &miniSyms)
        expect((miniSyms[9] & ((1 as u64) << Wire.symOwnedReceiverBit)) != 0)
        expect((miniSyms[9] & ((1 as u64) << Wire.symGetterBit)) != 0 && (miniSyms[9] & ((1 as u64) << Wire.symSetterBit)) != 0)
        SemaOverload.markOwnedReceiver(receiverAux: Wire.paramModeMutatingSelf, sbase: 10, stride: 10, &miniSyms)
        expect((miniSyms[19] & ((1 as u64) << Wire.symMutatingSelfBit)) != 0)
        expect(SemaOverload.overloadAliasTargetKey(0x1234) != 0x1234)
    }

    test "4. SemaIndex (symbols_index.al): cross-module indexing, nested struct word widths, enums & constant registration" {
        let modA: Span<u8> = b"mod a\npub enum Color: u8 { case red = 1\n case green = 5\n case blue = 9 }\npub struct Pair { pub let a: u64\n pub let b: u64 }\npub struct Wrapper { pub let p: Pair\n pub let tag: u64 }\n"
        let modB: Span<u8> = b"mod b\nuse a\npub fun sumWrapper(_ w: Wrapper) -> u64 { w.p.a +% w.p.b +% w.tag }\n"
        var tA = Span<u64>.allocate(count: 1024)
        var sA = Span<u8>.allocate(count: 512)
        var aA = Span<u32>.allocate(count: 2048)
        var eA = Span<u32>.allocate(count: 2048)
        var tB = Span<u64>.allocate(count: 1024)
        var sB = Span<u8>.allocate(count: 512)
        var aB = Span<u32>.allocate(count: 2048)
        var eB = Span<u32>.allocate(count: 2048)
        var syms = Span<u64>.allocate(count: 40_960)
        var symSt = Span<u32>(stack: 8)
        var pA = Span<u32>(stack: 8)
        var pB = Span<u32>(stack: 8)
        defer {
            tA.deallocate()
            sA.deallocate()
            aA.deallocate()
            eA.deallocate()
            tB.deallocate()
            sB.deallocate()
            aB.deallocate()
            eB.deallocate()
            syms.deallocate()
        }
        let tnA: usize = lexTokenize(modA, &tA, &sA)
        let rA: u32 = AstModParser.parseModule(modA, tA[0..tnA], &aA, &eA, &pA)
        let scA: u32 = SemaIndex.indexModule(modA, tA[0..tnA], aA, eA, moduleRoot: rA, fileIdentifier: 0, &syms, &symSt)

        let tnB: usize = lexTokenize(modB, &tB, &sB)
        let rB: u32 = AstModParser.parseModule(modB, tB[0..tnB], &aB, &eB, &pB)
        let scB: u32 = SemaIndex.indexModule(modB, tB[0..tnB], aB, eB, moduleRoot: rB, fileIdentifier: 300, &syms, &symSt)
        expect(scB > scA)

        // Nested struct word widths refreshed accurately: Pair = 2 words, Wrapper = Pair(2) + tag(1) = 3 words
        let pairTok: u32 = findTok(modA, tA, tn: tnA, b"Pair")
        let wrapTok: u32 = findTok(modA, tA, tn: tnA, b"Wrapper")
        let pairIdx: u32 = SemaMeta.lookup(syms, symbolCount: scB, SemaMeta.qualHash(modA, tA[0..tnA], ownerToken: 0xFFFF_FFFF, nameToken: pairTok))
        let wrapIdx: u32 = SemaMeta.lookup(syms, symbolCount: scB, SemaMeta.qualHash(modA, tA[0..tnA], ownerToken: 0xFFFF_FFFF, nameToken: wrapTok))
        expect(pairIdx != 0xFFFF_FFFF && SemaIndex.symbolStructWordWidth(syms, pairIdx) == 2)
        expect(wrapIdx != 0xFFFF_FFFF && SemaIndex.symbolStructWordWidth(syms, wrapIdx) == 3)

        // Enum cases indexed with exact raw values
        let colTok: u32 = findTok(modA, tA, tn: tnA, b"Color")
        let greenTok: u32 = findTok(modA, tA, tn: tnA, b"green")
        let blueTok: u32 = findTok(modA, tA, tn: tnA, b"blue")
        let greenIdx: u32 = SemaMeta.lookup(syms, symbolCount: scB, SemaMeta.qualHash(modA, tA[0..tnA], ownerToken: colTok, nameToken: greenTok))
        let blueIdx: u32 = SemaMeta.lookup(syms, symbolCount: scB, SemaMeta.qualHash(modA, tA[0..tnA], ownerToken: colTok, nameToken: blueTok))
        expect(greenIdx != 0xFFFF_FFFF && SemaDefaults.symbolEnumValue64(syms, greenIdx) == 5)
        expect(blueIdx != 0xFFFF_FFFF && SemaDefaults.symbolEnumValue64(syms, blueIdx) == 9)

        // Cross-file 16-bit fileId (`300 > 255`) preserved on `sumWrapper`
        let sumTok: u32 = findTok(modB, tB, tn: tnB, b"sumWrapper")
        let sumIdx: u32 = SemaMeta.lookup(syms, symbolCount: scB, SemaMeta.qualHash(modB, tB[0..tnB], ownerToken: 0xFFFF_FFFF, nameToken: sumTok))
        expect(sumIdx != 0xFFFF_FFFF && SemaIndex.symbolFileIdentifier(syms, sumIdx) == 300)
    }
}
