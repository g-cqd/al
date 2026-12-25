/// Permanent formal soundness, proof-kernel, lifter, solver, and compile-time reflection regression suite.
///
/// Locks every soundness defect uncovered during the full `std/formal/` + `std/compiler/egraph.al` audit
/// plus widened boundary, metamorphic, and compile-time `#assert(reflect.*)` layout/object-model gates.
proven mod al.tests.formal_soundness

use al.std.compiler.egraph
use al.std.core.byte_writer
use al.std.core.endian
use al.std.formal.arm64_lift
use al.std.formal.cdcl
use al.std.formal.cdcl_t
use al.std.formal.checked_buf
use al.std.formal.checked_math
use al.std.formal.contracts
use al.std.formal.diff_graph
use al.std.formal.diff_spfa
use al.std.formal.euf
use al.std.formal.farkas
use al.std.formal.fingerprint_set
use al.std.formal.ic3_frames
use al.std.formal.ieee_fp
use al.std.formal.kernel
use al.std.formal.kernel_conv
use al.std.formal.kernel_term
use al.std.formal.llvm_ir_lift
use al.std.formal.llvm_tv
use al.std.formal.lrat
use al.std.formal.lrat_stream_rat
use al.std.formal.model_eval
use al.std.formal.octagon
use al.std.formal.octagon_witness
use al.std.formal.rup
use al.std.formal.sat
use al.std.formal.simplex_lra
use al.std.formal.smt
use al.std.formal.smt_solver
use al.std.formal.smt_workspace
use al.std.formal.tactics
use al.std.formal.verdict
use al.std.formal.weak_memory
use al.std.formal.witness
use al.std.text.ascii_num

// Compile-time layout, linearity & object-model gates across core formal types
#assert(reflect.sizeOf(ProofVerdict) == 16)
#assert(reflect.isValueType(ProofVerdict))
#assert(!reflect.isLinear(ProofVerdict))
#assert(reflect.sizeOf(CheckedI64) == 16)
#assert(reflect.sizeOf(CheckedU32Writer) == 16)
#assert(reflect.sizeOf(CheckedByteWriter) == 16)
#assert(reflect.isValueType(CheckedByteWriter))
#assert(!reflect.isLinear(CheckedByteWriter))
#assert(reflect.sizeOf(FarkasCheck) == 24)
#assert(reflect.isValueType(FarkasCheck))
#assert(reflect.sizeOf(Rational) == 16)
#assert(reflect.sizeOf(ParsedU64) == 24)
#assert(reflect.sizeOf(ParsedI64) == 24)
#assert(reflect.sizeOf(ContractWitness) == 24)
#assert(reflect.sizeOf(NonZeroU64) == 16)
#assert(reflect.sizeOf(ProofWitness) == 8)
#assert(reflect.isLinear(ProofWitness))
#assert(reflect.isLinear(VerifiedHandle))

suite "Formal Soundness & Proof-Checking Regression Suite" {
    test "SimplexLra / SimplexSolver / Tactics.omega: empty boxes, <-1e12 slacks, i64 overflow & Rational.cmp" {
        var num = Span<i64>(stack: 4)
        var den = Span<i64>(stack: 4)

        // 1. Contradictory empty box 10 <= x <= 5 (nRows = 0) MUST be proven UNSAT, never SAT
        let emptyV: ProofVerdict = SimplexLra.checkLraVerdict(nVars: 1, nRows: 0, [0], [0], [10], [5], &num, &den)
        expect(emptyV.isProven && !SimplexLra.checkLra(nVars: 1, nRows: 0, [0], [0], [10], [5], &num, &den))

        // 2. Tactics.omega MUST NOT prove false goal x <= -3e12 when x = -2e12 satisfies hyp x <= -1.5e12
        let hypA: Span<i64> = [1, 1]
        let hypB: Span<i64> = [-1_500_000_000_000, -1_500_000_000_000]
        let lo: Span<i64> = [-2_000_000_000_000]
        let hi: Span<i64> = [0]
        expect(!Tactics.omega(nVars: 1, nHyps: 2, hypA, hypB, lo, hi, [1], goalRhs: -3_000_000_000_000))

        // 3. Tactics.omega STILL proves genuine theorems over large negative numbers (x <= -1.5e12 => x <= -1.4e12)
        expect(Tactics.omega(nVars: 1, nHyps: 2, hypA, hypB, lo, hi, [1], goalRhs: -1_400_000_000_000))

        // 4. Tactics.omega fails closed on goalRhs == i64.max overflow (never wraps to bogus proof)
        expect(!Tactics.omega(nVars: 1, nHyps: 1, [1], [10], [0], [10], [1], goalRhs: CheckedI64.maxVal))

        // 5. SimplexLra fails closed to unknown(.arithmeticOverflow) on 10^12 * 18_446_744 wrap (never bogus SAT)
        let ovfV: ProofVerdict = SimplexLra.checkLraVerdict(
            nVars: 1, nRows: 1, [1_000_000_000_000], [0], [18_446_744], [20_000_000], &num, &den
        )
        expect(ovfV.isUnknown && ovfV.reason == .arithmeticOverflow)

        // 6. Rational.cmp exact 128-bit cross-product comparison (0.333 < 0.666 without i64 wrap)
        let r1 = Rational(num: 1_000_000_000_000, den: 3_000_000_000_001)
        let r2 = Rational(num: 2_000_000_000_000, den: 3_000_000_000_003)
        expect(Rational.cmp(r1, r2) == -1 && Rational.cmp(r2, r1) == 1 && Rational.cmp(r1, r1) == 0)
    }

    test "MlttKernel rejects reflectLrat proofs of Eq(Nat, 0, 1), Bottom, and unknown defEq tags" {
        var nodes = Span<u32>(capacity: 4096)
        var meta: Span<u32> = [0, 0]
        var ctx = Span<u32>(stack: 16)
        MlttKernel.initArena(maxNodes: 1024, &meta)
        let natTy: u32 = MlttKernel.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
        let z: u32 = MlttKernel.mkNatLit(0, &nodes, &meta)
        let o: u32 = MlttKernel.mkNatLit(1, &nodes, &meta)
        let eq01: u32 = MlttKernel.mkEq(ty: natTy, lhs: z, rhs: o, &nodes, &meta)
        let prop0: u32 = MlttKernel.mkSort(0, &nodes, &meta)
        let bottom: u32 = MlttKernel.mkPi(dom: prop0, cod: MlttKernel.mkVar(0, &nodes, &meta), &nodes, &meta)
        var cnf: Span<u32> = [2, 0, 3, 0, 0, 0]
        var offs: Span<u32> = [0, 0, 0, 0]
        let lrat: Span<u32> = [3, 0, 1, 2, 0]
        let pf01: u32 = MlttKernel.reflectLrat(
            propTy: eq01, &cnf, origCnfLen: 4, &offs, lrat, proofLen: 5, numVars: 1, &nodes, &meta
        )
        var cnf2: Span<u32> = [2, 0, 3, 0, 0, 0]
        var offs2: Span<u32> = [0, 0, 0, 0]
        let pfBot: u32 = MlttKernel.reflectLrat(
            propTy: bottom, &cnf2, origCnfLen: 4, &offs2, lrat, proofLen: 5, numVars: 1, &nodes, &meta
        )
        // Genuine reflexive equality Eq(Nat, 1, 1) with valid LRAT still mints and checks cleanly
        let eq11: u32 = MlttKernel.mkEq(ty: natTy, lhs: o, rhs: o, &nodes, &meta)
        var cnf3: Span<u32> = [2, 0, 3, 0, 0, 0]
        var offs3: Span<u32> = [0, 0, 0, 0]
        let pf11: u32 = MlttKernel.reflectLrat(
            propTy: eq11, &cnf3, origCnfLen: 4, &offs3, lrat, proofLen: 5, numVars: 1, &nodes, &meta
        )
        expect(pf01 == TermTag.invalid() && pfBot == TermTag.invalid())
        expect(pf11 != TermTag.invalid() && MlttKernel.check(term: pf11, expectedTy: eq11, &ctx, ctxLen: 0, &nodes, &meta))
    }

    test "LlvmIrLift refutes unsound add -> add nuw, parses negative constants, and checks iN width" {
        var model = Span<u64>(stack: 8)
        var stats = Span<u32>(stack: 4)
        let empty: Span<u8> = ""

        // 1. Adding `nuw` without overflow precondition MUST be refuted (p0 + p1 can wrap in i8!)
        let srcAdd: Span<u8> = "  %0 = add i8 %p0, %p1\n  ret i8 %0\n"
        let tgtNuw: Span<u8> = "  %0 = add nuw i8 %p0, %p1\n  ret i8 %0\n"
        expect(LlvmIrLift.validateBodies(srcAdd, srcLen: srcAdd.count, tgtNuw, tgtLen: tgtNuw.count, empty, preLen: 0, bits: 8, &model, &stats) == TvVerdict.refuted)

        // 2. Adding `nuw` WITH valid precondition p0 <= 100 && p1 <= 100 MUST certify!
        let preSafe: Span<u8> = "(assert (bvule p0 (_ bv100 8)))\n(assert (bvule p1 (_ bv100 8)))"
        expect(LlvmIrLift.validateBodies(srcAdd, srcLen: srcAdd.count, tgtNuw, tgtLen: tgtNuw.count, preSafe, preLen: preSafe.count, bits: 8, &model, &stats) == TvVerdict.certified)

        // 3. Negative literal `-1` MUST NOT equal `+1`, and MUST equal `sub %p0, 1`!
        let addNeg1: Span<u8> = "  %0 = add i8 %p0, -1\n  ret i8 %0\n"
        let addPos1: Span<u8> = "  %0 = add i8 %p0, 1\n  ret i8 %0\n"
        let subPos1: Span<u8> = "  %0 = sub i8 %p0, 1\n  ret i8 %0\n"
        expect(LlvmIrLift.validateBodies(addNeg1, srcLen: addNeg1.count, addPos1, tgtLen: addPos1.count, empty, preLen: 0, bits: 8, &model, &stats) == TvVerdict.refuted)
        expect(LlvmIrLift.validateBodies(addNeg1, srcLen: addNeg1.count, subPos1, tgtLen: subPos1.count, empty, preLen: 0, bits: 8, &model, &stats) == TvVerdict.certified)

        // 4. Mismatched IR width (`i32` on `bits: 8`) fails closed to unknown
        let badWidth: Span<u8> = "  %0 = add i32 %p0, 1\n  ret i32 %0\n"
        expect(LlvmIrLift.validateBodies(badWidth, srcLen: badWidth.count, addPos1, tgtLen: addPos1.count, empty, preLen: 0, bits: 8, &model, &stats) == TvVerdict.unknown)

        // 5. LlvmTv.verifyNuwAdd8 respects exact (200, 10) -> certified, (200, 60) -> refuted
        expect(LlvmTv.verifyNuwAdd8(xMax: 200, yMax: 10, &model, &stats) == TvVerdict.certified)
        expect(LlvmTv.verifyNuwAdd8(xMax: 200, yMax: 60, &model, &stats) == TvVerdict.refuted)
    }

    test "Arm64Lift handles LSL #12, rejects BRK #0 with rd==31, and rejects SP in ADD imm" {
        var model = Span<u64>(stack: 8)
        var stats = Span<u32>(stack: 4)
        let empty: Span<u8> = ""

        // 1. ADD x0, x0, #1, LSL #12 (0x9140_0400) adds 4096, NOT 1!
        let add4096: Span<u32> = [0x9140_0400, 0xD65F_03C0]
        let spec1: Span<u8> = "(bvadd p0 (_ bv1 16))"
        let spec4096: Span<u8> = "(bvadd p0 (_ bv4096 16))"
        expect(Arm64Lift.certifyArm64AgainstSpec(add4096, insnCount: 2, empty, preLen: 0, spec1, specLen: spec1.count, bits: 16, &model, &stats) == TvVerdict.refuted)
        expect(Arm64Lift.certifyArm64AgainstSpec(add4096, insnCount: 2, empty, preLen: 0, spec4096, specLen: spec4096.count, bits: 16, &model, &stats) == TvVerdict.certified)

        // 2. BRK #0 (0xD420_001F, low 5 bits == 31) MUST fail closed to unknown (never skipped as NOP!)
        let brkCode: Span<u32> = [0xD420_001F, 0xD65F_03C0]
        let specP0: Span<u8> = "p0"
        expect(Arm64Lift.certifyArm64AgainstSpec(brkCode, insnCount: 2, empty, preLen: 0, specP0, specLen: specP0.count, bits: 8, &model, &stats) == TvVerdict.unknown)

        // 3. ADD x0, sp, #0 (0x9100_03E0) reads SP, NOT XZR -> MUST fail closed to unknown!
        let spCode: Span<u32> = [0x9100_03E0, 0xD65F_03C0]
        let specZero: Span<u8> = "(_ bv0 8)"
        expect(Arm64Lift.certifyArm64AgainstSpec(spCode, insnCount: 2, empty, preLen: 0, specZero, specLen: specZero.count, bits: 8, &model, &stats) == TvVerdict.unknown)
    }

    test "SmtSolver: SMT-LIB2 bvsdiv(-5, 0) == +1, OOB extract rejected, >128-bit hex exact" {
        var model = Span<u64>(stack: 8)
        var stats: Span<u32> = [0, 0, 0, 0]

        // 1. SMT-LIB2: bvsdiv(-5, 0) == +1 (SAT!) and bvsdiv(+5, 0) == -1 (SAT!)
        let qDivNeg: Span<u8> = b"(set-logic QF_BV)(assert (= (bvsdiv (_ bv251 8) (_ bv0 8)) (_ bv1 8)))(check-sat)"
        let qDivPos: Span<u8> = b"(set-logic QF_BV)(assert (= (bvsdiv (_ bv5 8) (_ bv0 8)) (_ bv255 8)))(check-sat)"
        expect(SmtSolver.checkScript(qDivNeg, srcLen: qDivNeg.count, maxConflicts: 1000, certifyRup: true, &model, &stats) == 1)
        expect(SmtSolver.checkScript(qDivPos, srcLen: qDivPos.count, maxConflicts: 1000, certifyRup: true, &model, &stats) == 1)

        // 2. Out-of-bounds ((_ extract 15 8) x) on 8-bit x MUST be rejected as parse error (2 = UNKNOWN)!
        let qBadExt: Span<u8> = b"(set-logic QF_BV)(declare-const x (_ BitVec 8))(declare-const y (_ BitVec 8))(assert (= x #xAA))(assert (= y #x55))(assert (= ((_ extract 15 8) x) #x55))(check-sat)"
        expect(SmtSolver.checkScript(qBadExt, srcLen: qBadExt.count, maxConflicts: 1000, certifyRup: true, &model, &stats) == 2)

        // 3. 132-bit hex constant 2^128 != 0 MUST be UNSAT (0), NOT truncated to 0!
        let qWide: Span<u8> = b"(set-logic QF_BV)(assert (= #x100000000000000000000000000000000 #x000000000000000000000000000000000))(check-sat)"
        expect(SmtSolver.checkScript(qWide, srcLen: qWide.count, maxConflicts: 1000, certifyRup: true, &model, &stats) == 0)
    }

    test "CdclEngine, LratStreamRat, WeakMemory, FingerprintSet, QfBvBlaster, IeeeFp & EGraph soundness" {
        // 1. CdclEngine fails closed to 2 (UNKNOWN) on >4096-lit clause (NEVER splits into UNSAT!)
        var bigCnf = Span<u32>(heap: 4100)
        for i in 0..4096 {
            bigCnf[i] = 2
        }
        bigCnf[4096] = 3
        bigCnf[4097] = 0
        var vals = Span<u8>(stack: 8)
        expect(CdclEngine.solve(bigCnf, cnfLen: 4098, numVars: 1, maxConflicts: 100, &vals) == 2)

        // 2. LratStreamRat.compactArena preserves live clauses even with out-of-order CIDs
        var arena: Span<u32> = [2, 4, 0, 3, 5, 0]
        var offs = Span<usize>(stack: 12)
        FreshScratch.zeroUsize(&offs)
        offs[10] = 1
        offs[5] = 4
        expect(LratStreamRat.compactArena(&arena, &offs, maxCid: 10) == 6)
        let s10: usize = offs[10] -% 1
        let s5: usize = offs[5] -% 1
        expect(arena[s10] == 2 && arena[s10 +% 1] == 4 && arena[s5] == 3 && arena[s5 +% 1] == 5)

        // 3. WeakMemoryChecker allows (1, 0) on misplaced release fence BEFORE write(x=1),
        //    and forbids (1, 0) on properly placed release fence BETWEEN write(x=1) and write(y=1)!
        let badFence: Span<u32> = [
            0, 2, 0, 2, 0, 0,
            0, 1, 0, 0, 1, 0,
            0, 1, 1, 0, 1, 0,
            1, 0, 1, 1, 0, 0,
            1, 0, 0, 0, 0, 1
        ]
        let goodFence: Span<u32> = [
            0, 1, 0, 0, 1, 0,
            0, 2, 0, 2, 0, 0,
            0, 1, 1, 0, 1, 0,
            1, 0, 1, 1, 0, 0,
            1, 0, 0, 0, 0, 1
        ]
        var wmOut = Span<u32>(stack: 32)
        var wmStats: Span<u32> = [0, 0]
        let _r1: u32 = WeakMemoryChecker.explore(badFence, numEvents: 5, numLocs: 2, numRegs: 2, &wmOut, &wmStats)
        expect(WeakMemoryChecker.hasOutcome2(wmOut, count: wmStats[1] as usize, 1, 0))
        let _r2: u32 = WeakMemoryChecker.explore(goodFence, numEvents: 5, numLocs: 2, numRegs: 2, &wmOut, &wmStats)
        expect(!WeakMemoryChecker.hasOutcome2(wmOut, count: wmStats[1] as usize, 1, 0))

        // 4. FingerprintSet fails closed (.full) on full table without corrupting slot 0
        var ctrl = Span<u8>(stack: 32)
        var slots = Span<u64>(stack: 32)
        FreshScratch.zeroU8(&ctrl)
        for i in 0..32 {
            slots[i] = 0
        }
        for i in 0..16 {
            expect(FingerprintSet.insertStatus(&ctrl, &slots, cap: 16, lo: i as u64, hi: 0x100 +% (i as u64)) == InsertStatus.inserted)
        }
        expect(FingerprintSet.insertStatus(&ctrl, &slots, cap: 16, lo: 999, hi: 0x999) == InsertStatus.full)
        expect(FingerprintSet.contains(ctrl, slots, cap: 16, lo: 0, hi: 0x100))

        // 5. QfBvBlaster latches overflow when cnf fills up
        var tinyCnf = Span<u32>(stack: 4)
        var qSt: Span<u32> = [1, 0, 0]
        let v0: u32 = QfBvBlaster.allocBv(&qSt, width: 1)
        QfBvBlaster.addClause1(&tinyCnf, &qSt, v0 << 1)
        QfBvBlaster.addClause1(&tinyCnf, &qSt, v0 << 1)
        expect(!QfBvBlaster.hasOverflow(qSt))
        QfBvBlaster.addClause1(&tinyCnf, &qSt, (v0 << 1) | 1)
        expect(QfBvBlaster.hasOverflow(qSt))

        // 6. IeeeFp.soundRoundErrorFloor saturates instead of wrapping u64.max -> 0
        expect(IeeeFp.soundRoundErrorFloor(maxMagScaled: 0xFFFF_FFFF_FFFF_FFFF, unitEpsShift: 11, ftzFloorScaled: 0) == 0x0020_0000_0000_0000)

        // 7. EGraph congruence closure merges x+1 == y+1 after merge(x, y) & folds 0 + x == x
        var egNodes = Span<u64>(stack: 128)
        var egUf = Span<u32>(stack: 32)
        var egMeta: Span<u32> = [0, 0]
        let ex: u32 = EGraph.addNode(op: EOp.symVar(), lhs: 0, rhs: 0, &egNodes, &egUf, &egMeta)
        let ey: u32 = EGraph.addNode(op: EOp.symVar(), lhs: 1, rhs: 0, &egNodes, &egUf, &egMeta)
        let ec0: u32 = EGraph.addNode(op: EOp.constVal(), lhs: 0, rhs: 0, &egNodes, &egUf, &egMeta)
        let ec1: u32 = EGraph.addNode(op: EOp.constVal(), lhs: 1, rhs: 0, &egNodes, &egUf, &egMeta)
        let ex1: u32 = EGraph.addNode(op: EOp.add(), lhs: ex as u64, rhs: ec1 as u64, &egNodes, &egUf, &egMeta)
        let ey1: u32 = EGraph.addNode(op: EOp.add(), lhs: ey as u64, rhs: ec1 as u64, &egNodes, &egUf, &egMeta)
        let ezx: u32 = EGraph.addNode(op: EOp.add(), lhs: ec0 as u64, rhs: ex as u64, &egNodes, &egUf, &egMeta)
        let _mg: u32 = EGraph.merge(ex, ey, &egUf)
        let _it: usize = EGraph.saturate(maxIters: 4, &egNodes, &egUf, &egMeta)
        expect(EGraph.find(ex1, &egUf) == EGraph.find(ey1, &egUf))
        expect(EGraph.find(ezx, &egUf) == EGraph.find(ex, &egUf))
    }

    test "TCB FarkasKernel, replayable OctagonWitness, Ic3 aux-var separation, WeakMemory RMW & Endian" {
        // 1. FarkasKernel verifies genuine duals, rejects forged/negative duals, fails closed on overflow
        let fOk: FarkasCheck = FarkasKernel.evaluateDual(
            nVars: 2, nRows: 3, [1, 1, -1, 0, 0, -1], [4, -3, -3], [0, 0], [10, 10], dualY: [1, 1, 1]
        )
        let fBad: ProofVerdict = FarkasKernel.verifyInfeasible(nVars: 1, nRows: 1, [1], [5], [0], [10], dualY: [1])
        let fNeg: ProofVerdict = FarkasKernel.verifyInfeasible(nVars: 1, nRows: 1, [1], [5], [0], [10], dualY: [-1])
        expect(fOk.verdict.isProven && fOk.dualRhs == -2 && fBad.isRefuted && fNeg.isUnknown)

        // 2. OctagonWitness extracts & independently replays Miné tightening witnesses (x0 <= 3, x1 <= 4 => x0+x1 <= 7)
        var oSrc = Span<u32>(stack: 16)
        var oDst = Span<u32>(stack: 16)
        var oWt = Span<i64>(stack: 16)
        var oEc: Span<usize> = [0]
        oSrc[0] = 1
        oDst[0] = 0
        oWt[0] = 7
        oSrc[1] = 3
        oDst[1] = 2
        oWt[1] = 9
        oEc[0] = 2
        var pU = Span<u32>(stack: 8)
        var pV = Span<u32>(stack: 8)
        var pLens: Span<usize> = [0, 0]
        let ov: ProofVerdict = OctagonWitness.proveSumCertified(
            numVars: 2, edgeCount: oEc[0], oSrc, oDst, oWt, u: 0, v: 1, bound: 7, &pU, &pV, &pLens
        )
        let ovBad: ProofVerdict = OctagonWitness.replayTightenedSum(
            numVars: 2, edgeCount: oEc[0], oSrc, oDst, oWt, u: 0, v: 1, bound: 6, pU, lenU: pLens[0], pV, lenV: pLens[1]
        )
        expect(ov.isProven && pLens[0] == 1 && pLens[1] == 1 && ovBad.isRefuted)

        // 3. Ic3Frames.appendPrimedCnfWithAux shifts aux vars (v > numLatches) without colliding with transCnf
        let badCnf: Span<u32> = [2, 6, 0]
        var dstCnf = Span<u32>(stack: 8)
        var dstPos: Span<usize> = [0]
        expect(Ic3Frames.appendPrimedCnfWithAux(badCnf, len: 3, numLatches: 1, auxShift: 10, &dstCnf, &dstPos))
        // Latch var 1 (lit 2) -> primed var 2 (lit 4); aux var 3 (lit 6) -> var 13 (lit 26)!
        expect(dstPos[0] == 3 && dstCnf[0] == 4 && dstCnf[1] == 26 && dstCnf[2] == 0)

        // 4. WeakMemory C11/RC11 release sequence through relaxed RMW:
        //    T0: write(x=1, rlx), write(y=1, rel) | T1: r0=rmw(y=2, rlx) | T2: r1=read(y, acq), r2=read(x, rlx)
        //    When T1's RMW reads y=1 (r0=1) from T0's release write AND T2 reads y=2 (r1=2), T2 MUST see x=1 (r2=1);
        //    outcome (r0=1, r1=2, r2=0) is FORBIDDEN under C11/RC11!
        let relSeq: Span<u32> = [
            0, 1, 0, 0, 1, 0,
            0, 1, 1, 2, 1, 0,
            1, 3, 1, 0, 2, 0,
            2, 0, 1, 1, 0, 1,
            2, 0, 0, 0, 0, 2
        ]
        var rsOut = Span<u32>(stack: 128)
        var rsStats: Span<u32> = [0, 0, 0]
        let rsRc: u32 = WeakMemoryChecker.explore(relSeq, numEvents: 5, numLocs: 2, numRegs: 3, &rsOut, &rsStats)
        var sawForbidden = false
        var sawValidChain = false
        for i in 0..(rsStats[1] as usize) {
            let b: usize = i *% 3
            if rsOut[b] == 1 && rsOut[b +% 1] == 2 && rsOut[b +% 2] == 0 {
                sawForbidden = true
            }
            if rsOut[b] == 1 && rsOut[b +% 1] == 2 && rsOut[b +% 2] == 1 {
                sawValidChain = true
            }
        }
        expect(rsRc == 0 && !sawForbidden && sawValidChain)

        // 5. Endian loadBE24 / storeBE24 / loadBE31 / storeLE16 round-trip
        var eb = Span<u8>(stack: 8)
        expect(Endian.storeBE24(&eb, at: 0, 0x0012_3456) == 3 && Endian.loadBE24(eb, at: 0) == 0x12_3456)
        let _s4: usize = Endian.storeBE32(&eb, at: 4, 0x8000_0007)
        expect(Endian.loadBE31(eb, at: 4) == 7)
        expect(Endian.storeLE16(&eb, at: 0, 0xBEEF) == 2 && Endian.loadLE16(eb, at: 0) == 0xBEEF)
    }

    test "TCB ModelEvalKernel, CdclEngine.solveCertified, RupChecker.verifyUnsatVerdict & CheckedByteWriter" {
        // 1. CdclEngine.solveCertified certifies both RUP-verified UNSAT and ModelEval-verified SAT
        let unsatCnf: Span<u32> = [2, 4, 0, 3, 4, 0, 2, 5, 0, 3, 5, 0]
        var vals = Span<u8>(stack: 8)
        var rup = Span<u32>(stack: 64)
        var rupLen: Span<usize> = [0]
        let vUnsat: ProofVerdict = CdclEngine.solveCertified(
            unsatCnf, cnfLen: 12, numVars: 2, maxConflicts: 100, &vals, &rup, &rupLen
        )
        let vRup: ProofVerdict = RupChecker.verifyUnsatVerdict(
            unsatCnf, cnfLen: 12, rup, rupLen: rupLen[0], numVars: 2
        )
        let vBadRup: ProofVerdict = RupChecker.verifyUnsatVerdict(
            [2, 0], cnfLen: 2, [3, 2, 0, 0], rupLen: 4, numVars: 1
        )
        expect(vUnsat.isProven && vRup.isProven && vBadRup.isUnknown)

        let satCnf: Span<u32> = [2, 4, 0, 3, 4, 0]
        let vSat: ProofVerdict = CdclEngine.solveCertified(
            satCnf, cnfLen: 6, numVars: 2, maxConflicts: 100, &vals, &rup, &rupLen
        )
        expect(vSat.isRefuted && ModelEvalKernel.verifyCnfModel(satCnf, cnfLen: 6, numVars: 2, vals).isProven)

        // 2. CheckedByteWriter poison-latched emission
        var bwBuf = Span<u8>(stack: 8)
        var bw = CheckedByteWriter()
        expect(bw.putSlice(&bwBuf, b"ok:") && bw.putI64(&bwBuf, -7) && bw.isHealthy && bw.len == 5)
        expect(!bw.putSlice(&bwBuf, b"overflow") && bw.poisoned && bw.len == 5)
    }

    test "Wave 4A shared DiffSpfa CSR+SPFA and SmtWorkspace batch zero-reallocation reuse" {
        // 1. DiffSpfa sparse 32-node chain proves x31 - x0 <= -31 via CSR+SPFA
        var cSrc = Span<u32>(stack: 32)
        var cDst = Span<u32>(stack: 32)
        var cWt = Span<i64>(stack: 32)
        for i in 0..31 {
            cSrc[i] = i as u32
            cDst[i] = (i +% 1) as u32
            cWt[i] = -1
        }
        var path = Span<u32>(stack: 64)
        let pLen: usize = DiffGraph.proveUpperBound(
            numNodes: 32, edgeCount: 31, cSrc, cDst, cWt, fromNode: 0, toNode: 31, bound: -31, &path
        )
        expect(pLen == 31 && DiffGraph.replayDiffPath(
            numNodes: 32, edgeCount: 31, cSrc, cDst, cWt, path, pathLen: pLen, fromNode: 0, toNode: 31, bound: -31
        ))

        // 2. Reusable SmtWorkspace 12 MiB slabs serve multiple SAT & RUP-certified UNSAT queries with zero stale leakage
        var bitPool = Span<u32>(heap: SmtWorkspace.bitPoolCap)
        var cnf = Span<u32>(heap: SmtWorkspace.cnfCap)
        var rupBuf = Span<u32>(heap: SmtWorkspace.rupCap)
        var m = Span<u64>(stack: 8)
        var st: Span<u32> = [0, 0, 0, 0]
        let qSat: Span<u8> = b"(set-logic QF_BV)(declare-const x (_ BitVec 8))(assert (= (bvadd x (_ bv3 8)) (_ bv10 8)))(check-sat)"
        let qUnsat: Span<u8> = b"(set-logic QF_BV)(declare-const x (_ BitVec 8))(assert (not (= (bvadd x (_ bv1 8)) (bvadd (_ bv1 8) x))))(check-sat)"
        let r1: u32 = SmtSolver.checkScriptWithSlabs(
            qSat, srcLen: qSat.count, maxConflicts: 5000, certifyRup: true,
            &bitPool, &cnf, &rupBuf, &m, &st
        )
        expect(r1 == 1 && m[0] == 7)
        let r2: u32 = SmtSolver.checkScriptWithSlabs(
            qUnsat, srcLen: qUnsat.count, maxConflicts: 5000, certifyRup: true,
            &bitPool, &cnf, &rupBuf, &m, &st
        )
        expect(r2 == 0 && st[1] > 0)
        let r3: u32 = SmtSolver.checkScriptWithSlabs(
            qSat, srcLen: qSat.count, maxConflicts: 5000, certifyRup: true,
            &bitPool, &cnf, &rupBuf, &m, &st
        )
        expect(r3 == 1 && m[0] == 7)
        bitPool.deallocate()
        cnf.deallocate()
        rupBuf.deallocate()
    }
}
