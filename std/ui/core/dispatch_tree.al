/// GPUI-Style Zero-Allocation Focus-Bubbling Action & Keymap Tree (`al.std.ui.core.dispatch_tree`).
///
/// Stores a flat per-frame focus hierarchy `(nodeId -> parentNodeId, contextKeyHash)` and scoped
/// key-chord bindings `(contextKeyHash, keyChordPacked -> actionId)` in caller-owned flat spans
/// (`0` heap allocations per frame, `effects no_alloc, no_recursion`, cycle-safe bounded walk `<= 64` steps).
///
/// ```al
/// var parents = Span<u32>(stack: 8)
/// var ctxs = Span<u64>(stack: 8)
/// var counts = Span<usize>(stack: 2)
/// var bCtx = Span<u64>(stack: 8)
/// var bChord = Span<u32>(stack: 8)
/// var bAct = Span<u32>(stack: 8)
/// let rootId: u32 = DispatchTree.pushNode(parent: DispatchTree.noParent, contextHash: 0, &parents, &ctxs, &counts)
/// let edCtx: u64 = KeyChord.contextHash(b"Editor")
/// let edId: u32 = DispatchTree.pushNode(parent: rootId, contextHash: edCtx, &parents, &ctxs, &counts)
/// let cmdK: u32 = KeyChord.pack(modifiers: KeyModifier.command, keyCode: 40)
/// let _b1: bool = DispatchTree.bind(contextHash: 0, keyChord: cmdK, actionId: 100, &bCtx, &bChord, &bAct, &counts)
/// let _b2: bool = DispatchTree.bind(contextHash: edCtx, keyChord: cmdK, actionId: 200, &bCtx, &bChord, &bAct, &counts)
/// expect(DispatchTree.resolveAction(focusedNodeId: edId, keyChord: cmdK, parents, ctxs, bCtx, bChord, bAct, counts) == 200)
/// expect(DispatchTree.resolveAction(focusedNodeId: rootId, keyChord: cmdK, parents, ctxs, bCtx, bChord, bAct, counts) == 100)
/// ```
proven mod al.std.ui.core.dispatch_tree

/// Keyboard modifier bitmask constants for `KeyChord.pack`.
pub struct KeyModifier: Sendable {
    /// No modifier keys pressed (`0`).
    pub static let none: u32 = 0
    /// Shift modifier (`1 << 0`).
    pub static let shift: u32 = 1
    /// Control modifier (`1 << 1`).
    pub static let control: u32 = 2
    /// Option / Alt modifier (`1 << 2`).
    pub static let option: u32 = 4
    /// Command / Super modifier (`1 << 3`).
    pub static let command: u32 = 8
}

/// Compact 32-bit packed key chord `(modifiers << 16) | keyCode` & FNV-1a context hashing (`proven`, `no_alloc`).
pub struct KeyChord: Equatable, Sendable {
    /// Packed 32-bit chord representation `((modifiers & 0xFFFF) << 16) | (keyCode & 0xFFFF)`.
    pub let packed: u32

    /// Packs `modifiers` and `keyCode` into a single 32-bit `u32` chord with FormalSAT-proved round-trip bit layout.
    pub static fun pack(modifiers: u32, keyCode: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures (result & 0xFFFF) == (keyCode & 0xFFFF)
        ensures ((result >> 16) & 0xFFFF) == (modifiers & 0xFFFF)
    } {
        ((modifiers & 0xFFFF) << 16) | (keyCode & 0xFFFF)
    }

    /// Extracts the 16-bit modifier bitmask from `packed`.
    pub static fun modifiers(_ packed: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 0xFFFF
    } {
        (packed >> 16) & 0xFFFF
    }

    /// Extracts the 16-bit virtual key code from `packed`.
    pub static fun keyCode(_ packed: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 0xFFFF
    } {
        packed & 0xFFFF
    }

    /// Computes a deterministic non-zero 64-bit FNV-1a context hash for `name` (`0` for empty/global context).
    pub static fun contextHash(_ name: Span<u8>) -> u64
    spec {
        effects no_alloc, no_recursion
        requires name.count <= 65_536
        ensures name.count == 0 ? (result == 0) : (result != 0)
    } {
        if name.count == 0 { return 0 }
        var h: u64 = 0xCBF2_9CE4_8422_2325
        for i in 0..name.count {
            h = (h ^ (name[i] as u64)) *% 0x0000_0100_0000_01B3
        }
        h == 0 ? 1 : h
    }
}

/// Zero-allocation GPUI-style focus-bubbling dispatch tree & scoped keymap resolver (`proven`, `no_alloc`, `no_recursion`).
///
/// Counts tuple layout: `counts[0] = nodeCount`, `counts[1] = bindingCount`.
/// Parent sentinel: `DispatchTree.noParent` (`0xFFFF_FFFF`) marks the root node (no parent).
/// Action sentinel: `DispatchTree.unboundAction` (`0`) means no binding matched.
pub struct DispatchTree: Sendable {
    /// Sentinel parent ID indicating a root node with no parent (`0xFFFF_FFFF`).
    pub static let noParent: u32 = 0xFFFF_FFFF
    /// Sentinel action ID returned when no scoped or global binding matches (`0`).
    pub static let unboundAction: u32 = 0
    /// Global / wildcard context hash (`0`).
    pub static let globalContext: u64 = 0
    /// Hard upper bound on focus-chain ancestor walk steps (`64`), guaranteeing cycle-safe O(1) termination.
    pub static let maxWalkDepth: usize = 64

    /// Resets the per-frame focus node count to `0` while keeping registered keymap bindings intact (`O(1)`).
    pub static fun resetNodes(counts: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires counts.count >= 2
        ensures counts[0] == 0
    } {
        counts[0] = 0
    }

    /// Resets both focus nodes and keymap bindings to `0` (`O(1)`).
    pub static fun resetAll(counts: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires counts.count >= 2
        ensures counts[0] == 0 && counts[1] == 0
    } {
        counts[0] = 0
        counts[1] = 0
    }

    /// Appends a focusable/context node `(parent, contextHash)` into flat buffers, returning its `nodeId`
    /// or `DispatchTree.noParent` when capacity is exhausted.
    pub static fun pushNode(
        parent: u32,
        contextHash: u64,
        nodeParent: inout Span<u32>,
        nodeContext: inout Span<u64>,
        counts: inout Span<usize>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires counts.count >= 2 && nodeParent.count == nodeContext.count && nodeParent.count <= 65_536
    } {
        let idx: usize = counts[0]
        if idx >= nodeParent.count { return DispatchTree.noParent }
        nodeParent[idx] = parent
        nodeContext[idx] = contextHash
        counts[0] = idx +% 1
        idx as u32
    }

    /// Registers a keymap binding `(contextHash, keyChord -> actionId)` (`actionId != 0`).
    /// Later bindings in the same context override earlier ones during resolution.
    pub static fun bind(
        contextHash: u64,
        keyChord: u32,
        actionId: u32,
        bindContext: inout Span<u64>,
        bindChord: inout Span<u32>,
        bindAction: inout Span<u32>,
        counts: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires counts.count >= 2 && bindContext.count == bindChord.count && bindChord.count == bindAction.count && bindContext.count <= 65_536
    } {
        let idx: usize = counts[1]
        if actionId == 0 || idx >= bindContext.count { return false }
        bindContext[idx] = contextHash
        bindChord[idx] = keyChord
        bindAction[idx] = actionId
        counts[1] = idx +% 1
        true
    }

    private static fun seenBefore(_ visited: Span<u32>, visitedCount: usize, nodeId: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires visitedCount <= visited.count && visitedCount <= 64
    } {
        for i in 0..visitedCount {
            if visited[i] == nodeId { return true }
        }
        false
    }

    /// Looks up the most-recently-registered binding for `(contextHash, keyChord)` (`0` if unbound).
    pub static fun lookupInContext(
        contextHash: u64,
        keyChord: u32,
        _ bindContext: Span<u64>,
        _ bindChord: Span<u32>,
        _ bindAction: Span<u32>,
        bindCount: usize
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires bindCount <= bindContext.count && bindCount <= bindChord.count && bindCount <= bindAction.count && bindCount <= 65_536
    } {
        var i: usize = bindCount
        while i > 0 limit 65_536 {
            i -%= 1
            if bindContext[i] == contextHash && bindChord[i] == keyChord && bindAction[i] != 0 {
                return bindAction[i]
            }
        }
        DispatchTree.unboundAction
    }

    /// Measures the cycle-safe ancestor walk depth from `focusedNodeId` up to the root (`0..64`).
    /// Proved to terminate in at most `64` steps even if `nodeParent` contains a cycle.
    pub static fun ancestorDepth(
        focusedNodeId: u32,
        _ nodeParent: Span<u32>,
        nodeCount: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= nodeParent.count && nodeCount <= 65_536
        ensures result <= 64
    } {
        var visited = Span<u32>(stack: 64)
        var depth: usize = 0
        var cur: u32 = focusedNodeId
        for _step in 0..64 {
            if cur == DispatchTree.noParent || (cur as usize) >= nodeCount { break }
            if DispatchTree.seenBefore(visited, visitedCount: depth, nodeId: cur) { break }
            visited[depth] = cur
            depth +%= 1
            cur = nodeParent[cur as usize]
        }
        depth <= 64 ? depth : 64
    }

    /// Resolves `keyChord` by bubbling up focus ancestors `focusedNodeId -> parent -> ... -> root`
    /// (bounded `<= 64` steps, cycle-safe), returning the most-specific matching `actionId`, falling back
    /// to global (`contextHash == 0`) bindings, or `0` if unbound.
    pub static fun resolveAction(
        focusedNodeId: u32,
        keyChord: u32,
        _ nodeParent: Span<u32>,
        _ nodeContext: Span<u64>,
        _ bindContext: Span<u64>,
        _ bindChord: Span<u32>,
        _ bindAction: Span<u32>,
        _ counts: Span<usize>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires counts.count >= 2 && nodeParent.count == nodeContext.count && nodeParent.count <= 65_536
        requires bindContext.count == bindChord.count && bindChord.count == bindAction.count && bindContext.count <= 65_536
    } {
        let nodeCount: usize = counts[0] <= nodeParent.count ? counts[0] : nodeParent.count
        let bindCount: usize = counts[1] <= bindContext.count ? counts[1] : bindContext.count
        var visited = Span<u32>(stack: 64)
        var depth: usize = 0
        var cur: u32 = focusedNodeId
        for _step in 0..64 {
            if cur == DispatchTree.noParent || (cur as usize) >= nodeCount { break }
            if DispatchTree.seenBefore(visited, visitedCount: depth, nodeId: cur) { break }
            visited[depth] = cur
            depth +%= 1
            let ctx: u64 = nodeContext[cur as usize]
            if ctx != DispatchTree.globalContext {
                let hit: u32 = DispatchTree.lookupInContext(contextHash: ctx, keyChord: keyChord, bindContext, bindChord, bindAction, bindCount: bindCount)
                if hit != DispatchTree.unboundAction { return hit }
            }
            cur = nodeParent[cur as usize]
        }
        DispatchTree.lookupInContext(contextHash: DispatchTree.globalContext, keyChord: keyChord, bindContext, bindChord, bindAction, bindCount: bindCount)
    }
}

suite "DispatchTree — GPUI Focus-Bubbling Keymaps & Cycle-Safe Ancestor Walk" {
    test "bubbles from focused leaf to root, overrides outer scope, falls back to global, & breaks cycles" {
        var parents = Span<u32>(stack: 8)
        var ctxs = Span<u64>(stack: 8)
        var counts = Span<usize>(stack: 2)
        var bCtx = Span<u64>(stack: 8)
        var bChord = Span<u32>(stack: 8)
        var bAct = Span<u32>(stack: 8)

        let winCtx: u64 = KeyChord.contextHash(b"Window")
        let paneCtx: u64 = KeyChord.contextHash(b"Pane")
        let edCtx: u64 = KeyChord.contextHash(b"Editor")
        let nWin: u32 = DispatchTree.pushNode(parent: DispatchTree.noParent, contextHash: winCtx, &parents, &ctxs, &counts)
        let nPane: u32 = DispatchTree.pushNode(parent: nWin, contextHash: paneCtx, &parents, &ctxs, &counts)
        let nEd: u32 = DispatchTree.pushNode(parent: nPane, contextHash: edCtx, &parents, &ctxs, &counts)

        let cmdK: u32 = KeyChord.pack(modifiers: KeyModifier.command, keyCode: 40)
        let cmdQ: u32 = KeyChord.pack(modifiers: KeyModifier.command, keyCode: 12)
        expect(KeyChord.modifiers(cmdK) == KeyModifier.command && KeyChord.keyCode(cmdK) == 40)

        expect(DispatchTree.bind(contextHash: DispatchTree.globalContext, keyChord: cmdQ, actionId: 99, &bCtx, &bChord, &bAct, &counts))
        expect(DispatchTree.bind(contextHash: winCtx, keyChord: cmdK, actionId: 10, &bCtx, &bChord, &bAct, &counts))
        expect(DispatchTree.bind(contextHash: edCtx, keyChord: cmdK, actionId: 20, &bCtx, &bChord, &bAct, &counts))

        expect(DispatchTree.resolveAction(focusedNodeId: nEd, keyChord: cmdK, parents, ctxs, bCtx, bChord, bAct, counts) == 20)
        expect(DispatchTree.resolveAction(focusedNodeId: nPane, keyChord: cmdK, parents, ctxs, bCtx, bChord, bAct, counts) == 10)
        expect(DispatchTree.resolveAction(focusedNodeId: nEd, keyChord: cmdQ, parents, ctxs, bCtx, bChord, bAct, counts) == 99)
        expect(DispatchTree.resolveAction(focusedNodeId: nEd, keyChord: KeyChord.pack(modifiers: 0, keyCode: 53), parents, ctxs, bCtx, bChord, bAct, counts) == 0)

        // Inject a malicious 2-node parent cycle and prove termination with exact depth == 2!
        parents[0] = nPane
        parents[1] = nWin
        expect(DispatchTree.ancestorDepth(focusedNodeId: nPane, parents, nodeCount: counts[0]) == 2)
        expect(DispatchTree.resolveAction(focusedNodeId: nPane, keyChord: cmdQ, parents, ctxs, bCtx, bChord, bAct, counts) == 99)
    }
}
