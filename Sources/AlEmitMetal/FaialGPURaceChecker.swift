public import AlCheck
internal import AlParse

/// Compositional GPU data-race & barrier-divergence checker for Metal compute kernels,
/// modeled on **Faial** (Cogumbreiro, Lange, Liew & Zicarelli, CAV 2021).
///
/// Splits every `target(metal | agx2 | agx3)` kernel into **barrier-delimited phases** and verifies:
/// 1. **Barrier uniformity:** no `threadgroup_barrier` / `simdgroup_barrier` executes inside a
///    thread-ID-dependent branch (`if tid ...`) — preventing GPU deadlock / barrier divergence.
/// 2. **Write-write & read-write race freedom per phase:** two threads `t1 != t2` may not write the
///    same buffer index (or write while another thread reads) within the same barrier phase without
///    an intervening barrier, unless the index is an injective affine function of `tid` (`a * tid + b`,
///    `a != 0`) or uses an atomic operation.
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
        /// `a * tid + b` with `a != 0` — injective across distinct threads `t1 != t2`!
        case injectiveOnThreadID(offset: Int64)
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
        let threadIDNames: Set<String>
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
        var state = ScanState(kernelName: fn.name, threadIDNames: tidNames)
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

    private static func scanStmt(_ stmt: Stmt, inThreadDependentBranch: Bool, state: inout ScanState) {
        switch stmt {
            case .indexAssign(let target, let idx, let val):
                scanExpr(val, inThreadDependentBranch: inThreadDependentBranch, state: &state)
                let aff = classifyIndex(idx, tidNames: state.threadIDNames)
                state.phaseAccesses.append(PhaseAccess(buffer: target, isWrite: true, affinity: aff))
            case .letBind(_, _, let val), .varBind(_, _, let val), .assign(_, _, let val),
                .memberAssign(_, _, _, let val):
                scanExpr(val, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            case .forRange(let fr):
                scanBlock(fr.body, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            case .forCond(let fc):
                let branchDep = inThreadDependentBranch || mentionsThreadID(fc.cond, tidNames: state.threadIDNames)
                scanBlock(fc.body, inThreadDependentBranch: branchDep, state: &state)
            case .forIn(let fi):
                scanBlock(fi.body, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            case .expr(let expr):
                scanExpr(expr, inThreadDependentBranch: inThreadDependentBranch, state: &state)
            case .returnStmt(let expr):
                if let expr { scanExpr(expr, inThreadDependentBranch: inThreadDependentBranch, state: &state) }
            default:
                break
        }
    }

    private static func scanExpr(_ expr: Expr, inThreadDependentBranch: Bool, state: inout ScanState) {
        switch expr {
            case .call(let callee, _, let args):
                if isBarrierCall(callee) {
                    if inThreadDependentBranch {
                        state.findings.append(
                            GPURaceFinding(
                                kernelName: state.kernelName,
                                phaseIndex: state.phaseIndex,
                                bufferName: "<barrier>",
                                message:
                                    "barrier divergence: threadgroup/simdgroup barrier inside thread-ID-dependent branch"
                            )
                        )
                    }
                    flushPhase(&state)
                    state.phaseIndex += 1
                    return
                }
                for a in args { scanExpr(a.value, inThreadDependentBranch: inThreadDependentBranch, state: &state) }
            case .index(let base, let idx):
                if case .ident(let buf) = base {
                    let aff = classifyIndex(idx, tidNames: state.threadIDNames)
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
                let dep = inThreadDependentBranch || mentionsThreadID(cond, tidNames: state.threadIDNames)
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
                if case .injectiveOnThreadID = w.affinity { continue }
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
            // Rule 2: Cross-thread read-write race when a write at `tid + c1` coexists in the same phase
            // with a read at `tid + c2` (`c1 != c2`) or a uniform/unknown read without an intervening barrier!
            for w in writes {
                guard case .injectiveOnThreadID(let wOff) = w.affinity else { continue }
                for other in accesses where !other.isWrite {
                    switch other.affinity {
                        case .injectiveOnThreadID(let rOff) where rOff == wOff:
                            continue  // Same thread owns both read and write at identical offset.
                        default:
                            state.findings.append(
                                GPURaceFinding(
                                    kernelName: state.kernelName,
                                    phaseIndex: state.phaseIndex,
                                    bufferName: buf,
                                    message:
                                        "read-write data race on '\(buf)': cross-thread read and write in phase \(state.phaseIndex) without barrier"
                                )
                            )
                            return
                    }
                }
            }
        }
        state.phaseAccesses.removeAll()
    }

    private static func isBarrierCall(_ callee: Expr) -> Bool {
        switch callee {
            case .ident(let n):
                return n == "threadgroupBarrier" || n == "threadgroup_barrier" || n == "simdgroupBarrier"
                    || n == "barrier"
            case .member(_, let m):
                return m == "threadgroupBarrier" || m == "barrier" || m == "simdgroupBarrier"
            default:
                return false
        }
    }

    private static func classifyIndex(_ expr: Expr, tidNames: Set<String>) -> IndexAffinity {
        switch expr {
            case .ident(let n):
                return tidNames.contains(n) ? .injectiveOnThreadID(offset: 0) : .uniform
            case .intLit:
                return .uniform
            case .binary(.add, let l, .intLit(let c)), .binary(.addWrap, let l, .intLit(let c)):
                if case .injectiveOnThreadID(let base) = classifyIndex(l, tidNames: tidNames) {
                    return .injectiveOnThreadID(offset: base &+ c)
                }
                return mentionsThreadID(l, tidNames: tidNames) ? .unknown : .uniform
            case .binary(.sub, let l, .intLit(let c)), .binary(.subWrap, let l, .intLit(let c)):
                if case .injectiveOnThreadID(let base) = classifyIndex(l, tidNames: tidNames) {
                    return .injectiveOnThreadID(offset: base &- c)
                }
                return mentionsThreadID(l, tidNames: tidNames) ? .unknown : .uniform
            case .binary(.mul, let l, .intLit(let stride)) where stride != 0:
                if case .injectiveOnThreadID(let base) = classifyIndex(l, tidNames: tidNames) {
                    return .injectiveOnThreadID(offset: base &* stride)
                }
                return .unknown
            default:
                return mentionsThreadID(expr, tidNames: tidNames) ? .unknown : .uniform
        }
    }

    private static func mentionsThreadID(_ expr: Expr, tidNames: Set<String>) -> Bool {
        switch expr {
            case .ident(let n): return tidNames.contains(n)
            case .binary(_, let l, let r):
                return mentionsThreadID(l, tidNames: tidNames) || mentionsThreadID(r, tidNames: tidNames)
            case .unary(_, let i), .cast(let i, _): return mentionsThreadID(i, tidNames: tidNames)
            default: return false
        }
    }
}
