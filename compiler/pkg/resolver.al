/// MVS-Ordered Bounded PubGrub Dependency Resolver (`<= 4,096` packages, `proven`, `no_alloc`, `no_recursion`, C11-seed-safe).
///
/// Flat SoA representation (zero heap, C11-seed-safe):
/// - **Candidate Catalog (`candWords`, 6 `u64` words/entry):**
///   `[nameHash, compatBucket, packedVer, sourceHash, depOff, depCnt]`
///   Candidates for each `(nameHash, compatBucket)` are tried in **Minimal-Version-Selection (MVS) ascending order**.
/// - **Dependency Edge Constraints (`edgeWords`, 6 `u64` words/entry):**
///   `[targetNameHash, targetBucket, minPackedVer, maxPackedVer, flags, reserved]`
///   - `flags & 1` (`edgeExact`): requires exact `ver == minPackedVer`
///   - `maxPackedVer != 0`: strict upper bound `ver < maxPackedVer` (enables PubGrub conflict detection `E0402`)
/// - **Patch Overrides (`patchWords`, 3 `u64` words/entry):**
///   `[nameHash, compatBucket, overrideCandIdx]` — redirects every matching `(nameHash, compatBucket)` edge!
/// - **Selected Slot Table (`selWords`, 4 `u64` words/slot):**
///   `[nameHash, compatBucket, selectedCandIdx, activeFlags]`
///   Distinct `(nameHash, compatBucket)` pairs occupy distinct slots so diamond `D@1.2` + `D@2.0` and `0.2.x` + `0.3.x`
///   coexist cleanly without collision, while edges targeting the SAME `(nameHash, compatBucket)` unify via MVS!
/// - **Non-Phantom Dependency Isolation (`checkDirectImport` -> `E0405`):**
///   A package may import ONLY packages listed in its own direct `[dependencies]` edge range (`depOff..depOff+depCnt`).
proven mod compiler.pkg.resolver

use compiler.pkg.mangle

/// Resolution outcome summary returned by `PkgResolver.resolve`.
pub struct ResolveResult {
    /// Status code (`0` = ok, `401` = missing candidate `E0401`, `402` = version conflict `E0402`, `405` = phantom `E0405`, `409` = capacity).
    pub let status: u32
    /// Number of unique `(nameHash, compatBucket)` packages selected into `selWords`.
    pub let selectedCount: usize
    /// Offending package `nameHash` on conflict/missing (`0` when clean).
    pub let conflictNameHash: u64
    /// Offending `compatBucket` on conflict/missing (`0` when clean).
    pub let conflictBucket: u64
}

/// Zero-allocation MVS-ordered bounded PubGrub dependency resolver (`proven`, `<= 4,096` packages, C11-seed-safe).
pub struct PkgResolver {
    pub static fun maxPackages() -> usize spec { effects no_alloc, no_recursion; ensures result == 4_096 } { 4_096 }
    pub static fun candStride() -> usize spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static fun edgeStride() -> usize spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static fun patchStride() -> usize spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static fun selStride() -> usize spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }

    // Diagnostic status codes matching `al` error registry (`E0401`, `E0402`, `E0405`)
    pub static fun statusOk() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static fun statusMissingDep() -> u32 spec { effects no_alloc, no_recursion; ensures result == 401 } { 401 }
    pub static fun statusConflict() -> u32 spec { effects no_alloc, no_recursion; ensures result == 402 } { 402 }
    pub static fun statusPhantomImport() -> u32 spec { effects no_alloc, no_recursion; ensures result == 405 } { 405 }
    pub static fun statusOverflow() -> u32 spec { effects no_alloc, no_recursion; ensures result == 409 } { 409 }

    /// Writes one candidate record into `candWords[idx * 6 .. idx * 6 + 6)`.
    pub static fun setCandidate(
        candWords: inout Span<u64>, idx: usize, nameHash: u64, bucket: u64,
        packedVer: u64, sourceHash: u64, depOff: usize, depCnt: usize
    )
    spec { effects no_alloc, no_recursion; requires idx * 6 + 6 <= candWords.count } {
        let b: usize = idx * 6
        candWords[b] = nameHash
        candWords[b + 1] = bucket
        candWords[b + 2] = packedVer
        candWords[b + 3] = sourceHash
        candWords[b + 4] = depOff as u64
        candWords[b + 5] = depCnt as u64
    }

    /// Writes one dependency constraint edge into `edgeWords[idx * 6 .. idx * 6 + 6)`.
    pub static fun setEdge(
        edgeWords: inout Span<u64>, idx: usize, targetNameHash: u64, targetBucket: u64,
        minVer: u64, maxVer: u64, isExact: bool
    )
    spec { effects no_alloc, no_recursion; requires idx * 6 + 6 <= edgeWords.count } {
        let b: usize = idx * 6
        edgeWords[b] = targetNameHash
        edgeWords[b + 1] = targetBucket
        edgeWords[b + 2] = minVer
        edgeWords[b + 3] = maxVer
        edgeWords[b + 4] = isExact ? 1 : 0
        edgeWords[b + 5] = 0
    }

    /// Writes one `[patch]` override redirecting `(nameHash, bucket)` -> `overrideCandIdx`.
    pub static fun setPatch(
        patchWords: inout Span<u64>, idx: usize, nameHash: u64, bucket: u64, overrideCandIdx: usize
    )
    spec { effects no_alloc, no_recursion; requires idx * 3 + 3 <= patchWords.count } {
        let b: usize = idx * 3
        patchWords[b] = nameHash
        patchWords[b + 1] = bucket
        patchWords[b + 2] = overrideCandIdx as u64
    }

    /// Returns `true` iff `ver` satisfies constraint `(minVer, maxVer, isExact)`.
    pub static fun versionSatisfies(ver: u64, minVer: u64, maxVer: u64, isExact: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        if isExact { return ver == minVer }
        if ver < minVer { return false }
        maxVer == 0 || ver < maxVer
    }

    /// Looks up a `[patch]` override for `(nameHash, bucket)`; returns candidate index or `0xFFFF_FFFF` if none.
    private static fun findPatch(
        _ patchWords: Span<u64>, patchCount: usize, nameHash: u64, bucket: u64
    ) -> usize
    spec { effects no_alloc, no_recursion; requires patchCount <= 4_096 && patchCount * 3 <= patchWords.count } {
        for i in 0..patchCount {
            if patchWords[i * 3] == nameHash && patchWords[i * 3 + 1] == bucket {
                return patchWords[i * 3 + 2] as usize
            }
        }
        0xFFFF_FFFF
    }

    /// Finds the existing selected slot for `(nameHash, bucket)`, or `selCount` if absent.
    private static fun findSlot(
        _ selWords: Span<u64>, selCount: usize, nameHash: u64, bucket: u64
    ) -> usize
    spec { effects no_alloc, no_recursion; requires selCount <= 4_096 && selCount * 4 <= selWords.count; ensures result <= selCount } {
        for i in 0..selCount {
            if selWords[i * 4] == nameHash && selWords[i * 4 + 1] == bucket {
                return i
            }
        }
        selCount
    }

    /// Finds the **minimal version** candidate (`MVS`) for `(nameHash, bucket)` satisfying `[reqMin, reqMax)`
    /// (respecting `[patch]` override if present). Returns `candCount` if missing or `candCount + 1` if incompatible.
    private static fun pickMvsCandidate(
        _ candWords: Span<u64>, candCount: usize,
        _ patchWords: Span<u64>, patchCount: usize,
        nameHash: u64, bucket: u64, reqMin: u64, reqMax: u64, isExact: bool
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires candCount <= 4_096 && candCount * 6 <= candWords.count
        requires patchCount <= 4_096 && patchCount * 3 <= patchWords.count
    } {
        let patched: usize = PkgResolver.findPatch(patchWords, patchCount: patchCount, nameHash: nameHash, bucket: bucket)
        if patched < candCount {
            let pVer: u64 = candWords[patched * 6 + 2]
            return PkgResolver.versionSatisfies(ver: pVer, minVer: reqMin, maxVer: reqMax, isExact: isExact) ? patched : (candCount + 1)
        }
        var bestIdx: usize = candCount
        var bestVer: u64 = 0xFFFF_FFFF_FFFF_FFFF
        var anyInBucket = false
        for i in 0..candCount {
            if candWords[i * 6] == nameHash && candWords[i * 6 + 1] == bucket {
                anyInBucket = true
                let v: u64 = candWords[i * 6 + 2]
                if PkgResolver.versionSatisfies(ver: v, minVer: reqMin, maxVer: reqMax, isExact: isExact) && v < bestVer {
                    bestVer = v
                    bestIdx = i
                }
            }
        }
        bestIdx < candCount ? bestIdx : (anyInBucket ? (candCount + 1) : candCount)
    }

    /// Checks whether every active selected package's edges targeting `(nameHash, bucket)` are satisfied by `candVer`.
    private static fun checkAllIncomingConstraints(
        _ candWords: Span<u64>, candCount: usize,
        _ edgeWords: Span<u64>, edgeCount: usize,
        _ selWords: Span<u64>, selCount: usize,
        targetName: u64, targetBucket: u64, candVer: u64
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires candCount <= 4_096 && candCount * 6 <= candWords.count
        requires edgeCount <= 16_384 && edgeCount * 6 <= edgeWords.count
        requires selCount <= 4_096 && selCount * 4 <= selWords.count
    } {
        for s in 0..selCount {
            let ci = selWords[s * 4 + 2] as usize
            if ci >= candCount { continue }
            let dOff = candWords[ci * 6 + 4] as usize
            let dCnt = candWords[ci * 6 + 5] as usize
            if dOff > edgeCount || dCnt > edgeCount -% dOff { continue }
            for k in 0..dCnt {
                let eb: usize = (dOff +% k) * 6
                if edgeWords[eb] == targetName && edgeWords[eb + 1] == targetBucket {
                    if !PkgResolver.versionSatisfies(ver: candVer, minVer: edgeWords[eb + 2], maxVer: edgeWords[eb + 3], isExact: (edgeWords[eb + 4] & 1) != 0) {
                        return false
                    }
                }
            }
        }
        true
    }

    /// Tightens `[outBounds[0], outBounds[1])` across every active selected package's edges targeting `(targetName, targetBucket)`.
    private static fun tightenIncomingBounds(
        _ candWords: Span<u64>, candCount: usize,
        _ edgeWords: Span<u64>, edgeCount: usize,
        _ selWords: Span<u64>, selCount: usize,
        targetName: u64, targetBucket: u64, outBounds: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires candCount <= 4_096 && candCount * 6 <= candWords.count
        requires edgeCount <= 16_384 && edgeCount * 6 <= edgeWords.count
        requires selCount <= 4_096 && selCount * 4 <= selWords.count && outBounds.count >= 2
    } {
        for s in 0..selCount {
            let ci = selWords[s * 4 + 2] as usize
            if ci >= candCount { continue }
            let dOff = candWords[ci * 6 + 4] as usize
            let dCnt = candWords[ci * 6 + 5] as usize
            if dOff > edgeCount || dCnt > edgeCount -% dOff { continue }
            for k in 0..dCnt {
                let eb: usize = (dOff +% k) * 6
                if edgeWords[eb] == targetName && edgeWords[eb + 1] == targetBucket {
                    let eMin: u64 = edgeWords[eb + 2]
                    let eMax: u64 = edgeWords[eb + 3]
                    if eMin > outBounds[0] { outBounds[0] = eMin }
                    if eMax != 0 && (outBounds[1] == 0 || eMax < outBounds[1]) { outBounds[1] = eMax }
                }
            }
        }
    }

    /// Merges one dependency edge `(targetName, targetBucket, minVer, maxVer, isExact)` into `selWords` using MVS unification.
    /// Returns status code (`0` = ok, `401` = missing, `402` = conflict, `409` = overflow) and sets `changed[0] = 1` on upgrade/insert.
    private static fun applyEdge(
        _ candWords: Span<u64>, candCount: usize,
        _ edgeWords: Span<u64>, edgeCount: usize,
        _ patchWords: Span<u64>, patchCount: usize,
        eb: usize,
        selWords: inout Span<u64>, selCountBox: inout Span<usize>, changed: inout Span<u8>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires candCount <= 4_096 && candCount * 6 <= candWords.count
        requires edgeCount <= 16_384 && eb + 6 <= edgeWords.count && edgeCount * 6 <= edgeWords.count
        requires patchCount <= 4_096 && patchCount * 3 <= patchWords.count
        requires selCountBox.count >= 1 && selCountBox[0] <= 4_096 && selWords.count >= 16_384 && changed.count >= 1
    } {
        let tName: u64 = edgeWords[eb]
        let tBuck: u64 = edgeWords[eb + 1]
        let reqMin: u64 = edgeWords[eb + 2]
        let reqMax: u64 = edgeWords[eb + 3]
        let isEx: bool = (edgeWords[eb + 4] & 1) != 0
        let sc: usize = selCountBox[0]
        let slot: usize = PkgResolver.findSlot(selWords, selCount: sc, nameHash: tName, bucket: tBuck)
        var bounds = Span<u64>(stack: 2)
        bounds[0] = reqMin
        bounds[1] = reqMax
        if slot < sc {
            let curIdx = selWords[slot * 4 + 2] as usize
            if curIdx < candCount {
                let curVer: u64 = candWords[curIdx * 6 + 2]
                if PkgResolver.versionSatisfies(ver: curVer, minVer: reqMin, maxVer: reqMax, isExact: isEx) {
                    return 0
                }
                if curVer > bounds[0] && !isEx { bounds[0] = curVer }
            }
        }
        if !isEx {
            PkgResolver.tightenIncomingBounds(candWords, candCount: candCount, edgeWords, edgeCount: edgeCount, selWords, selCount: sc, targetName: tName, targetBucket: tBuck, &bounds)
        }
        let picked: usize = PkgResolver.pickMvsCandidate(
            candWords, candCount: candCount, patchWords, patchCount: patchCount,
            nameHash: tName, bucket: tBuck, reqMin: bounds[0], reqMax: bounds[1], isExact: isEx
        )
        if picked == candCount { return PkgResolver.statusMissingDep() }
        if picked > candCount { return PkgResolver.statusConflict() }
        let pVer: u64 = candWords[picked * 6 + 2]
        if !PkgResolver.checkAllIncomingConstraints(candWords, candCount: candCount, edgeWords, edgeCount: edgeCount, selWords, selCount: sc, targetName: tName, targetBucket: tBuck, candVer: pVer) {
            return PkgResolver.statusConflict()
        }
        if slot == sc {
            if sc >= PkgResolver.maxPackages() { return PkgResolver.statusOverflow() }
            selWords[sc * 4] = tName
            selWords[sc * 4 + 1] = tBuck
            selWords[sc * 4 + 2] = picked as u64
            selWords[sc * 4 + 3] = 1
            selCountBox[0] = sc + 1
            changed[0] = 1
            return 0
        }
        selWords[slot * 4 + 2] = picked as u64
        changed[0] = 1
        0
    }

    /// Runs MVS-ordered bounded dependency resolution from workspace root candidates `rootCands[0..rootCount)`!
    /// Coexists distinct `(name, compatBucket)` packages (e.g. `D@1.2` + `D@2.0`, `0.2.x` + `0.3.x`),
    /// unifies same-bucket diamonds via MVS, honors `[patch]` overrides, and reports structured `E0401`/`E0402` conflicts.
    pub static fun resolve(
        _ candWords: Span<u64>, candCount: usize,
        _ edgeWords: Span<u64>, edgeCount: usize,
        _ patchWords: Span<u64>, patchCount: usize,
        _ rootCands: Span<u32>, rootCount: usize,
        selWords: inout Span<u64>
    ) -> ResolveResult
    spec {
        effects no_alloc, no_recursion
        requires candCount <= 4_096 && candCount * 6 <= candWords.count
        requires edgeCount <= 16_384 && edgeCount * 6 <= edgeWords.count
        requires patchCount <= 4_096 && patchCount * 3 <= patchWords.count
        requires rootCount <= rootCands.count && rootCount <= 4_096 && selWords.count >= 16_384
    } {
        var selCountBox = Span<usize>(stack: 1)
        selCountBox[0] = 0
        for r in 0..rootCount {
            let rc = rootCands[r] as usize
            if rc >= candCount {
                return ResolveResult(status: PkgResolver.statusMissingDep(), selectedCount: 0, conflictNameHash: 0, conflictBucket: 0)
            }
            let sc: usize = selCountBox[0]
            if sc >= PkgResolver.maxPackages() {
                return ResolveResult(status: PkgResolver.statusOverflow(), selectedCount: sc, conflictNameHash: 0, conflictBucket: 0)
            }
            selWords[sc * 4] = candWords[rc * 6]
            selWords[sc * 4 + 1] = candWords[rc * 6 + 1]
            selWords[sc * 4 + 2] = rc as u64
            selWords[sc * 4 + 3] = 1
            selCountBox[0] = sc + 1
        }
        var changed = Span<u8>(stack: 1)
        for _pass in 0..4_096 {
            changed[0] = 0
            let curCount: usize = selCountBox[0]
            for s in 0..curCount {
                let ci = selWords[s * 4 + 2] as usize
                if ci >= candCount { continue }
                let dOff = candWords[ci * 6 + 4] as usize
                let dCnt = candWords[ci * 6 + 5] as usize
                if dOff > edgeCount || dCnt > edgeCount -% dOff { continue }
                for k in 0..dCnt {
                    let eb: usize = (dOff +% k) * 6
                    let st: u32 = PkgResolver.applyEdge(
                        candWords, candCount: candCount, edgeWords, edgeCount: edgeCount,
                        patchWords, patchCount: patchCount, eb: eb, &selWords, &selCountBox, &changed
                    )
                    if st != 0 {
                        return ResolveResult(status: st, selectedCount: selCountBox[0], conflictNameHash: edgeWords[eb], conflictBucket: edgeWords[eb + 1])
                    }
                }
            }
            if changed[0] == 0 { break }
        }
        ResolveResult(status: 0, selectedCount: selCountBox[0], conflictNameHash: 0, conflictBucket: 0)
    }

    /// Enforces **non-phantom dependency isolation (`E0405`)**: returns `statusOk()` iff `importedNameHash` is
    /// explicitly declared among `importerCandIdx`'s direct `[dependencies]` edges (never a transitive-only dep!).
    pub static fun checkDirectImport(
        _ candWords: Span<u64>, candCount: usize,
        _ edgeWords: Span<u64>, edgeCount: usize,
        importerCandIdx: usize,
        importedNameHash: u64
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires candCount <= 4_096 && candCount * 6 <= candWords.count
        requires edgeCount <= 16_384 && edgeCount * 6 <= edgeWords.count
    } {
        if importerCandIdx >= candCount { return PkgResolver.statusPhantomImport() }
        if candWords[importerCandIdx * 6] == importedNameHash { return PkgResolver.statusOk() }
        let dOff = candWords[importerCandIdx * 6 + 4] as usize
        let dCnt = candWords[importerCandIdx * 6 + 5] as usize
        if dOff > edgeCount || dCnt > edgeCount -% dOff { return PkgResolver.statusPhantomImport() }
        for k in 0..dCnt {
            if edgeWords[(dOff +% k) * 6] == importedNameHash { return PkgResolver.statusOk() }
        }
        PkgResolver.statusPhantomImport()
    }
}

test "PkgResolver: diamond D@1.2+D@2.0 coexistence, 0.2/0.3 separation, MVS, [patch], conflict E0402 & phantom E0405" {
    let hApp: u64 = 100
    let hB: u64 = 200
    let hC: u64 = 300
    let hD: u64 = 400
    let b1: u64 = PkgMangle.compatBucket(major: 1, minor: 0, patch: 0)
    let b2: u64 = PkgMangle.compatBucket(major: 2, minor: 0, patch: 0)
    let b02: u64 = PkgMangle.compatBucket(major: 0, minor: 2, patch: 0)
    let b03: u64 = PkgMangle.compatBucket(major: 0, minor: 3, patch: 0)

    var cands = Span<u64>(stack: 60)
    var edges = Span<u64>(stack: 60)
    var patches = Span<u64>(stack: 12)
    var roots = Span<u32>(stack: 4)
    var sel = Span<u64>(heap: 16_384)
    defer { sel.deallocate() }

    // Edges: App->B(^1.0), App->C(^1.0); B->D(^1.1), B->D(^0.2); C->D(^1.4), C->D(^2.0), C->D(^0.3)
    PkgResolver.setEdge(&edges, idx: 0, targetNameHash: hB, targetBucket: b1, minVer: PkgMangle.packVersion(major: 1, minor: 0, patch: 0), maxVer: 0, isExact: false)
    PkgResolver.setEdge(&edges, idx: 1, targetNameHash: hC, targetBucket: b1, minVer: PkgMangle.packVersion(major: 1, minor: 0, patch: 0), maxVer: 0, isExact: false)
    PkgResolver.setEdge(&edges, idx: 2, targetNameHash: hD, targetBucket: b1, minVer: PkgMangle.packVersion(major: 1, minor: 1, patch: 0), maxVer: 0, isExact: false)
    PkgResolver.setEdge(&edges, idx: 3, targetNameHash: hD, targetBucket: b02, minVer: PkgMangle.packVersion(major: 0, minor: 2, patch: 0), maxVer: 0, isExact: false)
    PkgResolver.setEdge(&edges, idx: 4, targetNameHash: hD, targetBucket: b1, minVer: PkgMangle.packVersion(major: 1, minor: 4, patch: 0), maxVer: 0, isExact: false)
    PkgResolver.setEdge(&edges, idx: 5, targetNameHash: hD, targetBucket: b2, minVer: PkgMangle.packVersion(major: 2, minor: 0, patch: 0), maxVer: 0, isExact: false)
    PkgResolver.setEdge(&edges, idx: 6, targetNameHash: hD, targetBucket: b03, minVer: PkgMangle.packVersion(major: 0, minor: 3, patch: 0), maxVer: 0, isExact: false)

    // Candidates: 0=App@1.0, 1=B@1.0, 2=C@1.0, 3=D@1.2, 4=D@1.4, 5=D@1.9, 6=D@2.0, 7=D@0.2.1, 8=D@0.3.0
    PkgResolver.setCandidate(&cands, idx: 0, nameHash: hApp, bucket: b1, packedVer: PkgMangle.packVersion(major: 1, minor: 0, patch: 0), sourceHash: 1, depOff: 0, depCnt: 2)
    PkgResolver.setCandidate(&cands, idx: 1, nameHash: hB, bucket: b1, packedVer: PkgMangle.packVersion(major: 1, minor: 0, patch: 0), sourceHash: 2, depOff: 2, depCnt: 2)
    PkgResolver.setCandidate(&cands, idx: 2, nameHash: hC, bucket: b1, packedVer: PkgMangle.packVersion(major: 1, minor: 0, patch: 0), sourceHash: 3, depOff: 4, depCnt: 3)
    PkgResolver.setCandidate(&cands, idx: 3, nameHash: hD, bucket: b1, packedVer: PkgMangle.packVersion(major: 1, minor: 2, patch: 0), sourceHash: 4, depOff: 0, depCnt: 0)
    PkgResolver.setCandidate(&cands, idx: 4, nameHash: hD, bucket: b1, packedVer: PkgMangle.packVersion(major: 1, minor: 4, patch: 0), sourceHash: 5, depOff: 0, depCnt: 0)
    PkgResolver.setCandidate(&cands, idx: 5, nameHash: hD, bucket: b1, packedVer: PkgMangle.packVersion(major: 1, minor: 9, patch: 0), sourceHash: 6, depOff: 0, depCnt: 0)
    PkgResolver.setCandidate(&cands, idx: 6, nameHash: hD, bucket: b2, packedVer: PkgMangle.packVersion(major: 2, minor: 0, patch: 0), sourceHash: 7, depOff: 0, depCnt: 0)
    PkgResolver.setCandidate(&cands, idx: 7, nameHash: hD, bucket: b02, packedVer: PkgMangle.packVersion(major: 0, minor: 2, patch: 1), sourceHash: 8, depOff: 0, depCnt: 0)
    PkgResolver.setCandidate(&cands, idx: 8, nameHash: hD, bucket: b03, packedVer: PkgMangle.packVersion(major: 0, minor: 3, patch: 0), sourceHash: 9, depOff: 0, depCnt: 0)
    roots[0] = 0

    // 1. MVS unifies D@1.x to D@1.4 (cand 4, NOT 1.9!), while D@2.0, D@0.2.1 & D@0.3.0 ALL coexist (7 selected packages)!
    let res: ResolveResult = PkgResolver.resolve(cands, candCount: 9, edges, edgeCount: 7, patches, patchCount: 0, roots, rootCount: 1, &sel)
    expect(res.status == 0 && res.selectedCount == 7)
    var d1Cand: u64 = 99
    for i in 0..res.selectedCount {
        if sel[i * 4] == hD && sel[i * 4 + 1] == b1 { d1Cand = sel[i * 4 + 2] }
    }
    expect(d1Cand == 4)

    // 2. [patch] override forces (hD, b1) -> cand 5 (D@1.9)!
    PkgResolver.setPatch(&patches, idx: 0, nameHash: hD, bucket: b1, overrideCandIdx: 5)
    let resP: ResolveResult = PkgResolver.resolve(cands, candCount: 9, edges, edgeCount: 7, patches, patchCount: 1, roots, rootCount: 1, &sel)
    expect(resP.status == 0)
    for i in 0..resP.selectedCount {
        if sel[i * 4] == hD && sel[i * 4 + 1] == b1 { d1Cand = sel[i * 4 + 2] }
    }
    expect(d1Cand == 5)

    // 3. Phantom dependency isolation: App directly depends on B & C, NOT transitive D -> E0405!
    expect(PkgResolver.checkDirectImport(cands, candCount: 9, edges, edgeCount: 7, importerCandIdx: 0, importedNameHash: hB) == 0)
    expect(PkgResolver.checkDirectImport(cands, candCount: 9, edges, edgeCount: 7, importerCandIdx: 0, importedNameHash: hD) == PkgResolver.statusPhantomImport())

    // 4. Version conflict E0402: B requires D < 1.3 while C requires D >= 1.4!
    PkgResolver.setEdge(&edges, idx: 2, targetNameHash: hD, targetBucket: b1, minVer: PkgMangle.packVersion(major: 1, minor: 1, patch: 0), maxVer: PkgMangle.packVersion(major: 1, minor: 3, patch: 0), isExact: false)
    let resC: ResolveResult = PkgResolver.resolve(cands, candCount: 9, edges, edgeCount: 7, patches, patchCount: 0, roots, rootCount: 1, &sel)
    expect(resC.status == PkgResolver.statusConflict() && resC.conflictNameHash == hD && resC.conflictBucket == b1)
}
