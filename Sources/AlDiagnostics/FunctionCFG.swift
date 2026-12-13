internal import AlCheck
public import AlParse
internal import CAlBootstrap

/// Flat basic-block Control-Flow Graph (CFG) built from one `al` `FunctionDecl`,
/// executing dominators (`al_cfg_dominators`), backward liveness (`al_cfg_liveness`),
/// and forward `HeldBitSet` leak dataflow (`al_cfg_held_exits`) via pure-`al` kernels in `CAlBootstrap`.
public struct FunctionCFG: Sendable {
    public struct Block: Sendable {
        public var stmts: [Stmt] = []
        public var trailingExpr: Expr?
        public var successors: [Int] = []
        public var isExit: Bool = false
        public var isErrorExit: Bool = false
    }

    public let blocks: [Block]
    public let entry: Int = 0
    public let normalExit: Int
    public let errorExit: Int

    /// Builds a CFG for `fn.body`, wiring `if`/`switch`/`for`/`break`/`continue`/`return`/`throw`/`try`
    /// and inlining active `defer` / `defer(on_error)` blocks onto every exit edge.
    public static func build(for fn: FunctionDecl) -> FunctionCFG {
        var builder = CFGBuilder()
        if let endBB = builder.lowerBlock(fn.body, from: builder.entry) {
            builder.emitDefers(from: endBB, isError: false, to: builder.normalExit)
        }
        return FunctionCFG(blocks: builder.blocks, normalExit: builder.normalExit, errorExit: builder.errorExit)
    }

    /// Runs pure-`al` backward 64-slot bitvector liveness (`al_cfg_liveness`) over this CFG.
    public func computeLiveness(useMasks: [UInt64], defMasks: [UInt64]) -> (liveIn: [UInt64], liveOut: [UInt64]) {
        let n = blocks.count
        guard n > 0, n <= 4_096, useMasks.count == n, defMasks.count == n else {
            return ([UInt64](repeating: 0, count: n), [UInt64](repeating: 0, count: n))
        }
        var (sOff, sCol) = csrSuccessors()
        var uM = useMasks
        var dM = defMasks
        var liveIn = [UInt64](repeating: 0, count: n)
        var liveOut = [UInt64](repeating: 0, count: n)
        _ = sOff.withUnsafeMutableBufferPointer { so in
            sCol.withUnsafeMutableBufferPointer { sc in
                uM.withUnsafeMutableBufferPointer { um in
                    dM.withUnsafeMutableBufferPointer { dm in
                        liveIn.withUnsafeMutableBufferPointer { li in
                            liveOut.withUnsafeMutableBufferPointer { lo in
                                al_cfg_liveness(
                                    n,
                                    al_span_u32(ptr: so.baseAddress, count: so.count),
                                    al_span_u32(ptr: sc.baseAddress, count: sc.count),
                                    al_span_u64(ptr: um.baseAddress, count: um.count),
                                    al_span_u64(ptr: dm.baseAddress, count: dm.count),
                                    al_span_u64(ptr: li.baseAddress, count: li.count),
                                    al_span_u64(ptr: lo.baseAddress, count: lo.count)
                                )
                            }
                        }
                    }
                }
            }
        }
        return (liveIn, liveOut)
    }

    /// Runs pure-`al` forward 64-slot `HeldBitSet` may-hold dataflow (`al_cfg_held_exits`) over this CFG.
    public func computeHeldExits(genMasks: [UInt64], killMasks: [UInt64]) -> UInt64 {
        let n = blocks.count
        guard n > 0, n <= 4_096, genMasks.count == n, killMasks.count == n else { return 0 }
        var (sOff, sCol) = csrSuccessors()
        var gM = genMasks
        var kM = killMasks
        var exits = blocks.map { UInt8($0.isExit ? 1 : 0) }
        var heldIn = [UInt64](repeating: 0, count: n)
        var heldOut = [UInt64](repeating: 0, count: n)
        return sOff.withUnsafeMutableBufferPointer { so in
            sCol.withUnsafeMutableBufferPointer { sc in
                gM.withUnsafeMutableBufferPointer { gm in
                    kM.withUnsafeMutableBufferPointer { km in
                        exits.withUnsafeMutableBufferPointer { ex in
                            heldIn.withUnsafeMutableBufferPointer { hi in
                                heldOut.withUnsafeMutableBufferPointer { ho in
                                    al_cfg_held_exits(
                                        n,
                                        al_span_u32(ptr: so.baseAddress, count: so.count),
                                        al_span_u32(ptr: sc.baseAddress, count: sc.count),
                                        al_span_u64(ptr: gm.baseAddress, count: gm.count),
                                        al_span_u64(ptr: km.baseAddress, count: km.count),
                                        al_span_u8(ptr: ex.baseAddress, count: ex.count),
                                        al_span_u64(ptr: hi.baseAddress, count: hi.count),
                                        al_span_u64(ptr: ho.baseAddress, count: ho.count)
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Runs pure-`al` Cooper–Harvey–Kennedy iterative dominators (`al_cfg_dominators`).
    public func computeDominators() -> [Int] {
        let n = blocks.count
        guard n > 0, n <= 4_096 else { return [] }
        var visited = [Bool](repeating: false, count: n)
        var postorder: [Int] = []
        func dfs(_ u: Int) {
            visited[u] = true
            for v in blocks[u].successors where !visited[v] { dfs(v) }
            postorder.append(u)
        }
        dfs(entry)
        var rpo = postorder.reversed().map(UInt32.init)
        for i in 0 ..< n where !visited[i] { rpo.append(UInt32(i)) }
        var rpoPos = [UInt32](repeating: 0, count: n)
        for (pos, bb) in rpo.enumerated() { rpoPos[Int(bb)] = UInt32(pos) }

        var preds = [[UInt32]](repeating: [], count: n)
        for u in 0 ..< n {
            for v in blocks[u].successors { preds[v].append(UInt32(u)) }
        }
        var predOff: [UInt32] = [0]
        var predCol: [UInt32] = []
        for p in preds {
            predCol.append(contentsOf: p)
            predOff.append(UInt32(predCol.count))
        }
        if predCol.isEmpty { predCol.append(0) }
        var idom = [UInt32](repeating: 0xFFFF_FFFF, count: n)
        _ = predOff.withUnsafeMutableBufferPointer { po in
            predCol.withUnsafeMutableBufferPointer { pc in
                rpo.withUnsafeMutableBufferPointer { ro in
                    rpoPos.withUnsafeMutableBufferPointer { rp in
                        idom.withUnsafeMutableBufferPointer { id in
                            al_cfg_dominators(
                                n,
                                al_span_u32(ptr: po.baseAddress, count: po.count),
                                al_span_u32(ptr: pc.baseAddress, count: pc.count),
                                al_span_u32(ptr: ro.baseAddress, count: ro.count),
                                al_span_u32(ptr: rp.baseAddress, count: rp.count),
                                al_span_u32(ptr: id.baseAddress, count: id.count)
                            )
                        }
                    }
                }
            }
        }
        return idom.map { $0 == 0xFFFF_FFFF ? -1 : Int($0) }
    }

    private func csrSuccessors() -> ([UInt32], [UInt32]) {
        var off: [UInt32] = [0]
        var col: [UInt32] = []
        for b in blocks {
            for s in b.successors { col.append(UInt32(s)) }
            off.append(UInt32(col.count))
        }
        if col.isEmpty { col.append(0) }
        return (off, col)
    }
}
