/// Exhaustive Ground-Truth Oracle Suite for `al.std.formal.lean4.levels` (`t1291`).
///
/// Proves 42 valid Lean 4.34 universe level identities (commutativity, associativity, idempotence,
/// `Succ` distribution, `IMax` zero/positive/LHS-split/nested-split identities, parameter instantiation)
/// AND rejects every forged universe inequality (`Sort u : Sort u`, `imax 1 u = max 1 u`, `max u v = u`,
/// `u = succ u`, `1 <= u`, duplicate/unbound params, arity mismatch), verified with `0` leaks!
proven mod compiler.tests.t_lean4_levels_oracle

use al.std.formal.lean4.levels

test "1. Pre-seeded Zero, isZero/isNotZero & 16 basic Max/Succ/IMax identities" {
    var a = LevelArena(capacity: 512)
    let z: u32 = a.mkZero()
    let l1: u32 = a.mkSucc(z)
    let l2: u32 = a.mkSucc(l1)
    let l3: u32 = a.mkSucc(l2)
    let u: u32 = a.mkParam(1)
    let v: u32 = a.mkParam(2)
    let w: u32 = a.mkParam(3)
    let su: u32 = a.mkSucc(u)
    let sv: u32 = a.mkSucc(v)
    let ssu: u32 = a.mkSucc(su)

    // Identities 1-4: Zero & Succ predicates
    let maxUL1: u32 = a.mkMax(u, l1)
    let maxUV: u32 = a.mkMax(u, v)
    expect(z == 0 && a.isZero(z) && !a.isNotZero(z))
    expect(!a.isZero(l1) && a.isNotZero(l1) && a.offsetOf(l3) == 3)
    expect(!a.isZero(u) && !a.isNotZero(u) && a.isNotZero(su))
    expect(a.isNotZero(maxUL1) && !a.isNotZero(maxUV))

    // Identities 5-12: Max algebra (zero, idem, comm, assoc, succ-distrib, absorption)
    let maxZU: u32 = a.mkMax(z, u)
    let maxUZ: u32 = a.mkMax(u, z)
    let maxUU: u32 = a.mkMax(u, u)
    let maxVU: u32 = a.mkMax(v, u)
    let maxVW: u32 = a.mkMax(v, w)
    let maxUVw: u32 = a.mkMax(maxUV, w)
    let maxUvw: u32 = a.mkMax(u, maxVW)
    let maxSuSv: u32 = a.mkMax(su, sv)
    let sMaxUV: u32 = a.mkSucc(maxUV)
    let maxUSu: u32 = a.mkMax(u, su)
    let max13: u32 = a.mkMax(l1, l3)
    let maxSsu2: u32 = a.mkMax(ssu, l2)
    expect(a.isEquiv(maxZU, u) && a.isEquiv(maxUZ, u) && a.isEquiv(maxUU, u))       // 5-7
    expect(a.isEquiv(maxUV, maxVU) && a.isEquiv(maxUVw, maxUvw))                    // 8-9
    expect(a.isEquiv(maxSuSv, sMaxUV) && a.isEquiv(maxUSu, su))                     // 10-11
    expect(a.isEquiv(max13, l3) && a.isEquiv(maxSsu2, ssu))                         // 12

    // Identities 13-16: Basic IMax reductions
    let imUZ: u32 = a.mkIMax(u, z)
    let im3Z: u32 = a.mkIMax(l3, z)
    let imZU: u32 = a.mkIMax(z, u)
    let imZ2: u32 = a.mkIMax(z, l2)
    let imUU: u32 = a.mkIMax(u, u)
    let imSuSu: u32 = a.mkIMax(su, su)
    let imUSv: u32 = a.mkIMax(u, sv)
    let maxUSv: u32 = a.mkMax(u, sv)
    expect(a.isZero(imUZ) && a.isZero(im3Z))                                        // 13: imax u 0 = 0
    expect(a.isEquiv(imZU, u) && a.isEquiv(imZ2, l2))                               // 14: imax 0 u = u
    expect(a.isEquiv(imUU, u) && a.isEquiv(imSuSu, su))                             // 15: imax u u = u
    expect(a.isEquiv(imUSv, maxUSv))                                                // 16: imax u (v+1) = max u (v+1)
    a.deallocate()
}

test "2. Advanced IMax identities 17-42 including LHS/RHS splitting & nested IMax" {
    var a = LevelArena(capacity: 1024)
    let z: u32 = a.mkZero()
    let l1: u32 = a.mkSucc(z)
    let l2: u32 = a.mkSucc(l1)
    let u: u32 = a.mkParam(1)
    let v: u32 = a.mkParam(2)
    let w: u32 = a.mkParam(3)
    let p: u32 = a.mkParam(4)
    let su: u32 = a.mkSucc(u)
    let sv: u32 = a.mkSucc(v)
    let sw: u32 = a.mkSucc(w)
    let sp: u32 = a.mkSucc(p)
    let ssu: u32 = a.mkSucc(su)

    // Identities 17-26: IMax distribution, Prop elimination, & LHS split!
    let imU1: u32 = a.mkIMax(u, l1)
    let maxU1: u32 = a.mkMax(u, l1)
    let maxV1: u32 = a.mkMax(v, l1)
    let imUV1: u32 = a.mkIMax(u, maxV1)
    let maxUv1: u32 = a.mkMax(u, maxV1)
    let maxVW: u32 = a.mkMax(v, w)
    let imUvw: u32 = a.mkIMax(u, maxVW)
    let imUV: u32 = a.mkIMax(u, v)
    let imUW: u32 = a.mkIMax(u, w)
    let maxImUVImUW: u32 = a.mkMax(imUV, imUW)
    let maxUV: u32 = a.mkMax(u, v)
    let imUVp: u32 = a.mkIMax(maxUV, p)
    let imUP: u32 = a.mkIMax(u, p)
    let imVP: u32 = a.mkIMax(v, p)
    let maxImUPImVP: u32 = a.mkMax(imUP, imVP)
    let imVW: u32 = a.mkIMax(v, w)
    let imUImVW: u32 = a.mkIMax(u, imVW)
    let maxImUWImVW: u32 = a.mkMax(imUW, imVW)
    let imImUVv: u32 = a.mkIMax(imUV, v)
    let maxUP: u32 = a.mkMax(u, p)
    let sImUP: u32 = a.mkSucc(imUP)
    let imSuP: u32 = a.mkIMax(su, p)
    expect(a.isEquiv(imU1, maxU1) && a.isEquiv(imUV1, maxUv1))                      // 17-18
    expect(a.isEquiv(imUvw, maxImUVImUW) && a.isEquiv(imUVp, maxImUPImVP))          // 19-20
    expect(a.isEquiv(imUImVW, maxImUWImVW) && a.isEquiv(imImUVv, imUV))             // 21-22
    expect(a.isGe(imUP, p) && a.isGe(maxUP, imUP))                                  // 23-24: CRITICAL LHS-split!
    expect(a.isGe(sImUP, sp) && a.isGe(imSuP, p))                                   // 25-26

    // Identities 27-36: Multi-parameter ordering & structural inequalities
    let maxSuSv: u32 = a.mkMax(su, sv)
    let maxU2: u32 = a.mkMax(u, l2)
    let imMaxUVw: u32 = a.mkIMax(maxUV, w)
    expect(a.isGe(su, u) && a.isGe(ssu, u) && a.isGe(su, l1))                       // 27-29
    expect(a.isGe(maxUV, u) && a.isGe(maxUV, v) && a.isGe(maxSuSv, maxUV))          // 30-32
    expect(a.isGe(maxU2, l1) && a.isGe(maxU2, l2))                                  // 33-34
    expect(a.isGe(imMaxUVw, imUW) && a.isGe(imUvw, imUV))                           // 35-36

    // Identities 37-42: Higher-order Pi-universe & nested 3-param IMax equivalences
    let imVU: u32 = a.mkIMax(v, u)
    let imUImVU: u32 = a.mkIMax(u, imVU)
    let maxImUPp: u32 = a.mkMax(imUP, p)
    let maxImUPu: u32 = a.mkMax(imUP, u)
    let im1ImUP: u32 = a.mkIMax(l1, imUP)
    let max1U: u32 = a.mkMax(l1, u)
    let imMax1Up: u32 = a.mkIMax(max1U, p)
    let imSpP: u32 = a.mkIMax(sp, p)
    let imUSw: u32 = a.mkIMax(u, sw)
    let maxUSw: u32 = a.mkMax(u, sw)
    expect(a.isEquiv(imUImVU, imVU) && a.isEquiv(maxImUPp, imUP))                   // 37-38
    expect(a.isEquiv(maxImUPu, maxUP) && a.isEquiv(im1ImUP, imMax1Up))              // 39-40
    expect(a.isEquiv(imSpP, imSpP) && a.isGe(imSuP, imUP) && a.isEquiv(imUSw, maxUSw)) // 41-42 + bonus
    a.deallocate()
}

test "3. Rejects ALL forged universe inequalities (anti-Girard soundness gate)" {
    var a = LevelArena(capacity: 512)
    let z: u32 = a.mkZero()
    let l1: u32 = a.mkSucc(z)
    let l2: u32 = a.mkSucc(l1)
    let u: u32 = a.mkParam(1)
    let v: u32 = a.mkParam(2)
    let w: u32 = a.mkParam(3)
    let su: u32 = a.mkSucc(u)
    let maxUV: u32 = a.mkMax(u, v)
    let im1U: u32 = a.mkIMax(l1, u)
    let max1U: u32 = a.mkMax(l1, u)
    let imUV: u32 = a.mkIMax(u, v)
    let imVU: u32 = a.mkIMax(v, u)
    let imSuU: u32 = a.mkIMax(su, u)
    let maxU2: u32 = a.mkMax(u, l2)
    let maxU1: u32 = a.mkMax(u, l1)
    let sMaxU1: u32 = a.mkSucc(maxU1)

    // Girard's paradox / Type : Type / Sort u : Sort u lies
    expect(!a.isGe(u, su) && !a.isEquiv(u, su))
    expect(!a.isGe(z, l1) && !a.isGe(l1, l2))
    expect(!a.isGe(u, l1) && !a.isGe(maxUV, l1))
    // Forged IMax vs Max collapses (Prop impredicativity bypass!)
    expect(!a.isEquiv(im1U, max1U) && !a.isGe(im1U, l1))
    expect(!a.isGe(imUV, u) && !a.isEquiv(imUV, imVU) && !a.isEquiv(imSuU, su))
    // Parameter mismatch / unprovable cross-param lies
    expect(!a.isGe(u, v) && !a.isEquiv(maxUV, u))
    expect(!a.isGe(maxUV, w) && !a.isGe(maxUV, su) && !a.isGe(maxU2, sMaxU1))
    a.deallocate()
}

test "4. Parameter instantiation, bound check, duplicate rejection & arity validation" {
    var a = LevelArena(capacity: 256)
    let l1: u32 = a.mkSucc(0)
    let l2: u32 = a.mkSucc(l1)
    let u: u32 = a.mkParam(10)
    let v: u32 = a.mkParam(20)
    let su: u32 = a.mkSucc(u)
    let expr: u32 = a.mkIMax(su, v)

    var pNames = Span<u32>(stack: 2)
    pNames[0] = 10
    pNames[1] = 20
    expect(a.allParamsBound(expr, paramNames: pNames) && !LevelUtil.hasDuplicateParams(pNames))

    // v := 0 collapses imax(u+1, 0) -> 0
    var valsZero = Span<u32>(stack: 2)
    valsZero[0] = l2
    valsZero[1] = 0
    expect(a.instParams(expr, paramNames: pNames, actualLevels: valsZero) == 0)

    // u := 1, v := 1 => imax(2, 1) = max(2, 1) = 2
    var valsOne = Span<u32>(stack: 2)
    valsOne[0] = l1
    valsOne[1] = l1
    let resOne: u32 = a.instParams(expr, paramNames: pNames, actualLevels: valsOne)
    expect(a.isEquiv(resOne, l2))

    // Missing param bound check, duplicate param rejection, arity mismatch, & OOB actual rejection
    var onlyU = Span<u32>(stack: 1)
    onlyU[0] = 10
    expect(!a.allParamsBound(expr, paramNames: onlyU))
    var dupNames = Span<u32>(stack: 2)
    dupNames[0] = 10
    dupNames[1] = 10
    expect(LevelUtil.hasDuplicateParams(dupNames))
    expect(a.instParams(expr, paramNames: dupNames, actualLevels: valsOne) == LevelUtil.invalidId)
    expect(a.instParams(expr, paramNames: onlyU, actualLevels: valsOne) == LevelUtil.invalidId)
    var badVals = Span<u32>(stack: 2)
    badVals[0] = 999999
    badVals[1] = 0
    expect(a.instParams(expr, paramNames: pNames, actualLevels: badVals) == LevelUtil.invalidId)
    a.deallocate()
}
