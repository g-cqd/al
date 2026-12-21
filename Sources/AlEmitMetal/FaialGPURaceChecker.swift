public import AlCheck
internal import AlParse

/// Compositional GPU data-race & barrier-divergence checker for Metal compute kernels,
/// modeled on **Faial** (Cogumbreiro, Lange, Liew & Zicarelli, CAV 2021) and hardened against all
/// 4 `AL-SEC-05` bypasses:
/// 1. **Dataflow uniformity propagation:** tracks local `let`/`var` bindings derived from `tid`/`gid`
///    (catching `let idx = tid; if idx < 16 { threadgroupBarrier() }`).
/// 2. **Full affine `(stride, offset)` collision analysis:** preserves `stride` (`a * tid + b` with
///    `a != 0`) so `buf[tid * 2]` vs `buf[tid]` is caught as a cross-thread race!
/// 3. **2-iteration loop unrolling:** detects loop back-edge races where a write at the end of
///    iteration `k` collides with a read at the start of iteration `k + 1` without a trailing barrier.
/// 4. **Barrier scope lattice (`simdgroup` vs `threadgroup`):** `simdgroupBarrier` does NOT synchronize
///    cross-SIMD-group threadgroup memory accesses — only `threadgroupBarrier` flushes a threadgroup phase!
public struct GPURaceFinding: Sendable, Equatable {
    public let kernelName: String
    public let phaseIndex: Int
    public let bufferName: String
    public let message: String

    public init(kernelName: String, phaseIndex: Int, bufferName: String, message: String) {
        self.kernelName = kernelName
        self.phaseIndex = phaseIndex
        self.bufferName = bufferName
        self.message = message
    }
}

public enum FaialGPURaceChecker {
    private enum IndexAffinity: Equatable {
        /// `stride * tid + offset` with `stride != 0` — injective across distinct threads `t1 != t2`,
        /// and two accesses own the same slot per thread iff `stride1 == stride2 && offset1 == offset2`.
        case affineOnThreadID(stride: Int64, offset: Int64)
        /// Constant or thread-ID-independent index — every thread hits the SAME slot!
        case uniform
        /// Unclassified / data-dependent index — conservatively treated as potentially colliding.
        case unknown
    }

    private struct PhaseAccess {
        let buffer: String
        let isWrite: Bool
        let affinity: IndexAffinity
    }

    private struct ScanState {
        let kernelName: String
        /// All identifiers currently holding thread-ID-dependent values (dataflow uniformity set).
        var divergentVars: Set<String>
        /// Exact affine expressions known for local bindings (`let idx = tid * 2 + 1`).
        var affineBindings: [String: IndexAffinity]
        var phaseIndex: Int = 0
        var phaseAccesses: [PhaseAccess] = []
        var findings: [GPURaceFinding] = []
    }

    /// Checks all Metal/AGX GPU kernels in `checked` and returns any data-race or barrier-divergence findings.
    public static func audit(_ checked: CheckedModule) -> [GPURaceFinding] {
        var all: [GPURaceFinding] = []
        for decl in checked.module.declarations {
            guard case .function(let fn) = decl, isGPUKernel(fn) else { continue }
            all.append(contentsOf: checkKernel(fn))
        }
        return all
    }

    private static func isGPUKernel(_ fn: FunctionDecl) -> Bool {
        guard let target = fn.target else { return false }
        return target == .metal || target == .agx2 || target == .agx3
    }

    private static func checkKernel(_ fn: FunctionDecl) -> [GPURaceFinding] {
        var tidNames: Set<String> = ["tid", "gid", "thread_id", "threadPositionInGrid"]
        for p in fn.params where p.name.lowercased().contains("tid") || p.name.lowercased().contains("gid") {
            tidNames.insert(p.name)
        }
        var affine: [String: IndexAffinity] = [:]
        for t in tidNames { affine[t] = .affineOnThreadID(stride: 1, offset: 0) }
        var state = ScanState(kernelName: fn.name, divergentVars: tidNames, affineBindings: affine)
        scanBlock(fn.body, inThreadDependentBranch: false, state: &state)
        flushPhase(&state)
        return state.findings
    }

    private static func scanBlock(_ block: BlockExpr, inThreadDependentBranch: Bool, state: inout ScanState) {
        for stmt in block.statements {
            scanStmt(stmt, inThreadDependentBranch: inThreadDependentBranch, state: &state)
        }
        if let trailing = block.trailingExpr {
            scanExpr(trailing, inThreadDependentBranch: inThreadDependentBranch, state: &state)
        }
    }

    private static func updateBinding(
        name: String,
        val: Expr,
        inThreadDependentBranch: Bool,
        state: inout ScanState
    ) {
        let aff = classifyIndex(val, state: state)
        if inThreadDependentBranch {
            state.divergentVars.insert(name)
            state.affineBindings[name] = .unknown
        } else if mentionsDivergent(val, state: state) {
            state.divergentVars.insert(name)
            state.affineBindings[name] = aff
        } else {
            state.divergentVars.remove(name)
            state.affineBindings[name] = .uniform
        }
    }

    private static func scanStmt(_ stmt: Stmt, inThreadDependentBranch: Bool, state: inout ScanState) {
        switch stmt {
            case .indexAssign(let target, let idx, let val):
                scanExpr(val, inThreadDependentBranch: inThreadDependentBranch, state: &state)
                let aff = classifyIndex(idx, state: state)
                state.phaseAccesses.append(PhaseAccess(buffer: target, isWrite: true, affinity: aff))
            case .letBind(let name, _, let val), .varBind(let name, _, let val):
                scanExpr(val, inThreadDependentBranch: inThreadDependentBranch, state: &state)
                updateBinding(name: name, val: val, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            case .assign(let name, _, let val):
                scanExpr(val, inThreadDependentBranch: inThreadDependentBranch, state: &state)
                updateBinding(name: name, val: val, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            case .memberAssign(_, _, _, let val):
                scanExpr(val, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            case .forRange(let fr):
                // 2-iteration unroll (`AL-SEC-05`): catches back-edge races across loop iterations!
                let dep =
                    inThreadDependentBranch
                    || mentionsDivergent(fr.start, state: state)
                    || mentionsDivergent(fr.end, state: state)
                scanBlock(fr.body, inThreadDependentBranch: dep, state: &state)
                scanBlock(fr.body, inThreadDependentBranch: dep, state: &state)
            case .forCond(let fc):
                let branchDep = inThreadDependentBranch || mentionsDivergent(fc.cond, state: state)
                scanBlock(fc.body, inThreadDependentBranch: branchDep, state: &state)
                scanBlock(fc.body, inThreadDependentBranch: branchDep, state: &state)
            case .forIn(let fi):
                scanBlock(fi.body, inThreadDependentBranch: inThreadDependentBranch, state: &state)
                scanBlock(fi.body, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            case .expr(let expr):
                scanExpr(expr, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            case .returnStmt(let expr):
                if let expr { scanExpr(expr, inThreadDependentBranch: inThreadDependentBranch, state: &state) }
            default:
                break
        }
    }

    private enum BarrierScope {
        case threadgroup
        case simdgroup
    }

    private static func scanExpr(_ expr: Expr, inThreadDependentBranch: Bool, state: inout ScanState) {
        switch expr {
            case .call(let callee, _, let args):
                if let scope = barrierScope(callee) {
                    if inThreadDependentBranch {
                        state.findings.append(
                            GPURaceFinding(
                                kernelName: state.kernelName,
                                phaseIndex: state.phaseIndex,
                                bufferName: "<barrier>",
                                message:
                                    "barrier divergence: \(scope == .simdgroup ? "simdgroup" : "threadgroup") barrier inside thread-ID-dependent branch"
                            )
                        )
                    }
                    // AL-SEC-05: Only a full `threadgroupBarrier` synchronizes cross-SIMD-group threadgroup memory!
                    // A `simdgroupBarrier` synchronizes only 32 lanes, NOT the whole threadgroup, so we MUST NOT
                    // flush threadgroup-wide phase accesses on `simdgroupBarrier`.
                    if scope == .threadgroup {
                        flushPhase(&state)
                        state.phaseIndex += 1
                    }
                    return
                }
                for a in args { scanExpr(a.value, inThreadDependentBranch: inThreadDependentBranch, state: &state) }
            case .index(let base, let idx):
                if case .ident(let buf) = base {
                    let aff = classifyIndex(idx, state: state)
                    state.phaseAccesses.append(PhaseAccess(buffer: buf, isWrite: false, affinity: aff))
                }
                scanExpr(idx, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            case .binary(_, let l, let r):
                scanExpr(l, inThreadDependentBranch: inThreadDependentBranch, state: &state)
                scanExpr(r, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            case .unary(_, let inner), .cast(let inner, _):
                scanExpr(inner, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            case .ifExpr(let cond, let thenB, let elseB):
                scanExpr(cond, inThreadDependentBranch: inThreadDependentBranch, state: &state)
                let dep = inThreadDependentBranch || mentionsDivergent(cond, state: state)
                scanBlock(thenB, inThreadDependentBranch: dep, state: &state)
                if let elseB { scanBlock(elseB, inThreadDependentBranch: dep, state: &state) }
            case .block(let b):
                scanBlock(b, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            default:
                break
        }
    }

    private static func flushPhase(_ state: inout ScanState) {
        var byBuffer: [String: [PhaseAccess]] = [:]
        for acc in state.phaseAccesses { byBuffer[acc.buffer, default: []].append(acc) }
        for buf in byBuffer.keys.sorted() {
            guard let accesses = byBuffer[buf] else { continue }
            let writes = accesses.filter(\.isWrite)
            if writes.isEmpty { continue }
            // Rule 1: Writing to a uniform or non-injective index causes a write-write race across threads!
            for w in writes {
                if case .affineOnThreadID = w.affinity { continue }
                state.findings.append(
                    GPURaceFinding(
                        kernelName: state.kernelName,
                        phaseIndex: state.phaseIndex,
                        bufferName: buf,
                        message: "write-write data race on '\(buf)': write index is not provably injective on thread ID"
                    )
                )
                break
            }
            // Rule 2: Two writes with distinct `(stride, offset)` pairs (e.g. `tid * 2` and `tid`) can collide
            // across distinct threads (`t1 * 2 == t2` -> e.g. `t1=1, t2=2`)!
            var reportedWW = false
            for i in 0 ..< writes.count where !reportedWW {
                guard case .affineOnThreadID(let s1, let o1) = writes[i].affinity else { continue }
                for j in (i + 1) ..< writes.count {
                    guard case .affineOnThreadID(let s2, let o2) = writes[j].affinity else { continue }
                    if s1 != s2 || o1 != o2 {
                        state.findings.append(
                            GPURaceFinding(
                                kernelName: state.kernelName,
                                phaseIndex: state.phaseIndex,
                                bufferName: buf,
                                message:
                                    "write-write data race on '\(buf)': distinct affine write patterns (\(s1)*tid+\(o1) vs \(s2)*tid+\(o2)) in phase \(state.phaseIndex)"
                            )
                        )
                        reportedWW = true
                        break
                    }
                }
            }
            // Rule 3: Cross-thread read-write race unless read and write share the EXACT `(stride, offset)` pair!
            for w in writes {
                guard case .affineOnThreadID(let wStride, let wOff) = w.affinity else { continue }
                for other in accesses where !other.isWrite {
                    switch other.affinity {
                        case .affineOnThreadID(let rStride, let rOff) where rStride == wStride && rOff == wOff:
                            continue  // Same thread owns both read and write at identical affine slot.
                        default:
                            state.findings.append(
                                GPURaceFinding(
                                    kernelName: state.kernelName,
                                    phaseIndex: state.phaseIndex,
                                    bufferName: buf,
                                    message:
                                        "read-write data race on '\(buf)': cross-thread read and write in phase \(state.phaseIndex) without threadgroup barrier"
                                )
                            )
                            return
                    }
                }
            }
        }
        state.phaseAccesses.removeAll()
    }

    private static func barrierScope(_ callee: Expr) -> BarrierScope? {
        let name: String? =
            switch callee {
                case .ident(let n): n
                case .member(_, let m): m
                default: nil
            }
        guard let name else { return nil }
        switch name {
            case "threadgroupBarrier", "threadgroup_barrier", "barrier":
                return .threadgroup
            case "simdgroupBarrier", "simdgroup_barrier":
                return .simdgroup
            default:
                return nil
        }
    }

    private static func classifyIndex(_ expr: Expr, state: ScanState) -> IndexAffinity {
        switch expr {
            case .ident(let n):
                if let known = state.affineBindings[n] { return known }
                return state.divergentVars.contains(n) ? .unknown : .uniform
            case .intLit:
                return .uniform
            case .binary(.add, let l, .intLit(let c)), .binary(.addWrap, let l, .intLit(let c)):
                if case .affineOnThreadID(let s, let o) = classifyIndex(l, state: state) {
                    return .affineOnThreadID(stride: s, offset: o &+ c)
                }
                return mentionsDivergent(l, state: state) ? .unknown : .uniform
            case .binary(.sub, let l, .intLit(let c)), .binary(.subWrap, let l, .intLit(let c)):
                if case .affineOnThreadID(let s, let o) = classifyIndex(l, state: state) {
                    return .affineOnThreadID(stride: s, offset: o &- c)
                }
                return mentionsDivergent(l, state: state) ? .unknown : .uniform
            case .binary(.mul, let l, .intLit(let mult)) where mult != 0,
                .binary(.mulWrap, let l, .intLit(let mult)) where mult != 0:
                if case .affineOnThreadID(let s, let o) = classifyIndex(l, state: state) {
                    return .affineOnThreadID(stride: s &* mult, offset: o &* mult)
                }
                return .unknown
            default:
                return mentionsDivergent(expr, state: state) ? .unknown : .uniform
        }
    }

    private static func mentionsDivergent(_ expr: Expr, state: ScanState) -> Bool {
        switch expr {
            case .ident(let n): return state.divergentVars.contains(n)
            case .binary(_, let l, let r):
                return mentionsDivergent(l, state: state) || mentionsDivergent(r, state: state)
            case .unary(_, let i), .cast(let i, _): return mentionsDivergent(i, state: state)
            case .index(let b, let i): return mentionsDivergent(b, state: state) || mentionsDivergent(i, state: state)
            default: return false
        }
    }
}
