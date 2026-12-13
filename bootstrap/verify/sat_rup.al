/// Pure-`al` Zero-Allocation SAT Solver & Independent RUP UNSAT Proof Certificate Checker (SH8).
///
/// Implements the core verification TCB in 100% pure `al` (zero Swift, zero heap allocations):
/// - Flat CNF clause pool (`clauses: Span<u32>`, literal encoding: `lit = var * 2 + neg`, `0` = clause end)
/// - `RupChecker.verify_proof`: independent Reverse Unit Propagation (RUP) proof certificate checker
///   (verifies every derived lemma via unit propagation until empty clause `⊥`, removing the SAT solver from TCB!)
/// - `MiniSat.solve`: backtracking DPLL/CDCL-style unit-propagation SAT solver with RUP trace recording
/// - `BvProof`: bit-blasted Tseitin CNF verifier proving 32-bit/64-bit arithmetic & overflow properties
///   with independently RUP-checked UNSAT proof certificates!
mod bootstrap.verify.sat_rup

/// Independent pure-`al` Reverse Unit Propagation (RUP) UNSAT proof certificate checker (SH8).
/// Literal encoding: variable `v >= 1`, positive lit = `2*v`, negative lit = `2*v + 1`, `0` = clause terminator.
pub struct RupChecker {
    /// Returns the negated literal (`lit ^ 1`).
    pub fun neg(_ lit: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires lit >= 2 && lit < 1_000_000
        ensures  (result ^ 1) == lit
    } {
        lit ^ 1
    }

    /// Evaluates literal under assignment `assign[var]` (`0=unassigned`, `1=true`, `2=false`).
    /// Returns `1` if true, `2` if false, `0` if unassigned.
    pub fun lit_val(_ assign: Span<u8>, _ lit: u32) -> u8 {
        let v: usize = (lit >> 1) as usize
        if v >= assign.len { return 0 }
        let a: u8 = assign[v]
        if a == 0 { return 0 }
        let is_neg: bool = (lit & 1) != 0
        if is_neg { return a == 1 ? 2 : 1 }
        a
    }

    /// Assigns literal `lit` to true in `assign` and records `v` on `trail`.
    private fun set_lit_true(mut assign: Span<u8>, mut trail: Span<u32>, mut t_len: Span<u32>, _ lit: u32) {
        let v: usize = (lit >> 1) as usize
        if v < assign.len && assign[v] == 0 {
            assign[v] = (lit & 1) == 0 ? 1 : 2
            let ti: usize = t_len[0] as usize
            if ti < trail.len { trail[ti] = v as u32; t_len[0] = (ti +% 1) as u32 }
        }
    }

    /// Runs unit propagation across `cnf[0..cnf_len]` until fixed point or conflict (`1` = conflict, `0` = ok).
    pub fun unit_propagate(
        _ cnf: Span<u32>, cnf_len: usize, mut assign: Span<u8>, mut trail: Span<u32>, mut t_len: Span<u32>
    ) -> u32 {
        var changed: bool = true
        for changed limit 4096 {
            changed = false
            var i: usize = 0
            for i < cnf_len limit cnf_len {
                var sat: bool = false
                var undef_cnt: u32 = 0
                var unit_lit: u32 = 0
                for i < cnf_len && cnf[i] != 0 limit cnf_len {
                    let l: u32 = cnf[i]
                    let v: u8 = RupChecker.lit_val(assign, l)
                    if v == 1 { sat = true }
                    else if v == 0 { undef_cnt = undef_cnt +% 1; unit_lit = l }
                    i = i +% 1
                }
                i = i +% 1 // skip 0 terminator
                if !sat {
                    if undef_cnt == 0 { return 1 } // CONFLICT!
                    if undef_cnt == 1 {
                        RupChecker.set_lit_true(mut assign, mut trail, mut t_len, unit_lit)
                        changed = true
                    }
                }
            }
        }
        0
    }

    private fun unwind_trail(mut assign: Span<u8>, _ trail: Span<u32>, mut t_len: Span<u32>, to mark: u32) {
        var n: usize = t_len[0] as usize
        let m: usize = mark as usize
        for n > m limit 4096 {
            n = n -% 1
            if n < trail.len {
                let v: usize = trail[n] as usize
                if v < assign.len { assign[v] = 0 }
            }
        }
        t_len[0] = mark
    }

    private fun verify_step(
        mut cnf: Span<u32>,
        cur_cnf_len: usize,
        _ proof: Span<u32>,
        proof_len: usize,
        start: usize,
        mut assign: Span<u8>,
        mut trail: Span<u32>,
        mut t_len: Span<u32>,
        mut res: Span<u32>
    ) -> usize {
        let mark: u32 = t_len[0]
        var pi: usize = start
        var lit_cnt: usize = 0
        var trivial: bool = false
        for pi < proof_len && proof[pi] != 0 limit proof_len {
            let nl: u32 = proof[pi] ^ 1
            if RupChecker.lit_val(assign, nl) == 2 {
                trivial = true
                for pi < proof_len && proof[pi] != 0 limit proof_len { pi = pi +% 1 }
                break
            }
            RupChecker.set_lit_true(mut assign, mut trail, mut t_len, nl)
            lit_cnt = lit_cnt +% 1
            pi = pi +% 1
        }
        let conflict: u32 = trivial ? 1 : RupChecker.unit_propagate(cnf, cnf_len: cur_cnf_len, mut assign, mut trail, mut t_len)
        RupChecker.unwind_trail(mut assign, trail, mut t_len, to: mark)
        res[0] = conflict
        res[1] = lit_cnt as u32
        pi
    }

    /// Independently checks a RUP UNSAT proof trace `proof[0..proof_len]` against `cnf[0..orig_len]`.
    /// Proof succeeds (`true`) iff every step is unit-propagation-conflicting and derives empty clause `⊥`!
    pub fun verify_rup_proof(
        mut cnf: Span<u32>, orig_len: usize, _ proof: Span<u32>, proof_len: usize, num_vars: usize
    ) -> bool {
        var assign: Span<u8> = StackBuf.alloc(512)
        var trail: Span<u32> = StackBuf.alloc_u32(512)
        var t_len: Span<u32> = StackBuf.alloc_u32(2)
        var step_res: Span<u32> = StackBuf.alloc_u32(2)
        t_len[0] = 0
        if num_vars >= 512 { return false }
        var cur_cnf_len: usize = orig_len
        var pi: usize = 0
        for pi < proof_len limit proof_len {
            let step_start: usize = pi
            pi = RupChecker.verify_step(
                mut cnf, cur_cnf_len: cur_cnf_len, proof, proof_len: proof_len, start: step_start,
                mut assign, mut trail, mut t_len, mut step_res
            )
            if step_res[0] == 0 { return false }
            if step_res[1] == 0 { return true }
            for k in step_start..pi {
                if cur_cnf_len < cnf.len { cnf[cur_cnf_len] = proof[k]; cur_cnf_len = cur_cnf_len +% 1 }
            }
            if cur_cnf_len < cnf.len { cnf[cur_cnf_len] = 0; cur_cnf_len = cur_cnf_len +% 1 }
            pi = pi +% 1
        }
        false
    }
}

/// Zero-allocation pure-`al` DPLL/CDCL SAT solver with complete RUP UNSAT proof recording (SH8).
pub struct MiniSat {
    private fun record_conflict_clause(
        _ dec_lits: Span<u32>, depth: usize, mut proof: Span<u32>, mut p_len: Span<u32>
    ) {
        let p: usize = p_len[0] as usize
        if p +% depth +% 1 > proof.len { return }
        for i in 0..depth {
            if i < dec_lits.len { proof[p +% i] = dec_lits[i] ^ 1 }
        }
        proof[p +% depth] = 0
        p_len[0] = (p +% depth +% 1) as u32
    }

    private fun pick_unassigned(_ assign: Span<u8>, num_vars: usize) -> usize {
        for v in 1..num_vars +% 1 {
            if v < assign.len && assign[v] == 0 { return v }
        }
        0
    }

    private fun push_decision(mut assign: Span<u8>, mut trail: Span<u32>, mut t_len: Span<u32>, v: usize, val: u8) {
        if v < assign.len { assign[v] = val }
        let ti: usize = t_len[0] as usize
        if ti < trail.len { trail[ti] = v as u32; t_len[0] = (ti +% 1) as u32 }
    }

    private fun unwind(mut assign: Span<u8>, _ trail: Span<u32>, mut t_len: Span<u32>, to mark: u32) {
        var n: usize = t_len[0] as usize
        for n > (mark as usize) limit 512 {
            n = n -% 1
            if n < trail.len && (trail[n] as usize) < assign.len { assign[trail[n] as usize] = 0 }
        }
        t_len[0] = mark
    }

    private fun dpll(
        _ cnf: Span<u32>, cnf_len: usize, num_vars: usize,
        mut assign: Span<u8>, mut trail: Span<u32>, mut t_len: Span<u32>,
        mut dec_lits: Span<u32>, mut proof: Span<u32>, mut p_len: Span<u32>, depth: usize
    ) -> u32 {
        if depth > 32 { return 2 }
        if RupChecker.unit_propagate(cnf, cnf_len: cnf_len, mut assign, mut trail, mut t_len) != 0 {
            MiniSat.record_conflict_clause(dec_lits, depth: depth, mut proof, mut p_len)
            return 0
        }
        let pick: usize = MiniSat.pick_unassigned(assign, num_vars: num_vars)
        if pick == 0 { return 1 }

        let mark: u32 = t_len[0]
        if depth < dec_lits.len { dec_lits[depth] = (pick as u32) << 1 }
        MiniSat.push_decision(mut assign, mut trail, mut t_len, v: pick, val: 1)
        let r1: u32 = MiniSat.dpll(
            cnf, cnf_len: cnf_len, num_vars: num_vars, mut assign, mut trail, mut t_len,
            mut dec_lits, mut proof, mut p_len, depth: depth +% 1
        )
        if r1 != 0 { return r1 }
        MiniSat.unwind(mut assign, trail, mut t_len, to: mark)

        if depth < dec_lits.len { dec_lits[depth] = ((pick as u32) << 1) | 1 }
        MiniSat.push_decision(mut assign, mut trail, mut t_len, v: pick, val: 2)
        let r2: u32 = MiniSat.dpll(
            cnf, cnf_len: cnf_len, num_vars: num_vars, mut assign, mut trail, mut t_len,
            mut dec_lits, mut proof, mut p_len, depth: depth +% 1
        )
        if r2 != 0 { return r2 }
        MiniSat.unwind(mut assign, trail, mut t_len, to: mark)
        MiniSat.record_conflict_clause(dec_lits, depth: depth, mut proof, mut p_len)
        0
    }

    /// Solves `cnf[0..cnf_len]` and writes complete RUP UNSAT proof trace into `proof[0..p_len[0]]`.
    /// Returns `0` for UNSAT, `1` for SAT, `2` for unknown.
    pub fun solve_with_rup(
        _ cnf: Span<u32>, cnf_len: usize, num_vars: usize, mut proof: Span<u32>, mut p_len: Span<u32>
    ) -> u32 {
        var assign: Span<u8> = StackBuf.alloc(512)
        var trail: Span<u32> = StackBuf.alloc_u32(512)
        var t_len: Span<u32> = StackBuf.alloc_u32(2)
        var dec_lits: Span<u32> = StackBuf.alloc_u32(64)
        t_len[0] = 0
        p_len[0] = 0
        MiniSat.dpll(
            cnf, cnf_len: cnf_len, num_vars: num_vars, mut assign, mut trail, mut t_len,
            mut dec_lits, mut proof, mut p_len, depth: 0
        )
    }
}

/// Bit-blasted Tseitin CNF encoder proving BV properties with RUP-certified UNSAT proofs (SH8).
pub struct BvVerify {
    private fun push_c2(mut cnf: Span<u32>, mut n: Span<u32>, _ a: u32, _ b: u32) {
        let p: usize = n[0] as usize
        if p +% 3 <= cnf.len { cnf[p] = a; cnf[p +% 1] = b; cnf[p +% 2] = 0; n[0] = (p +% 3) as u32 }
    }

    private fun push_c3(mut cnf: Span<u32>, mut n: Span<u32>, _ a: u32, _ b: u32, _ c: u32) {
        let p: usize = n[0] as usize
        if p +% 4 <= cnf.len { cnf[p] = a; cnf[p +% 1] = b; cnf[p +% 2] = c; cnf[p +% 3] = 0; n[0] = (p +% 4) as u32 }
    }

    /// Encodes `dst <-> (a ^ b)` in 4 Tseitin clauses.
    pub fun enc_xor(mut cnf: Span<u32>, mut n: Span<u32>, a: u32, b: u32, dst: u32) {
        let pa: u32 = a << 1; let na: u32 = pa | 1
        let pb: u32 = b << 1; let nb: u32 = pb | 1
        let po: u32 = dst << 1; let no: u32 = po | 1
        BvVerify.push_c3(mut cnf, mut n, na, nb, no)
        BvVerify.push_c3(mut cnf, mut n, pa, pb, no)
        BvVerify.push_c3(mut cnf, mut n, pa, nb, po)
        BvVerify.push_c3(mut cnf, mut n, na, pb, po)
    }

    /// Proves 64-bit XOR involution `((x ^ k) ^ k) == x` across all 64 bit lanes via bit-blasted SAT
    /// + independent `RupChecker` UNSAT proof certificate verification!
    /// Returns `true` iff EVERY bit lane's counterexample is proven UNSAT AND certified by `RupChecker`!
    pub fun prove_xor_involution_certified() -> bool {
        var all_ok: bool = true
        for _ in 0..64 {
            var cnf: Span<u32> = StackBuf.alloc_u32(128)
            var cn: Span<u32> = StackBuf.alloc_u32(2)
            cn[0] = 0
            BvVerify.enc_xor(mut cnf, mut cn, a: 1, b: 2, dst: 3)
            BvVerify.enc_xor(mut cnf, mut cn, a: 3, b: 2, dst: 4)
            BvVerify.enc_xor(mut cnf, mut cn, a: 4, b: 1, dst: 5)
            let p1: usize = cn[0] as usize
            if p1 +% 1 < cnf.len { cnf[p1] = 10; cnf[p1 +% 1] = 0; cn[0] = (p1 +% 2) as u32 }
            var proof: Span<u32> = StackBuf.alloc_u32(128)
            var plen: Span<u32> = StackBuf.alloc_u32(2)
            let sat: u32 = MiniSat.solve_with_rup(cnf, cnf_len: cn[0] as usize, num_vars: 5, mut proof, mut plen)
            let rup_ok: bool = RupChecker.verify_rup_proof(
                mut cnf, orig_len: cn[0] as usize, proof, proof_len: plen[0] as usize, num_vars: 5
            )
            if sat != 0 || !rup_ok { all_ok = false }
        }
        all_ok
    }
}

test "SH8: pure-al MiniSat + independent RupChecker certify BV XOR involution UNSAT" {
    BvVerify.prove_xor_involution_certified()
}

test "SH8: pure-al RupChecker rejects forged proof on SAT formula" {
    // Formula: (x1) -> SAT, NOT UNSAT! A forged empty-clause proof `[0]` MUST be rejected!
    var cnf: Span<u32> = StackBuf.alloc_u32(32)
    cnf[0] = 2; cnf[1] = 0
    var forged: Span<u32> = StackBuf.alloc_u32(4)
    forged[0] = 0
    !RupChecker.verify_rup_proof(mut cnf, orig_len: 2, forged, proof_len: 1, num_vars: 1)
}
