/// `al.std.formal.lean4` — Formally Verified Lean 4.34 CIC Proof Checker Umbrella, Facade,
/// & `--compare` Transitive Dependency Cone Verifier (`proven`, `no_recursion`, zero leaks).
///
/// Re-exports all 8 kernel layers (`bignat`, `levels`, `arena`, `env`, `whnf_defeq`,
/// `inductive`, `ndjson_stream`, `typecheck`) and provides high-level [[Lean4Kernel.verifyNdjson]]
/// and [[Lean4Kernel.compareNdjson]] entry points.
///
/// ```al
/// let ndjson: Span<u8> = b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"propext\"}}\n{\"ie\":0,\"sort\":0}\n{\"axiom\":{\"name\":1,\"levelParams\":[],\"type\":0}}\n"
/// let rep: VerifyReport = Lean4Kernel.verifyNdjson(ndjson)
/// expect(rep.code == CheckCode.ok && rep.checkedDecls == 1 && rep.allowedAxioms == 1)
/// ```
proven mod al.std.formal.lean4

use al.std.collections.array
pub use al.std.formal.lean4.arena
pub use al.std.formal.lean4.bignat
pub use al.std.formal.lean4.env
pub use al.std.formal.lean4.inductive
pub use al.std.formal.lean4.levels
pub use al.std.formal.lean4.ndjson_stream
pub use al.std.formal.lean4.typecheck
pub use al.std.formal.lean4.whnf_defeq

/// High-level Lean 4.34 NDJSON verification & `--compare` Challenge/Solution cone verifier (`0` leaks).
pub struct Lean4Kernel: Sendable {
    private static fun namesEqCross(_ nA: NameTable, _ idA: u32, _ nB: NameTable, _ idB: u32) -> bool spec { effects no_alloc, no_recursion } {
        var a: u32 = idA
        var b: u32 = idB
        var sa = Span<u8>(stack: 64)
        var sb = Span<u8>(stack: 64)
        while a != 0 || b != 0 limit 64 {
            if a == 0 || b == 0 || nA.kind(a) != nB.kind(b) { return false }
            if nA.kind(a) == 2 {
                if nA.numValue(a) != nB.numValue(b) { return false }
            } else {
                let la: usize = nA.copySegment(a, &sa)
                let lb: usize = nB.copySegment(b, &sb)
                if la != lb || sa[0..la] != sb[0..lb] { return false }
            }
            a = nA.prefix(a)
            b = nB.prefix(b)
        }
        true
    }

    private static fun findDeclIn(_ srcN: NameTable, _ srcId: u32, _ dstN: NameTable, _ dstDecls: DeclTable) -> u32 spec { effects no_alloc, no_recursion } {
        for j in 0..dstDecls.count() {
            if Lean4Kernel.namesEqCross(srcN, srcId, dstN, dstDecls.nameAt(j)) { return j as u32 }
        }
        0xFFFF_FFFF
    }

    private static fun levelsAlphaEq(_ lA: LevelArena, _ a0: u32, _ pA: Span<u32>, _ lB: LevelArena, _ b0: u32, _ pB: Span<u32>) -> bool spec { effects no_recursion } {
        var sA = Array<u32>(capacity: 32)
        var sB = Array<u32>(capacity: 32)
        defer {
            sA.release()
            sB.release()
        }
        sA.append(a0)
        sB.append(b0)
        while sA.count > 0 limit 2048 {
            let a: u32 = sA.popOr(0)
            let b: u32 = sB.popOr(0)
            let tA: u8 = lA.tagOf(a)
            if tA != lB.tagOf(b) { return false }
            if tA == LevelTag.param {
                var iA: usize = pA.count
                var iB: usize = pB.count
                for k in 0..pA.count { if pA[k] == lA.leftOf(a) { iA = k } }
                for k in 0..pB.count { if pB[k] == lB.leftOf(b) { iB = k } }
                if iA >= pA.count || iA != iB { return false }
            } else if tA == LevelTag.succ {
                sA.append(lA.leftOf(a))
                sB.append(lB.leftOf(b))
            } else if tA == LevelTag.max || tA == LevelTag.imax {
                sA.append(lA.rightOf(a))
                sB.append(lB.rightOf(b))
                sA.append(lA.leftOf(a))
                sB.append(lB.leftOf(b))
            }
        }
        true
    }

    private static fun stepExprChildren(_ nA: NameTable, _ eA: ExprArena, a: u64, _ nB: NameTable, _ eB: ExprArena, b: u64, sA: inout Array<u64>, sB: inout Array<u64>, depsOut: inout Array<u32>) -> bool spec { effects no_recursion } {
        let tg: u32 = ExprHandle.tag(a)
        if tg == ExprHandle.tagApp || tg == ExprHandle.tagLam || tg == ExprHandle.tagForallE {
            sA.append(eA.payloadB(a))
            sB.append(eB.payloadB(b))
            sA.append(eA.payloadA(a))
            sB.append(eB.payloadA(b))
            return true
        }
        if tg == ExprHandle.tagLetE {
            sA.append(eA.payloadB(a))
            sB.append(eB.payloadB(b))
            sA.append(eA.letValue(a))
            sB.append(eB.letValue(b))
            sA.append(eA.letType(a))
            sB.append(eB.letType(b))
            return true
        }
        if tg == ExprHandle.tagProj {
            let paA: u64 = eA.payloadA(a)
            let paB: u64 = eB.payloadA(b)
            if (paA >> 32) != (paB >> 32) || !Lean4Kernel.namesEqCross(nA, (paA & 0xFFFF_FFFF) as u32, nB, (paB & 0xFFFF_FFFF) as u32) { return false }
            depsOut.append((paA & 0xFFFF_FFFF) as u32)
            sA.append(eA.payloadB(a))
            sB.append(eB.payloadB(b))
            return true
        }
        eA.payloadA(a) == eB.payloadA(b)
    }

    private static fun exprAlphaEqCross(_ nA: NameTable, _ lA: LevelArena, _ eA: ExprArena, _ pA: Span<u32>, _ rA: u64, _ nB: NameTable, _ lB: LevelArena, _ eB: ExprArena, _ pB: Span<u32>, _ rB: u64, depsOut: inout Array<u32>) -> bool spec { effects no_recursion } {
        var sA = Array<u64>(capacity: 64)
        var sB = Array<u64>(capacity: 64)
        defer {
            sA.release()
            sB.release()
        }
        sA.append(rA)
        sB.append(rB)
        while sA.count > 0 limit 65_536 {
            let a: u64 = sA.popOr(ExprHandle.invalid)
            let b: u64 = sB.popOr(ExprHandle.invalid)
            let tg: u32 = ExprHandle.tag(a)
            if tg != ExprHandle.tag(b) { return false }
            if tg == ExprHandle.tagSort {
                if !Lean4Kernel.levelsAlphaEq(lA, eA.payloadA(a) as u32, pA, lB, eB.payloadA(b) as u32, pB) { return false }
            } else if tg == ExprHandle.tagConst {
                let idA = eA.payloadA(a) as u32
                let idB = eB.payloadA(b) as u32
                if !Lean4Kernel.namesEqCross(nA, idA, nB, idB) || eA.constLevelCount(a) != eB.constLevelCount(b) { return false }
                for k in 0..eA.constLevelCount(a) { if !Lean4Kernel.levelsAlphaEq(lA, eA.constLevelAt(a, k), pA, lB, eB.constLevelAt(b, k), pB) { return false } }
                depsOut.append(idA)
            } else if !Lean4Kernel.stepExprChildren(nA, eA, a: a, nB, eB, b: b, &sA, &sB, &depsOut) { return false }
        }
        true
    }

    private static fun checkConeNode(_ cNames: NameTable, _ cLvls: LevelArena, _ cArena: ExprArena, _ cDecls: DeclTable, _ sNames: NameTable, _ sLvls: LevelArena, _ sArena: ExprArena, _ sDecls: DeclTable, depName: u32, coneQueue: inout Array<u32>) -> bool spec { effects no_recursion } {
        let cIdx: u32 = cDecls.findByName(depName)
        if cIdx == 0xFFFF_FFFF { return true }
        let sIdx: u32 = Lean4Kernel.findDeclIn(cNames, depName, sNames, sDecls)
        if sIdx == 0xFFFF_FFFF || cDecls.kindAt(cIdx as usize) != sDecls.kindAt(sIdx as usize) { return false }
        let nLp: usize = cDecls.lpCountAt(cIdx as usize)
        if nLp != sDecls.lpCountAt(sIdx as usize) { return false }
        var pA = Span<u32>(stack: 32)
        var pB = Span<u32>(stack: 32)
        for k in 0..nLp {
            pA[k] = cDecls.lpAt(cIdx as usize, k)
            pB[k] = sDecls.lpAt(sIdx as usize, k)
        }
        if !Lean4Kernel.exprAlphaEqCross(cNames, cLvls, cArena, pA[0..nLp], cDecls.typeAt(cIdx as usize), sNames, sLvls, sArena, pB[0..nLp], sDecls.typeAt(sIdx as usize), &coneQueue) { return false }
        cDecls.kindAt(cIdx as usize) != DeclKind.defDecl || Lean4Kernel.exprAlphaEqCross(cNames, cLvls, cArena, pA[0..nLp], cDecls.valAt(cIdx as usize), sNames, sLvls, sArena, pB[0..nLp], sDecls.valAt(sIdx as usize), &coneQueue)
    }

    private static fun checkHoleAt(_ cNames: NameTable, _ cLvls: LevelArena, _ cArena: ExprArena, _ cDecls: DeclTable, _ sNames: NameTable, _ sLvls: LevelArena, _ sArena: ExprArena, _ sDecls: DeclTable, i: usize, coneQueue: inout Array<u32>) -> bool spec { effects no_recursion } {
        let sIdx: u32 = Lean4Kernel.findDeclIn(cNames, cDecls.nameAt(i), sNames, sDecls)
        let nLp: usize = cDecls.lpCountAt(i)
        if sIdx == 0xFFFF_FFFF || nLp != sDecls.lpCountAt(sIdx as usize) { return false }
        var pA = Span<u32>(stack: 32)
        var pB = Span<u32>(stack: 32)
        for k in 0..nLp {
            pA[k] = cDecls.lpAt(i, k)
            pB[k] = sDecls.lpAt(sIdx as usize, k)
        }
        Lean4Kernel.exprAlphaEqCross(cNames, cLvls, cArena, pA[0..nLp], cDecls.typeAt(i), sNames, sLvls, sArena, pB[0..nLp], sDecls.typeAt(sIdx as usize), &coneQueue)
    }

    private static fun drainCone(_ cNames: NameTable, _ cLvls: LevelArena, _ cArena: ExprArena, _ cDecls: DeclTable, _ sNames: NameTable, _ sLvls: LevelArena, _ sArena: ExprArena, _ sDecls: DeclTable, sorryId: u32, coneQueue: inout Array<u32>) -> u32 spec { effects no_recursion } {
        var visited = Array<u32>(capacity: 64)
        defer { visited.release() }
        while coneQueue.count > 0 limit 65_536 {
            let depName: u32 = coneQueue.popOr(0)
            var seen = false
            for v in 0..visited.count { if visited.get(v) == depName { seen = true } }
            if seen || depName == sorryId { continue }
            visited.append(depName)
            if !Lean4Kernel.checkConeNode(cNames, cLvls, cArena, cDecls, sNames, sLvls, sArena, sDecls, depName: depName, &coneQueue) { return depName }
        }
        0
    }

    /// `--compare` Challenge vs Solution decl-table verifier (exact statements + transitive dependency cone).
    pub static fun compareDeclTables(_ cNames: NameTable, _ cLvls: LevelArena, _ cArena: ExprArena, _ cDecls: DeclTable, _ sNames: NameTable, _ sLvls: LevelArena, _ sArena: ExprArena, _ sDecls: DeclTable) -> VerifyReport spec { effects no_recursion } {
        var sorryId: u32 = 0
        for i in 0..cDecls.count() {
            if cDecls.kindAt(i) == DeclKind.axiomDecl && AxiomPolicy.classifyAxiom(cNames, cDecls.nameAt(i)) == AxiomStatus.sorry { sorryId = cDecls.nameAt(i) }
        }
        var coneQueue = Array<u32>(capacity: 64)
        defer { coneQueue.release() }
        var holesChecked: u32 = 0
        for i in 0..cDecls.count() {
            let ck: u8 = cDecls.kindAt(i)
            let isHole: bool = (ck == DeclKind.thmDecl || ck == DeclKind.defDecl) && sorryId != 0 && InductiveValidator.mentionsAnyInd(cArena, cDecls.valAt(i), [sorryId])
            if !isHole { continue }
            if !Lean4Kernel.checkHoleAt(cNames, cLvls, cArena, cDecls, sNames, sLvls, sArena, sDecls, i: i, &coneQueue) {
                return VerifyReport.fail(CheckCode.errCompareMismatch, checked: holesChecked, allowed: 0, sorry: 0, forb: 0, atIdx: i as u32)
            }
            holesChecked +%= 1
        }
        let badDep: u32 = Lean4Kernel.drainCone(cNames, cLvls, cArena, cDecls, sNames, sLvls, sArena, sDecls, sorryId: sorryId, &coneQueue)
        if badDep != 0 { return VerifyReport.fail(CheckCode.errConeDiverged, checked: holesChecked, allowed: 0, sorry: 0, forb: 0, atIdx: badDep) }
        VerifyReport(code: CheckCode.ok, checkedDecls: holesChecked, allowedAxioms: 0, sorryCount: 0, forbiddenAxioms: 0, failedDeclIdx: 0)
    }

    /// Streams, parses, and type-checks a complete Lean 4.34 NDJSON export buffer (`0` leaks).
    pub static fun verifyNdjson(_ data: Span<u8>) -> VerifyReport spec { effects no_recursion } {
        var wire = NdjsonWire.create()
        var names = NameTable.create()
        var lvls = LevelArena(capacity: 65_536)
        var arena = ExprArena.create()
        var decls = DeclTable.create()
        defer {
            decls.deallocate()
            arena.deallocate()
            lvls.deallocate()
            names.deallocate()
            wire.deallocate()
        }
        if !NdjsonStream.feedAll(&wire, &names, &lvls, &arena, &decls, data) {
            return VerifyReport.fail(CheckCode.errParse, checked: 0, allowed: 0, sorry: 0, forb: 0, atIdx: wire.lineCount as u32)
        }
        TypeChecker.verifyDeclTable(names, wire, &arena, &lvls, decls)
    }

    /// `--compare` Challenge vs Solution NDJSON verifier (`0` leaks).
    pub static fun compareNdjson(challenge: Span<u8>, solution: Span<u8>) -> VerifyReport spec { effects no_recursion } {
        var sWire = NdjsonWire.create()
        var sNames = NameTable.create()
        var sLvls = LevelArena(capacity: 65_536)
        var sArena = ExprArena.create()
        var sDecls = DeclTable.create()
        defer {
            sDecls.deallocate()
            sArena.deallocate()
            sLvls.deallocate()
            sNames.deallocate()
            sWire.deallocate()
        }
        if !NdjsonStream.feedAll(&sWire, &sNames, &sLvls, &sArena, &sDecls, solution) {
            return VerifyReport.fail(CheckCode.errParse, checked: 0, allowed: 0, sorry: 0, forb: 0, atIdx: sWire.lineCount as u32)
        }
        let sRep: VerifyReport = TypeChecker.verifyDeclTable(sNames, sWire, &sArena, &sLvls, sDecls)
        if sRep.code != CheckCode.ok { return sRep }
        var cWire = NdjsonWire.create()
        var cNames = NameTable.create()
        var cLvls = LevelArena(capacity: 65_536)
        var cArena = ExprArena.create()
        var cDecls = DeclTable.create()
        defer {
            cDecls.deallocate()
            cArena.deallocate()
            cLvls.deallocate()
            cNames.deallocate()
            cWire.deallocate()
        }
        if !NdjsonStream.feedAll(&cWire, &cNames, &cLvls, &cArena, &cDecls, challenge) {
            return VerifyReport.fail(CheckCode.errParse, checked: 0, allowed: 0, sorry: 0, forb: 0, atIdx: cWire.lineCount as u32)
        }
        Lean4Kernel.compareDeclTables(cNames, cLvls, cArena, cDecls, sNames, sLvls, sArena, sDecls)
    }
}
