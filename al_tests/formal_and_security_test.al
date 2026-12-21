/// Pure-`al` cross-subsystem formal & security regression suite (`al_tests/formal_and_security_test.al`).
///
/// End-to-end verification under `al_pure test --auto` (zero Swift, zero C) locking regressions for:
/// `AL-SEC-05`, `AL-SEC-08`, `AL-SEC-23`, `AL-SEC-24`, `AL-SEC-28`, `AL-SEC-29`,
/// `AL-SEC-36`, `AL-SEC-37`, `AL-SEC-41`, `AL-SEC-42`, `AL-BUG-25`, `AL-BUG-26`, and `AL-BUG-34`.
safe mod al.tests.formal_and_security

use al.std.compiler.egraph
use al.std.compiler.metal_emit
use al.std.compiler.tpde_arm64
use al.std.compiler.wasm_emit
use al.std.diagnostics.analyzer
use al.std.diagnostics.sarif
use al.std.graphics.sdf.signed_distance
use al.std.meta.macros
use al.std.tools.bindgen
use al.std.tools.harness
use al.std.tools.lsp
use al.std.tools.mutate
use al.std.tools.pkg

suite "al_tests.formal_and_security — Pure-al End-to-End Security & Compiler Regression Suite" {
    test "AL-SEC-05/23/24/28/29: GPU race, macro hygiene, TPDE ASRV & Seam subtyping" {
        let gpuOk: bool = MetalGpuAnalyzer.affineCanCollide(stride1: 2, offset1: 0, stride2: 1, offset2: 0, groupSize: 64)
            && MetalGpuAnalyzer.checkBarrier(
            cfUniformity: GpuLattice.uniform(),
            barrierScope: GpuLattice.scopeSimdgroup(),
            memSpaceScope: GpuLattice.scopeThreadgroup()
        ) == 2
        var mOut: Span<u8> = Span<u8>(stack: 64)
        var mLen: Span<usize> = [0]
        let pSpan: Span<u32> = [0, 1]
        let aSpan: Span<u32> = [0, 1]
        let macroOk: bool = MacroExpander.expandDeclarative(
            "a +% s.a".utf8, "a".utf8, pSpan, "9".utf8, aSpan, paramCount: 1, &mOut, &mLen
        ) && mLen[0] == 10 && !MacroExpander.scopesResolve(defScopes: 3, refScopes: 1)
        var code: Span<u32> = Span<u32>(stack: 4)
        var pos: Span<usize> = [0]
        let tpdeOk: bool = TpdeArm64.emitShr(isSigned: true, is64: true, rd: 0, rn: 0, rm: 1, &code, &pos)
            && code[0] == 0x9AC1_2800
            && !SeamTable.canHotPatch(
            oldAbiHash: 1, newAbiHash: 1, oldEffects: 1, newEffects: 3,
            preImplied: true, postImplied: true, oldLayoutHash: 1, newLayoutHash: 1, hasVerifiedLens: false
        )
        expect(gpuOk)
        expect(macroOk)
        expect(tpdeOk)
    }

    test "AL-SEC-36/37/41/42: diamond attenuation, proof-carrying bindgen & mutation oracle" {
        var eff: Span<u32> = Span<u32>(stack: 5)
        let edges: Span<u32> = [0, 1, 7, 1, 3, 7, 3, 4, 7, 0, 2, 0, 2, 3, 7]
        let pkgOk: bool = CapabilityGraph.attenuateFixpoint(
            nodeCount: 5, rootCaps: 7, edges, edgeCount: 5, &eff
        ) && eff[4] == 0
        let mutOk: bool = MutationOracle.classify(
            smtStatus: MutVerdict.smtUnknownOrTimeout(), equivProven: false, requiresIsSat: true, testFailed: false
        ) == MutVerdict.uncoveredTimeout()
            && MutationOracle.classify(
            smtStatus: MutVerdict.smtProven(), equivProven: true, requiresIsSat: false, testFailed: false
        ) == MutVerdict.survived()
        var swBuf: Span<u8> = Span<u8>(stack: 256)
        var swLen: Span<usize> = [0]
        let bgOk: bool = BindgenEmitter.emitCheckedSwiftWrapper(
            "f".utf8, "x: Int64".utf8, "Int64".utf8, "x >= 0".utf8, "x".utf8, &swBuf, &swLen
        ) && swLen[0] > 70
        expect(pkgOk)
        expect(mutOk)
        expect(bgOk)
    }

    test "AL-SEC-08 & AL-BUG-25/26/34: dudect control, span-free LSP, smoothstep, Wasm, EGraph & SARIF" {
        let h1: u64 = LspEngine.hashSpanFree("fun f() -> i64 { 1 }".utf8)
        let h2: u64 = LspEngine.hashSpanFree("\n\n  fun f() -> i64 { 1 }\n".utf8)
        let sDeg: f32 = SignedDistance.smoothstep(5.0, 5.0, 5.0)
        let lspSdfOk: bool = h1 == h2 && sDeg == 1.0
        var wBuf: Span<u8> = Span<u8>(stack: 8)
        var wPos: Span<usize> = [0]
        let wasmOk: bool = WasmEmitter.emitSignedAwareOp(opKind: 3, isSigned: true, is64Bit: true, &wBuf, &wPos)
            && wBuf[0] == WasmOp.i64ShrS()
        let aS: Span<f64> = [10.0, 11.0, 10.0, 9.0]
        let bS: Span<f64> = [10.0, 9.0, 11.0, 10.0]
        let caps: Span<f64> = [15.0, 20.0, 25.0, 30.0, 40.0]
        let ctOk: bool = DudectStats.verifyWithControl(
            aS, bS, sampleCount: 4, caps, capCount: 5, controlAbsT: 12.0, threshold: 4.5
        ) && !DudectStats.verifyWithControl(
            aS, bS, sampleCount: 4, caps, capCount: 5, controlAbsT: 1.0, threshold: 4.5
        )
        var nodes: Span<u64> = Span<u64>(stack: 64)
        var uf: Span<u32> = Span<u32>(stack: 16)
        var meta: Span<u32> = [0, 0]
        let x: u32 = EGraph.addNode(op: EOp.symVar(), lhs: 0, rhs: 0, &nodes, &uf, &meta)
        let xx: u32 = EGraph.addNode(op: EOp.bitXor(), lhs: x as u64, rhs: x as u64, &nodes, &uf, &meta)
        let _it: usize = EGraph.saturate(maxIters: 4, &nodes, &uf, &meta)
        let egOk: bool = EGraph.bestNodeCost(xx, nodes, nCnt: meta[0] as usize, &uf) == 1
        var sBuf: Span<u8> = Span<u8>(stack: 128)
        var sPos: Span<usize> = [0]
        var fMeta: Span<u32> = Span<u32>(stack: 10)
        var fCnt: Span<usize> = [0]
        let diagOk: bool = AnalyzerReport.pushFinding(
            severity: FindingSeverity.error(), line: 1, col: 1, suppressed: false,
            "r".utf8, "a.al".utf8, "m".utf8, &sBuf, &sPos, &fMeta, &fCnt
        ) && AnalyzerReport.countActive(fMeta, count: fCnt[0], minSeverity: FindingSeverity.error()) == 1
        expect(lspSdfOk)
        expect(wasmOk)
        expect(ctOk)
        expect(egOk)
        expect(diagOk)
    }
}
