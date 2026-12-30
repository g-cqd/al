/// Wave 114 (`t1217` / `W114-C`): Composable `@target(crc32|dotprod|i8mm|bf16|fhm|sme2)` & `Target.has*` Predicates.
proven mod compiler.tests.t_w114_target_isa_features

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.checker.target_prop
use compiler.lexer.lexer
use compiler.sema.target_mask
use compiler.verify.target_facts

suite "W114-C: ARMv8.2-v9.2 Composable @target(...) Tags, TargetMask Ext Feats, TargetFactsEval, & TargetProp Narrowing" {
    test "1. TargetMask parses, meets, formats & fail-closed checks crc32, dotprod, fhm, i8mm, bf16, and sme2" {
        let mCrc: u32 = TargetMask.fromName(b"crc32", off: 0, len: 5)
        let mDot: u32 = TargetMask.fromName(b"dotprod", off: 0, len: 7)
        let mFhm: u32 = TargetMask.fromName(b"fhm", off: 0, len: 3)
        let mI8: u32 = TargetMask.fromName(b"i8mm", off: 0, len: 4)
        let mBf: u32 = TargetMask.fromName(b"bf16", off: 0, len: 4)
        let mSme2: u32 = TargetMask.fromName(b"sme2", off: 0, len: 4)
        expect((mCrc & TargetMask.archArm64) != 0 && (mCrc & TargetMask.featNeon) != 0)
        expect((mDot & TargetMask.archArm64) != 0 && (mFhm & TargetMask.archArm64) != 0)
        expect((mI8 & TargetMask.featArm64V86) == 0x4000_0000 && (mBf & TargetMask.featArm64V86) == 0x4000_0000)
        expect((mSme2 & TargetMask.featArm64Sme) == 0x2000_0000 && (mSme2 & TargetMask.featArm64Sme2) == 0x8000_0000)

        // Fail-closed lattice checks: plain arm64 fails i8mm/bf16/sme2; sme-only fails sme2; m4+v86+sme2 satisfies all!
        let plainArm: u32 = TargetMask.archArm64 | TargetMask.osMacos | TargetMask.ptr64 | TargetMask.featNeon
        let m2Arm: u32 = plainArm | TargetMask.featArm64V86
        let m4SmeOnly: u32 = m2Arm | TargetMask.featArm64Sme
        let m4Sme2: u32 = m4SmeOnly | TargetMask.featArm64Sme2
        expect(!TargetMask.satisfies(ctxMask: plainArm, reqMask: mI8) && TargetMask.satisfies(ctxMask: m2Arm, reqMask: mI8))
        expect(!TargetMask.satisfies(ctxMask: m4SmeOnly, reqMask: mSme2) && TargetMask.satisfies(ctxMask: m4Sme2, reqMask: mSme2))
        // Meet composes @target(macos) /\ @target(sme2)
        let macSme2: u32 = TargetMask.meet(TargetMask.fromName(b"macos", off: 0, len: 5), mSme2)
        expect((macSme2 & TargetMask.osMacos) != 0 && (macSme2 & TargetMask.osLinux) == 0 && (macSme2 & TargetMask.featArm64Sme2) != 0)

        // Orthogonal fine-grained extended feature bits & formatting
        let extAll: u32 = TargetMask.extFeatsFromName(b"crc32", off: 0, len: 5)
            | TargetMask.extFeatsFromName(b"dotprod", off: 0, len: 7)
            | TargetMask.extFeatsFromName(b"fhm", off: 0, len: 3)
            | TargetMask.extFeatsFromName(b"i8mm", off: 0, len: 4)
            | TargetMask.extFeatsFromName(b"bf16", off: 0, len: 4)
            | TargetMask.extFeatsFromName(b"sme2", off: 0, len: 4)
        expect(extAll == 63)
        expect(TargetMask.satisfiesExt(ctxMask: plainArm, ctxExt: 7, reqMask: mCrc, reqExt: TargetMask.extFeatCrc32 | TargetMask.extFeatDotprod | TargetMask.extFeatFhm))
        expect(!TargetMask.satisfiesExt(ctxMask: plainArm, ctxExt: 7, reqMask: mI8, reqExt: TargetMask.extFeatI8mm))
        var fmt = Span<u8>(stack: 64)
        let nFmt: usize = TargetMask.formatExtFeats(extAll, &fmt)
        expect(nFmt == 32 && fmt[0..nFmt] == b"crc32,dotprod,fhm,i8mm,bf16,sme2")
        let nArch: usize = TargetMask.formatArchMask(TargetMask.featArm64V86 | TargetMask.featArm64Sme2, &fmt)
        expect(nArch == 14 && fmt[0..nArch] == b"arm64-v86,sme2")
    }

    test "2. TargetFactsEval resolves hasCrc32..hasSme2 across all targets & TargetProp narrows if/guard/@target cleanly (0 leaks)" {
        // TargetFactsEval.factKind codes 11..16
        let factsSrc: Span<u8> = b"hasCrc32 hasDotprod hasI8mm hasBf16 hasFhm hasSme2"
        var toks = Span<u64>(stack: 32)
        var scratch = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(factsSrc, &toks, &scratch)
        expect(tn >= 6)
        expect(TargetFactsEval.factKind(factsSrc, toks[0..tn], factTok: 0) == 11)
        expect(TargetFactsEval.factKind(factsSrc, toks[0..tn], factTok: 1) == 12)
        expect(TargetFactsEval.factKind(factsSrc, toks[0..tn], factTok: 2) == 13)
        expect(TargetFactsEval.factKind(factsSrc, toks[0..tn], factTok: 3) == 14)
        expect(TargetFactsEval.factKind(factsSrc, toks[0..tn], factTok: 4) == 15)
        expect(TargetFactsEval.factKind(factsSrc, toks[0..tn], factTok: 5) == 16)

        // Cross-target activeScalar evaluation:
        // - iOS ARM64 (targetCode = 512): Darwin ARM64 guarantees crc32=1, dotprod=1, fhm=1; opt-in i8mm=0, bf16=0, sme2=0
        expect(TargetFactsEval.activeScalar(11, targetCode: 512) == 1 && TargetFactsEval.activeScalar(12, targetCode: 512) == 1 && TargetFactsEval.activeScalar(15, targetCode: 512) == 1)
        expect(TargetFactsEval.activeScalar(13, targetCode: 512) == 0 && TargetFactsEval.activeScalar(14, targetCode: 512) == 0 && TargetFactsEval.activeScalar(16, targetCode: 512) == 0)
        // - x86_64 Linux (targetCode = 1), WASM32 (2), RISC-V 64 RVV (6 << 12): all 6 ARM64 features are 0
        for fk in 11..17 {
            expect(TargetFactsEval.activeScalar(fk as u32, targetCode: 1) == 0)
            expect(TargetFactsEval.activeScalar(fk as u32, targetCode: 2) == 0)
            expect(TargetFactsEval.activeScalar(fk as u32, targetCode: 6 << 12) == 0)
        }

        // TargetProp.funVariantMask on tokenized `@target(i8mm)` and `@target(sme2, macos)` headers
        let attrSrc: Span<u8> = b"@target(i8mm)\npub fun fI8() -> u32 { 1 }\n@target(sme2, macos)\npub fun fSme() -> u32 { 2 }\n"
        var aToks = Span<u64>(stack: 128)
        let aTn: usize = lexTokenize(attrSrc, &aToks, &scratch)
        var mFI8: u32 = 0
        var mFSme: u32 = 0
        for i in 0..aTn {
            if AstArena.tokenMatches(attrSrc, aToks[i], b"fI8") { mFI8 = TargetProp.funVariantMask(attrSrc, aToks[0..aTn], nameToken: i as u32) }
            if AstArena.tokenMatches(attrSrc, aToks[i], b"fSme") { mFSme = TargetProp.funVariantMask(attrSrc, aToks[0..aTn], nameToken: i as u32) }
        }
        expect(mFI8 == (TargetProp.arm64 | TargetProp.allOs))
        expect(mFSme == (TargetProp.arm64 | TargetProp.osMacos))

        // TargetProp.evalPredicateMask on parsed `if Target.hasCrc32 && Target.hasI8mm` -> narrows thenMask to arm64!
        let modSrc: Span<u8> = b"mod w114_t\npub fun g() -> u32 {\n    if Target.hasCrc32 && Target.hasI8mm {\n        return 1\n    }\n    0\n}\n"
        var mToks = Span<u64>(stack: 256)
        var mAst = Span<u32>(stack: 1024)
        var mExt = Span<u32>(stack: 512)
        var mSt = Span<u32>(stack: 8)
        let mTn: usize = lexTokenize(modSrc, &mToks, &scratch)
        let root: u32 = AstModParser.parseModule(modSrc, mToks[0..mTn], &mAst, &mExt, &mSt)
        expect(root != 0 && mSt[3] == 0)
        let dOff = AstArena.nodeA(mAst, root) as usize
        let gFn: u32 = mExt[dOff]
        let gBody: u32 = AstArena.nodeB(mAst, gFn)
        let ifNode: u32 = mExt[AstArena.nodeA(mAst, gBody) as usize]
        var pair = Span<u32>(stack: 2)
        TargetProp.evalPredicateMask(modSrc, mToks[0..mTn], mAst, condNode: AstArena.nodeA(mAst, ifNode), depth: 0, &pair)
        expect(pair[0] == (TargetProp.arm64 | TargetProp.allOs))
    }
}
