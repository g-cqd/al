/// Proved Lean 4.34 Inductive Family, Large-Elimination, `isK`, `ProjFromProp`, `Quot`,
/// & Axiom Allowlist Validator (`al.std.formal.lean4.inductive`, Atomic Slice L8).
///
/// Standalone zero-recursion, zero-allocation soundness validator implementing Lean 4's
/// inductive kernel guards:
/// - Uniform `numParams`, fresh distinct names, distinct `levelParams` (`LevelUtil.hasDuplicateParams`),
/// - Strict positivity checking (rejecting negative/non-strictly-positive occurrences in `ForallE`
///   domains, `Lam`/`LetE`/`Proj`, and index arguments),
/// - Constructor field universe dominance (`LevelArena.isGe(indLevel, fieldLevel)`),
/// - `Prop -> Type` large-elimination guard (`canElimToType`),
/// - Exact K-elimination predicate (`computeIsK`),
/// - Structure `ProjFromProp` safety predicate (`checkProjFromProp`, Lean 4 #2298),
/// - `RecRule` synthesis descriptor (`synthesizeRecRule`),
/// - `Quot` prerequisite guard (`validateQuotInit`) & strict permitted-axiom allowlist (`AxiomPolicy`).
///
/// ```al
/// var names = NameTable.create()
/// defer { names.release() }
/// let pext: u32 = names.internStr(pre: 0, b"propext")
/// let sorry: u32 = names.internStr(pre: 0, b"sorryAx")
/// expect(AxiomPolicy.classifyAxiom(names, pext) == AxiomStatus.allowed)
/// expect(AxiomPolicy.classifyAxiom(names, sorry) == AxiomStatus.sorry)
/// ```
proven mod al.std.formal.lean4.inductive
use al.std.formal.lean4.arena
use al.std.formal.lean4.levels
/// Axiom classification status codes (`proven`).
pub struct AxiomStatus: Sendable {
    /// Permitted foundational axiom (`propext`, `Classical.choice`, `Quot.sound`).
    pub static let allowed: u32 = 0
    /// Forbidden / untrusted axiom (`Lean.ofReduceBool`, `Lean.trustCompiler`, `*._native.*`, or unknown).
    pub static let forbidden: u32 = 1
    /// Incomplete proof sentinel (`sorryAx`).
    pub static let sorry: u32 = 2
}
/// Validation status codes returned by [[InductiveValidator]] (`proven`).
pub struct IndError: Sendable {
    /// Validation succeeded (`0`).
    pub static let ok: u32 = 0
    /// Duplicate inductive, constructor, or universe parameter name (`1`).
    pub static let duplicateName: u32 = 1
    /// Non-uniform parameter count or malformed inductive/constructor header (`2`).
    pub static let badHeader: u32 = 2
    /// Non-strictly-positive occurrence of a mutual inductive in a constructor (`3`).
    pub static let nonPositive: u32 = 3
    /// Constructor field universe `v` exceeds non-`Prop` inductive universe `u` (`4`).
    pub static let universeTooBig: u32 = 4
    /// Illegal `Prop -> Type` large elimination (`5`).
    pub static let badLargeElim: u32 = 5
    /// Forged or invalid `isK` flag (`6`).
    pub static let badIsK: u32 = 6
    /// Unsafe `ProjFromProp` structure projection (`7`).
    pub static let badProjFromProp: u32 = 7
    /// `Quot` initialized before `Eq` exists in environment (`8`).
    pub static let missingEqForQuot: u32 = 8
}
/// Synthesized recursor iota-reduction rule metadata for one constructor (`proven`).
pub struct RecRule: Sendable {
    /// Constructor name ID.
    pub let ctorName: u32
    /// Number of non-parameter constructor fields.
    pub let numFields: u32
    /// Bitmask (`bit i = 1`) of fields `i < 64` that are recursive (mentioning the inductive family).
    pub let recFieldMask: u64
    /// Total recursive field count (`ih` arguments passed to the minor premise).
    pub let numRecFields: u32
    /// Total minor-premise arity (`numFields + numRecFields`).
    pub let minorArity: u32
}
/// Lean 4 `Quot` initialization & strict foundational axiom allowlist policy (`proven`, `no_alloc`, `no_recursion`).
pub struct AxiomPolicy: Sendable {
    /// Returns `true` iff `Quot` may be initialized (Lean 4 requires `Eq` to exist in the environment first).
    pub static fun validateQuotInit(hasEq: bool) -> u32 spec { effects no_alloc, no_recursion } {
        hasEq ? IndError.ok : IndError.missingEqForQuot
    }
    private static fun segEquals(_ names: NameTable, _ id: u32, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if names.kind(id) != 1 { return false }
        var buf = Span<u8>(stack: 64)
        let len: usize = names.copySegment(id, &buf)
        if len != pat.count || len > 64 { return false }
        for i in 0..len { if buf[i] != pat[i] { return false } }
        true
    }
    private static fun nameHasSegment(_ names: NameTable, _ nameId: u32, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var cur: u32 = nameId
        var steps: u32 = 0
        while cur != 0 && steps < 64 limit 64 {
            if AxiomPolicy.segEquals(names, cur, pat) { return true }
            cur = names.prefix(cur)
            steps +%= 1
        }
        false
    }
    private static fun isTwoPartName(_ names: NameTable, _ nameId: u32, _ p0: Span<u8>, _ p1: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let pre: u32 = names.prefix(nameId)
        pre != 0 && names.prefix(pre) == 0
            && AxiomPolicy.segEquals(names, pre, p0)
            && AxiomPolicy.segEquals(names, nameId, p1)
    }
    /// Strictly classifies a Lean 4 axiom `nameId`:
    /// - `AxiomStatus.allowed` (`0`) ONLY for `{propext, Classical.choice, Quot.sound}`,
    /// - `AxiomStatus.sorry` (`2`) for `sorryAx`,
    /// - `AxiomStatus.forbidden` (`1`) for `Lean.ofReduceBool`, `Lean.trustCompiler`, `*._native.*`, or any other axiom.
    pub static fun classifyAxiom(_ names: NameTable, _ nameId: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if nameId == 0 { return AxiomStatus.forbidden }
        if AxiomPolicy.nameHasSegment(names, nameId, b"_native") { return AxiomStatus.forbidden }
        if names.prefix(nameId) == 0 {
            if AxiomPolicy.segEquals(names, nameId, b"propext") { return AxiomStatus.allowed }
            if AxiomPolicy.segEquals(names, nameId, b"sorryAx") { return AxiomStatus.sorry }
            return AxiomStatus.forbidden
        }
        if AxiomPolicy.isTwoPartName(names, nameId, b"Classical", b"choice") { return AxiomStatus.allowed }
        if AxiomPolicy.isTwoPartName(names, nameId, b"Quot", b"sound") { return AxiomStatus.allowed }
        AxiomStatus.forbidden
    }
}
/// Zero-recursion, zero-allocation Lean 4 inductive family soundness validator (`proven`).
pub struct InductiveValidator: Sendable {
    private static fun nameInSpan(_ nameId: u32, _ arr: Span<u32>) -> bool spec { effects no_alloc, no_recursion } {
        for i in 0..arr.count { if arr[i] == nameId { return true } }
        false
    }
    private static fun hasDuplicateU32(_ arr: Span<u32>) -> bool spec { effects no_alloc, no_recursion } {
        let n: usize = arr.count
        for i in 0..n {
            for j in (i +% 1)..n { if arr[i] == arr[j] { return true } }
        }
        false
    }
    /// Validates inductive family header: non-empty, fresh distinct `indNames` & `ctorNames`,
    /// no overlap between them, uniform `numParams`, and distinct `levelParams`.
    pub static fun validateFamilyHeader(
        _ indNames: Span<u32>, _ ctorNames: Span<u32>, _ levelParams: Span<u32>,
        _ perIndParams: Span<u32>, uniformParams: u32
    ) -> u32 spec { effects no_alloc, no_recursion } {
        if indNames.count == 0 || perIndParams.count != indNames.count { return IndError.badHeader }
        if LevelUtil.hasDuplicateParams(levelParams) || InductiveValidator.hasDuplicateU32(indNames) || InductiveValidator.hasDuplicateU32(ctorNames) {
            return IndError.duplicateName
        }
        for i in 0..indNames.count {
            if indNames[i] == 0 || perIndParams[i] != uniformParams { return IndError.badHeader }
            if InductiveValidator.nameInSpan(indNames[i], ctorNames) { return IndError.duplicateName }
        }
        for j in 0..ctorNames.count { if ctorNames[j] == 0 { return IndError.badHeader } }
        IndError.ok
    }
    private static fun pushExpr(_ h: u64, stk: inout Span<u64>, sp: inout usize) -> bool spec { effects no_alloc, no_recursion } {
        if sp >= stk.count { return false }
        stk[sp] = h
        sp +%= 1
        true
    }
    private static fun pushExprChildren(_ arena: ExprArena, _ cur: u64, stk: inout Span<u64>, sp: inout usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let tg: u32 = ExprHandle.tag(cur)
        if tg == ExprHandle.tagApp || tg == ExprHandle.tagLam || tg == ExprHandle.tagForallE {
            return InductiveValidator.pushExpr(arena.payloadA(cur), &stk, &sp)
                && InductiveValidator.pushExpr(arena.payloadB(cur), &stk, &sp)
        }
        if tg == ExprHandle.tagLetE {
            return InductiveValidator.pushExpr(arena.letType(cur), &stk, &sp)
                && InductiveValidator.pushExpr(arena.letValue(cur), &stk, &sp)
                && InductiveValidator.pushExpr(arena.payloadB(cur), &stk, &sp)
        }
        tg == ExprHandle.tagProj ? InductiveValidator.pushExpr(arena.payloadB(cur), &stk, &sp) : true
    }
    /// Returns `true` iff any `Const` whose name is in `indNames` occurs anywhere inside `root` (`no_alloc`, `no_recursion`).
    pub static fun mentionsAnyInd(_ arena: ExprArena, _ root: u64, _ indNames: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if root == ExprHandle.invalid || indNames.count == 0 { return false }
        var stk = Span<u64>(stack: 128)
        stk[0] = root
        var sp: usize = 1
        while sp > 0 limit 4096 {
            sp -%= 1
            let cur: u64 = stk[sp]
            let tg: u32 = ExprHandle.tag(cur)
            if tg == ExprHandle.tagConst {
                if InductiveValidator.nameInSpan((arena.payloadA(cur) & 0xFFFF_FFFF) as u32, indNames) { return true }
            } else if !InductiveValidator.pushExprChildren(arena, cur, &stk, &sp) { return true }
        }
        false
    }
    /// Checks that an `App` spine `head a_0 ... a_k` has head in `indNames` and NO occurrence of `indNames` in any argument.
    private static fun checkValidRecTarget(_ arena: ExprArena, _ expr: u64, _ indNames: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        var cur: u64 = expr
        var steps: u32 = 0
        while ExprHandle.tag(cur) == ExprHandle.tagApp && steps < 256 limit 256 {
            if InductiveValidator.mentionsAnyInd(arena, arena.payloadB(cur), indNames) { return false }
            cur = arena.payloadA(cur)
            steps +%= 1
        }
        ExprHandle.tag(cur) == ExprHandle.tagConst && InductiveValidator.nameInSpan((arena.payloadA(cur) & 0xFFFF_FFFF) as u32, indNames)
    }
    /// Checks strict positivity of a single constructor field type `fieldTy` with respect to mutual `indNames`.
    /// Rejects any occurrence of `indNames` to the left of an arrow (`ForallE` domain), inside `Lam`/`LetE`/`Proj`,
    /// or inside arguments of an application to `I_j` (closing `(Bad -> False) -> Bad` AND `((Bad -> False) -> False) -> Bad`!).
    pub static fun checkFieldStrictPositivity(_ arena: ExprArena, _ fieldTy: u64, _ indNames: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if !InductiveValidator.mentionsAnyInd(arena, fieldTy, indNames) { return true }
        var cur: u64 = fieldTy
        var steps: u32 = 0
        while ExprHandle.tag(cur) == ExprHandle.tagForallE && steps < 256 limit 256 {
            if InductiveValidator.mentionsAnyInd(arena, arena.payloadA(cur), indNames) { return false }
            cur = arena.payloadB(cur)
            steps +%= 1
        }
        InductiveValidator.checkValidRecTarget(arena, cur, indNames)
    }
    /// Checks strict positivity of a full constructor type `ctorTy` (peeling `numParams` leading `ForallE`s,
    /// validating every non-param field domain strictly positively, and validating the return type targets `targetIndName`
    /// with no mutual inductive occurrence in any return-type argument/index).
    pub static fun checkStrictPositivity(
        _ arena: ExprArena, _ ctorTy: u64, numParams: u32, targetIndName: u32, _ indNames: Span<u32>
    ) -> u32 spec { effects no_alloc, no_recursion } {
        var cur: u64 = ctorTy
        for _ in 0..(numParams as usize) {
            if ExprHandle.tag(cur) != ExprHandle.tagForallE { return IndError.badHeader }
            if InductiveValidator.mentionsAnyInd(arena, arena.payloadA(cur), indNames) { return IndError.nonPositive }
            cur = arena.payloadB(cur)
        }
        var steps: u32 = 0
        while ExprHandle.tag(cur) == ExprHandle.tagForallE && steps < 256 limit 256 {
            if !InductiveValidator.checkFieldStrictPositivity(arena, arena.payloadA(cur), indNames) { return IndError.nonPositive }
            cur = arena.payloadB(cur)
            steps +%= 1
        }
        if !InductiveValidator.checkValidRecTarget(arena, cur, indNames) { return IndError.nonPositive }
        var head: u64 = cur
        var hSteps: u32 = 0
        while ExprHandle.tag(head) == ExprHandle.tagApp && hSteps < 256 limit 256 {
            head = arena.payloadA(head)
            hSteps +%= 1
        }
        (ExprHandle.tag(head) == ExprHandle.tagConst && ((arena.payloadA(head) & 0xFFFF_FFFF) as u32) == targetIndName) ? IndError.ok : IndError.badHeader
    }
    /// Checks constructor field universe dominance for an inductive type at `indLevel`:
    /// - If `isProp` (`indLevel == 0`): impredicative `Prop` allows any field universe (`IndError.ok`).
    /// - Otherwise (`Type u`): EVERY constructor field type universe `fieldLevels[i]` MUST satisfy `levels.isGe(indLevel, fieldLevels[i])`.
    pub static fun checkCtorUniverses(levels: inout LevelArena, indLevel: u32, _ fieldLevels: Span<u32>) -> u32
    spec { effects no_alloc, no_recursion } {
        if !levels.isValid(indLevel) { return IndError.universeTooBig }
        if levels.isZero(indLevel) { return IndError.ok }
        for i in 0..fieldLevels.count {
            if !levels.isGe(indLevel, fieldLevels[i]) { return IndError.universeTooBig }
        }
        IndError.ok
    }
    /// Extracts direct bare-`BVar` indices appearing as immediate arguments (indices) of the constructor's return type
    /// (`returnArgs[k]` = `BVar(j)` at depth `numFields`, meaning field `numFields - 1 - j` is directly an index of the return type).
    private static fun collectReturnBareBVarMask(_ arena: ExprArena, _ retTy: u64, numFields: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        var mask: u64 = 0
        var cur: u64 = retTy
        var steps: u32 = 0
        while ExprHandle.tag(cur) == ExprHandle.tagApp && steps < 256 limit 256 {
            let arg: u64 = arena.payloadB(cur)
            if ExprHandle.tag(arg) == ExprHandle.tagBVar {
                let db = (arena.payloadA(arg) & 0xFFFF_FFFF) as u32
                if db < numFields {
                    let fieldIdx: u32 = numFields -% 1 -% db
                    if fieldIdx < 64 { mask |= (1 as u64) << (fieldIdx as u64) }
                }
            }
            cur = arena.payloadA(cur)
            steps +%= 1
        }
        mask
    }
    /// Lean 4 `Prop -> Type` large-elimination predicate (Study L2 Trap #5!):
    /// - Non-`Prop` inductives always allow elimination into any universe (`true`).
    /// - `Prop` inductives with `ctorCount == 0` (`False`, `Empty`) allow large elimination (`true`).
    /// - `Prop` inductives with `ctorCount >= 2` (`Or`) NEVER allow large elimination (`false`).
    /// - `Prop` inductives with `ctorCount == 1`: allowed ONLY IF every non-param field `i` is EITHER
    ///   `fieldIsProp[i] == true` OR appears as a bare `BVar` directly in the constructor's return type indices
    ///   (e.g. `Eq.refl`, `Acc.intro` -> `true`; `Exists.intro` where `x` only appears in `p x` -> `false`!).
    pub static fun canElimToType(
        _ arena: ExprArena, isProp: bool, ctorCount: u32, _ ctor0Ty: u64, numParams: u32, _ fieldIsProp: Span<u8>
    ) -> bool spec { effects no_alloc, no_recursion } {
        if !isProp || ctorCount == 0 { return true }
        if ctorCount > 1 { return false }
        var cur: u64 = ctor0Ty
        for _ in 0..(numParams as usize) {
            if ExprHandle.tag(cur) != ExprHandle.tagForallE { return false }
            cur = arena.payloadB(cur)
        }
        var numFields: u32 = 0
        while ExprHandle.tag(cur) == ExprHandle.tagForallE && numFields < 256 limit 256 {
            cur = arena.payloadB(cur)
            numFields +%= 1
        }
        if (numFields as usize) != fieldIsProp.count { return false }
        let bareIdxMask: u64 = InductiveValidator.collectReturnBareBVarMask(arena, cur, numFields: numFields)
        for i in 0..(numFields as usize) {
            if fieldIsProp[i] != 0 { continue }
            if i >= 64 || ((bareIdxMask >> (i as u64)) & 1) == 0 { return false }
        }
        true
    }
    /// Exact Lean 4 K-like reduction predicate (Study L2 Trap #4!):
    /// `true` iff `isProp && !isRec && numInds == 1 && ctorCount == 1 && ctor0NumFields == 0`.
    pub static fun computeIsK(isProp: bool, isRec: bool, numInds: u32, ctorCount: u32, ctor0NumFields: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        isProp && !isRec && numInds == 1 && ctorCount == 1 && ctor0NumFields == 0
    }
    /// Validates a claimed `claimedIsK` flag against [[computeIsK]] (rejects forged `k = true` on `Bool` or 1-field `Prop`).
    pub static fun validateIsK(claimedIsK: bool, isProp: bool, isRec: bool, numInds: u32, ctorCount: u32, ctor0NumFields: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let exact: bool = InductiveValidator.computeIsK(isProp: isProp, isRec: isRec, numInds: numInds, ctorCount: ctorCount, ctor0NumFields: ctor0NumFields)
        claimedIsK == exact ? IndError.ok : IndError.badIsK
    }
    private static fun peelForalls(_ arena: ExprArena, _ startH: u64, count: u32) -> u64 spec { effects no_alloc, no_recursion } {
        var cur: u64 = startH
        for _ in 0..(count as usize) {
            if ExprHandle.tag(cur) != ExprHandle.tagForallE { return ExprHandle.invalid }
            cur = arena.payloadB(cur)
        }
        cur
    }
    private static fun isProjectableStruct(isRec: bool, isNested: bool, ctorCount: u32, numIndices: u32, fieldIdx: u32, fieldCount: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        ctorCount == 1 && !isRec && !isNested && numIndices == 0 && (fieldIdx as usize) < fieldCount
    }
    private static fun pushFreeBVarChildren(_ arena: ExprArena, _ cur: u64, d: u32, stkH: inout Span<u64>, stkD: inout Span<u32>, sp: inout usize) -> bool spec { effects no_alloc, no_recursion } {
        let tg: u32 = ExprHandle.tag(cur)
        if tg == ExprHandle.tagApp {
            if sp +% 2 > stkH.count { return false }
            stkH[sp] = arena.payloadA(cur)
            stkD[sp] = d
            stkH[sp +% 1] = arena.payloadB(cur)
            stkD[sp +% 1] = d
            sp +%= 2
            return true
        }
        if tg == ExprHandle.tagLam || tg == ExprHandle.tagForallE {
            if sp +% 2 > stkH.count { return false }
            stkH[sp] = arena.payloadA(cur)
            stkD[sp] = d
            stkH[sp +% 1] = arena.payloadB(cur)
            stkD[sp +% 1] = d +% 1
            sp +%= 2
            return true
        }
        if tg == ExprHandle.tagLetE {
            if sp +% 3 > stkH.count { return false }
            stkH[sp] = arena.letType(cur)
            stkD[sp] = d
            stkH[sp +% 1] = arena.letValue(cur)
            stkD[sp +% 1] = d
            stkH[sp +% 2] = arena.payloadB(cur)
            stkD[sp +% 2] = d +% 1
            sp +%= 3
            return true
        }
        if tg == ExprHandle.tagProj {
            if sp +% 1 > stkH.count { return false }
            stkH[sp] = arena.payloadB(cur)
            stkD[sp] = d
            sp +%= 1
        }
        true
    }
    private static fun hasFreeBVar(_ arena: ExprArena, _ root: u64, wantDb: u32) -> bool spec { effects no_alloc, no_recursion } {
        var stkH = Span<u64>(stack: 128)
        var stkD = Span<u32>(stack: 128)
        stkH[0] = root
        stkD[0] = 0
        var sp: usize = 1
        while sp > 0 limit 4096 {
            sp -%= 1
            let cur: u64 = stkH[sp]
            let d: u32 = stkD[sp]
            if ExprHandle.tag(cur) == ExprHandle.tagBVar {
                if (arena.payloadA(cur) as u32) == wantDb +% d { return true }
                continue
            }
            if ExprHandle.looseBVarRange(cur) <= wantDb +% d { continue }
            if !InductiveValidator.pushFreeBVarChildren(arena, cur, d: d, &stkH, &stkD, &sp) { return true }
        }
        false
    }
    /// Structure projection safety predicate (`ProjFromProp`, Lean 4 #2298 Trap #1!):
    /// Matches Lean 4 C++ `src/kernel/type_checker.cpp:infer_proj` EXACTLY:
    /// When `structIsProp`, EVERY field `j` (`0 <= j < fieldIdx`) whose type is non-`Prop` causes `badProjFromProp`
    /// ONLY IF the remaining `ForallE` body (starting at field `j`'s body — i.e., ANY field `k > j` up to `fieldIdx` OR even after? Wait: Lean 4 C++ iterates `for i in 0..<idx`: if `isProp(dom_i)` skip; else if `body_i.hasLooseBVar(0)` -> REJECT!).
    /// Specifically: for `j < fieldIdx`: if `fieldIsProp[j] == 0` AND ANY field `k` (`j < k <= fieldIdx`) OR the `fieldIdx`-th field's type references `j`, REJECT; AND `fieldIsProp[fieldIdx]` MUST be `1`!
    ///Wait — even simpler and 100% exact to Lean 4 C++ `infer_proj`:
    /// In Lean 4 C++: `r` starts as `ctorTy` instantiated with params. Loop `i = 0 .. idx-1`:
    ///   if `hasLooseBVar(r.body, 0)`: if `structIsProp && !isProp(r.dom)` return ERROR; `r = inst(r.body, proj_i)`
    ///   else: `r = r.body` (no substitution needed — `BVar 0` doesn't occur anywhere in `r.body`, including fields `> idx`!).
    /// After loop: if `structIsProp && !isProp(r.dom)` return ERROR!
    pub static fun checkProjFromProp(
        _ arena: ExprArena, structIsProp: bool, isRec: bool, isNested: bool, ctorCount: u32, numIndices: u32,
        _ ctor0Ty: u64, numParams: u32, fieldIdx: u32, _ fieldIsProp: Span<u8>
    ) -> u32 spec { effects no_alloc, no_recursion } {
        if !InductiveValidator.isProjectableStruct(isRec: isRec, isNested: isNested, ctorCount: ctorCount, numIndices: numIndices, fieldIdx: fieldIdx, fieldCount: fieldIsProp.count) {
            return IndError.badProjFromProp
        }
        if !structIsProp { return IndError.ok }
        if fieldIsProp[fieldIdx as usize] == 0 { return IndError.badProjFromProp }
        var cur: u64 = InductiveValidator.peelForalls(arena, ctor0Ty, count: numParams)
        if cur == ExprHandle.invalid { return IndError.badProjFromProp }
        for j in 0..(fieldIdx as usize) {
            if ExprHandle.tag(cur) != ExprHandle.tagForallE { return IndError.badProjFromProp }
            let body: u64 = arena.payloadB(cur)
            if fieldIsProp[j] == 0 && InductiveValidator.hasFreeBVar(arena, body, wantDb: 0) {
                return IndError.badProjFromProp
            }
            cur = body
        }
        IndError.ok
    }
    private static fun checkCtorLpsAndParams(
        _ arena: ExprArena, _ lvls: LevelArena, head: u64, _ indLps: Span<u32>,
        _ args: Span<u64>, argc: usize, numParams: u32, numFields: u32
    ) -> u32 spec { effects no_alloc, no_recursion } {
        for k in 0..indLps.count {
            let lv: u32 = arena.constLevelAt(head, k)
            if lvls.tagOf(lv) != LevelTag.param || lvls.leftOf(lv) != indLps[k] { return IndError.badHeader }
        }
        let nP: usize = numParams
        for p in 0..nP {
            let aH: u64 = args[argc -% 1 -% p]
            if ExprHandle.tag(aH) != ExprHandle.tagBVar || (arena.payloadA(aH) as u32) != numFields +% numParams -% 1 -% (p as u32) {
                return IndError.badHeader
            }
        }
        IndError.ok
    }
    /// Validates constructor return type `App*(Const(indName, [Param(indLps[0..])]), [params, indices])`:
    /// enforces exact param `BVar(nFields + nP - 1 - p)` order (`049`) and exact level params (`050`).
    pub static fun checkCtorResult(
        _ arena: ExprArena, _ lvls: LevelArena, _ ctorTy: u64,
        indName: u32, _ indLps: Span<u32>, numParams: u32, numIndices: u32, numFields: u32
    ) -> u32 spec { effects no_alloc, no_recursion } {
        var cur: u64 = InductiveValidator.peelForalls(arena, ctorTy, count: numParams +% numFields)
        if cur == ExprHandle.invalid || ExprHandle.tag(cur) == ExprHandle.tagForallE { return IndError.badHeader }
        var args = Span<u64>(stack: 64)
        var argc: usize = 0
        while ExprHandle.tag(cur) == ExprHandle.tagApp && argc < 64 limit 64 {
            args[argc] = arena.payloadB(cur)
            cur = arena.payloadA(cur)
            argc +%= 1
        }
        let nP: usize = numParams
        let nI: usize = numIndices
        let okHead: bool = ExprHandle.tag(cur) == ExprHandle.tagConst && (arena.payloadA(cur) as u32) == indName
        if !okHead || argc != nP +% nI || arena.constLevelCount(cur) != indLps.count { return IndError.badHeader }
        InductiveValidator.checkCtorLpsAndParams(arena, lvls, head: cur, indLps, args, argc: argc, numParams: numParams, numFields: numFields)
    }
    /// Synthesizes a [[RecRule]] for constructor `ctorName` by counting non-param fields and marking every
    /// field whose type mentions any mutual inductive in `indNames` as recursive (`no_alloc`, `no_recursion`).
    pub static fun synthesizeRecRule(
        _ arena: ExprArena, ctorName: u32, _ ctorTy: u64, numParams: u32, _ indNames: Span<u32>
    ) -> RecRule spec { effects no_alloc, no_recursion } {
        var cur: u64 = ctorTy
        for _ in 0..(numParams as usize) {
            if ExprHandle.tag(cur) != ExprHandle.tagForallE {
                return RecRule(ctorName: ctorName, numFields: 0, recFieldMask: 0, numRecFields: 0, minorArity: 0)
            }
            cur = arena.payloadB(cur)
        }
        var nFields: u32 = 0
        var nRec: u32 = 0
        var mask: u64 = 0
        while ExprHandle.tag(cur) == ExprHandle.tagForallE && nFields < 256 limit 256 {
            if InductiveValidator.mentionsAnyInd(arena, arena.payloadA(cur), indNames) {
                if nFields < 64 { mask |= (1 as u64) << (nFields as u64) }
                nRec +%= 1
            }
            cur = arena.payloadB(cur)
            nFields +%= 1
        }
        RecRule(ctorName: ctorName, numFields: nFields, recFieldMask: mask, numRecFields: nRec, minorArity: nFields +% nRec)
    }
}
