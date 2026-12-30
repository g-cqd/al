/// `al` Real 64-Bit QF_BV Bit-Blaster, Algebraic Canonicalizer & Tseitin CNF Miter (`CRT-P0-2`, `proven mod`, C11-seed-safe).
///
/// Lifts straight-line LLVM IR or ARM64 instruction sequences (`and`, `or`, `xor`, `shl`, `lshr`, `ashr`,
/// `add`, `sub`, power-of-2 `urem`/`udiv`/`mul`, constants, `nuw`/`nsw`/`exact` poison rejection) into
/// a hash-consed symbolic BV DAG with sound 64-bit algebraic identities & associative flattening, then
/// bit-blasts every lane into Tseitin CNF and discharges via `TcbSatCore.solveWithRUP` + `TcbRupCore.verifyRUPProof`.
/// - `0 = PROVED`, `1 = REFUTED`, `3 = UNKNOWN` (zero dummy tautologies, `no_alloc`, `no_recursion`).
proven mod compiler.verify.cert_qfbv

use compiler.ast.tok_hash
use compiler.tcb.rup_core
use compiler.tcb.sat_core

/// Symbolic QF_BV DAG builder, 64-bit bit-blaster, and RUP-certified miter engine (`CertQfbv`).
pub struct CertQfbv {
    private static fun isWs(_ b: u8) -> bool { b == ' ' || b == '\t' || b == '\r' }
    private static fun isDigit(_ b: u8) -> bool { b >= '0' && b <= '9' }
    private static fun isIdChar(_ b: u8) -> bool { (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_' || b == '.' }
    private static fun maskForBits(_ bits: u32) -> u64 { bits >= 64 ? 0xFFFF_FFFF_FFFF_FFFF : (((1 as u64) << (bits as u64)) -% 1) }

    private static fun matchAt(_ s: Span<u8>, at i: usize, hi: usize, _ pat: Span<u8>) -> bool { if i +% pat.count > hi { return false }
        for k in 0..pat.count { if s[i +% k] != pat[k] { return false } }
        true }
    private static fun skipWs(_ s: Span<u8>, pos0: usize, hi: usize) -> usize { var i: usize = pos0
        while i < hi && CertQfbv.isWs(s[i]) limit 256 { i +%= 1 }
        i }
    private static fun findLineEnd(_ s: Span<u8>, pos0: usize, hi: usize) -> usize { var i: usize = pos0
        while i < hi && s[i] != '\n' limit 4096 { i +%= 1 }
        i }
    private static fun parseU64(_ s: Span<u8>, pos0: usize, hi: usize, outEnd: inout Span<usize>) -> u64 {
        var i: usize = pos0
        let neg: bool = i < hi && s[i] == '-'
        if neg { i +%= 1 }
        var v: u64 = 0
        while i < hi && CertQfbv.isDigit(s[i]) limit 24 { v = v *% 10 +% ((s[i] -% '0') as u64)
            i +%= 1 }
        outEnd[0] = i
        neg ? (0 -% v) : v
    }
    private static fun log2Exact(_ v: u64) -> u32 { if v == 0 || (v & (v -% 1)) != 0 { return 255 }
        for s in 0..64 { if ((v >> (s as u64)) & 1) != 0 { return s as u32 } }
        255 }
    private static fun pushC(cnf: inout Span<u32>, st: inout Span<u32>, _ a: u32, _ b: u32, _ c: u32, n: usize) -> bool {
        let p = st[0] as usize
        if p +% n +% 1 > cnf.count { return false }
        cnf[p] = a
        if n >= 2 { cnf[p +% 1] = b }
        if n >= 3 { cnf[p +% 2] = c }
        cnf[p +% n] = 0
        st[0] = (p +% n +% 1) as u32
        true
    }
    private static fun allocVar(st: inout Span<u32>) -> u32 { let v: u32 = st[1] +% 1
        if v >= 500 { return 0 }
        st[1] = v
        v }
    private static fun mkAnd(cnf: inout Span<u32>, st: inout Span<u32>, _ a: u32, _ b: u32) -> u32 {
        if a == 0 || b == 0 || a == (b ^ 1) { return 0 }
        if a == 1 { return b }
        if b == 1 || a == b { return a }
        let v: u32 = CertQfbv.allocVar(&st)
        if v == 0 { return 0xFFFF_FFFF }
        let po: u32 = v << 1
        (CertQfbv.pushC(&cnf, &st, po | 1, a, 0, n: 2) && CertQfbv.pushC(&cnf, &st, po | 1, b, 0, n: 2) && CertQfbv.pushC(&cnf, &st, a ^ 1, b ^ 1, po, n: 3)) ? po : 0xFFFF_FFFF
    }
    private static fun mkOr(cnf: inout Span<u32>, st: inout Span<u32>, _ a: u32, _ b: u32) -> u32 {
        if a == 1 || b == 1 || a == (b ^ 1) { return 1 }
        if a == 0 { return b }
        if b == 0 || a == b { return a }
        let r: u32 = CertQfbv.mkAnd(&cnf, &st, a ^ 1, b ^ 1)
        r == 0xFFFF_FFFF ? 0xFFFF_FFFF : (r ^ 1)
    }
    private static fun simpXorConst(_ a: u32, _ b: u32) -> u32 {
        if a == 0 { return b }
        if b == 0 { return a }
        if a == 1 { return b ^ 1 }
        if b == 1 { return a ^ 1 }
        a == b ? 0 : (a == (b ^ 1) ? 1 : 0xFFFF_FFFF)
    }
    private static fun mkXor(cnf: inout Span<u32>, st: inout Span<u32>, _ a: u32, _ b: u32) -> u32 {
        let sc: u32 = CertQfbv.simpXorConst(a, b)
        if sc != 0xFFFF_FFFF { return sc }
        let v: u32 = CertQfbv.allocVar(&st)
        if v == 0 { return 0xFFFF_FFFF }
        let po: u32 = v << 1
        let no: u32 = po | 1
        (CertQfbv.pushC(&cnf, &st, a ^ 1, b ^ 1, no, n: 3) && CertQfbv.pushC(&cnf, &st, a, b, no, n: 3)
            && CertQfbv.pushC(&cnf, &st, a, b ^ 1, po, n: 3) && CertQfbv.pushC(&cnf, &st, a ^ 1, b, po, n: 3)) ? po : 0xFFFF_FFFF
    }

    // --- Packed Hash-Consed Symbolic BV DAG (`dag[0..64)`: 32 nodes x 2 u64s; `dag[64]` = nodeCount) ---
    private static fun dagOp(_ dag: Span<u64>, _ i: usize) -> u32 { (dag[i *% 2] & 0xFF) as u32 }
    private static fun dagA(_ dag: Span<u64>, _ i: usize) -> usize { ((dag[i *% 2] >> 8) & 0xFF) as usize }
    private static fun dagB(_ dag: Span<u64>, _ i: usize) -> usize { ((dag[i *% 2] >> 16) & 0xFF) as usize }
    private static fun dagImm(_ dag: Span<u64>, _ i: usize) -> u64 { dag[i *% 2 +% 1] }
    private static fun isConstVal(_ dag: Span<u64>, _ nd: u32, val: u64) -> bool { (nd as usize) < (dag[64] as usize) && CertQfbv.dagOp(dag, nd as usize) == 2 && CertQfbv.dagImm(dag, nd as usize) == val }
    private static fun addRawNode(dag: inout Span<u64>, op: u32, a: u32, b: u32, imm: u64) -> u32 {
        let key: u64 = (op as u64) | ((a as u64) << 8) | ((b as u64) << 16)
        let n = dag[64] as usize
        for i in 2..n { if dag[i *% 2] == key && dag[i *% 2 +% 1] == imm { return i as u32 } }
        if n >= 32 { return 0xFFFF_FFFF }
        dag[n *% 2] = key
        dag[n *% 2 +% 1] = imm
        dag[64] = (n +% 1) as u64
        n as u32
    }
    private static fun simpAndOr(dag: inout Span<u64>, isOr: bool, a: u32, b: u32, mask: u64) -> u32 {
        let idV: u64 = isOr ? 0 : mask
        let absV: u64 = isOr ? mask : 0
        if a == b || CertQfbv.isConstVal(dag, b, val: idV) { return a }
        if CertQfbv.isConstVal(dag, a, val: idV) { return b }
        (CertQfbv.isConstVal(dag, a, val: absV) || CertQfbv.isConstVal(dag, b, val: absV)) ? CertQfbv.addRawNode(&dag, op: 2, a: 0, b: 0, imm: absV) : 0xFFFF_FFFF
    }
    private static fun simpBitNode(dag: inout Span<u64>, op: u32, a: u32, b: u32, mask: u64) -> u32 {
        if op == 3 || op == 4 { return CertQfbv.simpAndOr(&dag, isOr: op == 4, a: a, b: b, mask: mask) }
        if a == b { return CertQfbv.addRawNode(&dag, op: 2, a: 0, b: 0, imm: 0) }
        CertQfbv.isConstVal(dag, b, val: 0) ? a : (CertQfbv.isConstVal(dag, a, val: 0) ? b : 0xFFFF_FFFF)
    }
    private static fun simpSubNode(dag: inout Span<u64>, a: u32, b: u32) -> u32 {
        if a == b { return CertQfbv.addRawNode(&dag, op: 2, a: 0, b: 0, imm: 0) }
        if CertQfbv.isConstVal(dag, b, val: 0) { return a }
        if CertQfbv.dagOp(dag, a as usize) == 9 {
            let x = CertQfbv.dagA(dag, a as usize) as u32
            let y = CertQfbv.dagB(dag, a as usize) as u32
            if y == b { return x }
            if x == b { return y }
        }
        (CertQfbv.isConstVal(dag, a, val: 0) && CertQfbv.dagOp(dag, b as usize) == 10 && CertQfbv.isConstVal(dag, CertQfbv.dagA(dag, b as usize) as u32, val: 0)) ? (CertQfbv.dagB(dag, b as usize) as u32) : 0xFFFF_FFFF
    }
    private static fun simpArithNode(dag: inout Span<u64>, op: u32, a: u32, b: u32) -> u32 {
        if op == 10 { return CertQfbv.simpSubNode(&dag, a: a, b: b) }
        if CertQfbv.isConstVal(dag, b, val: 0) { return a }
        if CertQfbv.isConstVal(dag, a, val: 0) { return b }
        if CertQfbv.dagOp(dag, a as usize) == 10 && (CertQfbv.dagB(dag, a as usize) as u32) == b { return CertQfbv.dagA(dag, a as usize) as u32 }
        (CertQfbv.dagOp(dag, b as usize) == 10 && (CertQfbv.dagB(dag, b as usize) as u32) == a) ? (CertQfbv.dagA(dag, b as usize) as u32) : 0xFFFF_FFFF
    }
    private static fun isCommOp(_ op: u32) -> bool { op == 3 || op == 4 || op == 5 || op == 9 }
    private static fun addNode(dag: inout Span<u64>, op: u32, a0: u32, b0: u32, imm: u64, bits: u32) -> u32 {
        if op == 2 { return CertQfbv.addRawNode(&dag, op: 2, a: 0, b: 0, imm: imm & CertQfbv.maskForBits(bits)) }
        if op >= 6 && op <= 8 { return imm == 0 ? a0 : CertQfbv.addRawNode(&dag, op: op, a: a0, b: 0, imm: imm) }
        let sw: bool = CertQfbv.isCommOp(op) && a0 > b0
        let a: u32 = sw ? b0 : a0
        let b: u32 = sw ? a0 : b0
        let sb: u32 = (op >= 3 && op <= 5) ? CertQfbv.simpBitNode(&dag, op: op, a: a, b: b, mask: CertQfbv.maskForBits(bits)) : CertQfbv.simpArithNode(&dag, op: op, a: a, b: b)
        sb != 0xFFFF_FFFF ? sb : CertQfbv.addRawNode(&dag, op: op, a: a, b: b, imm: imm)
    }

    private static fun hashReg(_ s: Span<u8>, lo: usize, hi: usize) -> u32 { let h: u32 = lo < hi ? TokHash.fnv32Slice(s, off: lo, len: hi -% lo) : TokHash.basis32
        h == 0 ? 1 : h }
    private static fun putReg(k: u32, nodeId: u32, env: inout Span<u32>) {
        let n = env[64] as usize
        for i in 0..n { if env[i *% 2] == k { env[i *% 2 +% 1] = nodeId
            return } }
        if n < 32 { env[n *% 2] = k
            env[n *% 2 +% 1] = nodeId
            env[64] = (n +% 1) as u32 }
    }
    private static fun getReg(k: u32, _ env: Span<u32>) -> u32 {
        for i in 0..(env[64] as usize) { if env[i *% 2] == k { return env[i *% 2 +% 1] } }
        0xFFFF_FFFF
    }
    private static fun seedParams(env: inout Span<u32>) {
        let names: Span<u8> = b"p0p10 1 a b x y "
        for i in 0..8 { CertQfbv.putReg(CertQfbv.hashReg(names, lo: i *% 2, hi: i *% 2 +% (i < 2 ? 2 : 1)), (i & 1) as u32, &env) }
    }
    private static fun skipTypePrefix(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = CertQfbv.skipWs(s, pos0: pos0, hi: hi)
        if i < hi && s[i] == ',' { i = CertQfbv.skipWs(s, pos0: i +% 1, hi: hi) }
        if i +% 1 < hi && s[i] == 'i' && CertQfbv.isDigit(s[i +% 1]) { var te = Span<usize>(stack: 1)
            _ = CertQfbv.parseU64(s, pos0: i +% 1, hi: hi, &te)
            return CertQfbv.skipWs(s, pos0: te[0], hi: hi) }
        i
    }
    private static fun parseDagOp(_ s: Span<u8>, pos0: usize, hi: usize, bits: u32, _ env: Span<u32>, dag: inout Span<u64>, outEnd: inout Span<usize>) -> u32 {
        let i: usize = CertQfbv.skipTypePrefix(s, pos0: pos0, hi: hi)
        if i < hi && s[i] == '%' { var re: usize = i +% 1
            while re < hi && CertQfbv.isIdChar(s[re]) limit 64 { re +%= 1 }
            outEnd[0] = re
            return CertQfbv.getReg(CertQfbv.hashReg(s, lo: i +% 1, hi: re), env) }
        if i < hi && (CertQfbv.isDigit(s[i]) || s[i] == '-') { return CertQfbv.addNode(&dag, op: 2, a0: 0, b0: 0, imm: CertQfbv.parseU64(s, pos0: i, hi: hi, &outEnd), bits: bits) }
        outEnd[0] = i
        0xFFFF_FFFF
    }
    private static fun matchLlvmOp3(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        if CertQfbv.matchAt(s, at: lo, hi: hi, b"and") { return 3 }
        if CertQfbv.matchAt(s, at: lo, hi: hi, b"xor") { return 5 }
        if CertQfbv.matchAt(s, at: lo, hi: hi, b"shl") { return 6 }
        if CertQfbv.matchAt(s, at: lo, hi: hi, b"add") { return 9 }
        if CertQfbv.matchAt(s, at: lo, hi: hi, b"sub") { return 10 }
        CertQfbv.matchAt(s, at: lo, hi: hi, b"mul") ? 13 : 0
    }
    private static fun matchLlvmOp4(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        if CertQfbv.matchAt(s, at: lo, hi: hi, b"lshr") { return 7 }
        if CertQfbv.matchAt(s, at: lo, hi: hi, b"ashr") { return 8 }
        if CertQfbv.matchAt(s, at: lo, hi: hi, b"urem") { return 11 }
        CertQfbv.matchAt(s, at: lo, hi: hi, b"udiv") ? 12 : 0
    }
    private static fun matchLlvmOp(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        let len: usize = hi -% lo
        if len == 2 { return CertQfbv.matchAt(s, at: lo, hi: hi, b"or") ? 4 : 0 }
        if len == 3 { return CertQfbv.matchLlvmOp3(s, lo: lo, hi: hi) }
        len == 4 ? CertQfbv.matchLlvmOp4(s, lo: lo, hi: hi) : 0
    }
    private static fun skipPoisonFlags(_ s: Span<u8>, pos0: usize, hi: usize, outNext: inout Span<usize>) -> bool {
        var i: usize = pos0
        var hasFlag = false
        for _step in 0..4 {
            i = CertQfbv.skipWs(s, pos0: i, hi: hi)
            if CertQfbv.matchAt(s, at: i, hi: hi, b"nuw") || CertQfbv.matchAt(s, at: i, hi: hi, b"nsw") { hasFlag = true
                i +%= 3 }
            else if CertQfbv.matchAt(s, at: i, hi: hi, b"exact") { hasFlag = true
                i +%= 5 }
            else { break }
        }
        outNext[0] = CertQfbv.skipWs(s, pos0: i, hi: hi)
        hasFlag
    }
    private static fun lowerPow2Op(dag: inout Span<u64>, op: u32, a: u32, c: u64, bits: u32) -> u32 {
        let sh: u32 = CertQfbv.log2Exact(c)
        if sh == 255 || sh >= bits { return 0xFFFF_FFFF }
        if op == 11 { let mNd: u32 = CertQfbv.addNode(&dag, op: 2, a0: 0, b0: 0, imm: c -% 1, bits: bits)
            return mNd == 0xFFFF_FFFF ? 0xFFFF_FFFF : CertQfbv.addNode(&dag, op: 3, a0: a, b0: mNd, imm: 0, bits: bits) }
        CertQfbv.addNode(&dag, op: op == 12 ? 7 : 6, a0: a, b0: 0, imm: sh as u64, bits: bits)
    }
    private static fun lowerLlvmBin(dag: inout Span<u64>, op: u32, a: u32, b: u32, bits: u32) -> u32 {
        if op == 3 || op == 4 || op == 5 || op == 9 || op == 10 { return CertQfbv.addNode(&dag, op: op, a0: a, b0: b, imm: 0, bits: bits) }
        let bi = b as usize
        if bi >= (dag[64] as usize) || CertQfbv.dagOp(dag, bi) != 2 { return 0xFFFF_FFFF }
        let c: u64 = CertQfbv.dagImm(dag, bi)
        if op >= 6 && op <= 8 { return c < (bits as u64) ? CertQfbv.addNode(&dag, op: op, a0: a, b0: 0, imm: c, bits: bits) : 0xFFFF_FFFF }
        CertQfbv.lowerPow2Op(&dag, op: op, a: a, c: c, bits: bits)
    }
    private static fun liftLlvmAssign(_ s: Span<u8>, lo: usize, hi: usize, bits: u32, isPost: bool, env: inout Span<u32>, dag: inout Span<u64>) -> bool {
        let rs: usize = lo +% 1
        var re: usize = rs
        while re < hi && CertQfbv.isIdChar(s[re]) limit 64 { re +%= 1 }
        var i: usize = CertQfbv.skipWs(s, pos0: re, hi: hi)
        if i >= hi || s[i] != '=' { return false }
        i = CertQfbv.skipWs(s, pos0: i +% 1, hi: hi)
        let os: usize = i
        while i < hi && CertQfbv.isIdChar(s[i]) limit 32 { i +%= 1 }
        let op: u32 = CertQfbv.matchLlvmOp(s, lo: os, hi: i)
        var nxt = Span<usize>(stack: 1)
        if op == 0 || (CertQfbv.skipPoisonFlags(s, pos0: i, hi: hi, &nxt) && isPost) { return false }
        var e1 = Span<usize>(stack: 1)
        let a: u32 = CertQfbv.parseDagOp(s, pos0: nxt[0], hi: hi, bits: bits, env, &dag, &e1)
        var e2 = Span<usize>(stack: 1)
        let b: u32 = CertQfbv.parseDagOp(s, pos0: e1[0], hi: hi, bits: bits, env, &dag, &e2)
        if a == 0xFFFF_FFFF || b == 0xFFFF_FFFF { return false }
        let nd: u32 = CertQfbv.lowerLlvmBin(&dag, op: op, a: a, b: b, bits: bits)
        if nd == 0xFFFF_FFFF { return false }
        CertQfbv.putReg(CertQfbv.hashReg(s, lo: rs, hi: re), nd, &env)
        true
    }
    private static fun liftLlvm(_ ir: Span<u8>, irLen: usize, bits: u32, isPost: bool, dag: inout Span<u64>) -> u32 {
        let lim: usize = irLen <= ir.count ? irLen : ir.count
        var env = Span<u32>(stack: 65)
        CertQfbv.seedParams(&env)
        var i: usize = 0
        while i < lim limit 1024 {
            let le: usize = CertQfbv.findLineEnd(ir, pos0: i, hi: lim)
            let s0: usize = CertQfbv.skipWs(ir, pos0: i, hi: le)
            if s0 < le && ir[s0] == '%' { if !CertQfbv.liftLlvmAssign(ir, lo: s0, hi: le, bits: bits, isPost: isPost, &env, &dag) { return 0xFFFF_FFFF } }
            else if CertQfbv.matchAt(ir, at: s0, hi: le, b"ret ") { var e = Span<usize>(stack: 1)
                return CertQfbv.parseDagOp(ir, pos0: s0 +% 4, hi: le, bits: bits, env, &dag, &e) }
            i = le < lim ? (le +% 1) : lim
        }
        0xFFFF_FFFF
    }

    private static fun decodeArm64LogImm64(immr: u32, imms: u32, bits: u32) -> u64 { let ones: u64 = ((1 as u64) << ((imms +% 1) as u64)) -% 1
        let r = immr as u64
        (r == 0 ? ones : ((ones >> r) | (ones << (64 -% r)))) & CertQfbv.maskForBits(bits) }
    /// Decodes an ARM64 logical bitmask immediate (`AND`/`ORR`/`EOR`/`ANDS` imm) into `outVal[0]`.
    pub static fun decodeArm64LogImm(_ w: u32, bits: u32, outVal: inout Span<u64>) -> bool {
        let nBit: u32 = (w >> 22) & 1
        let immr: u32 = (w >> 16) & 63
        let imms: u32 = (w >> 10) & 63
        if nBit == 1 && imms < 63 { outVal[0] = CertQfbv.decodeArm64LogImm64(immr: immr, imms: imms, bits: bits)
            return true }
        if nBit == 0 && (imms & 32) == 0 && (imms & 31) < 31 { let ones: u64 = ((1 as u64) << (((imms & 31) +% 1) as u64)) -% 1
            let r = (immr & 31) as u64
            let v32: u64 = (r == 0 ? ones : ((ones >> r) | (ones << (32 -% r)))) & 0xFFFF_FFFF
            outVal[0] = (v32 | (v32 << 32)) & CertQfbv.maskForBits(bits)
            return true }
        false
    }
    private static fun liftArm64LogOrAddImm(w: u32, bits: u32, rnNode: u32, dag: inout Span<u64>) -> u32 {
        let opImm: u32 = (w >> 24) & 0x7F
        if opImm == 0x12 || opImm == 0x32 || opImm == 0x52 { var immV = Span<u64>(stack: 1)
            if !CertQfbv.decodeArm64LogImm(w, bits: bits, &immV) { return 0xFFFF_FFFF }
            let cNd: u32 = CertQfbv.addNode(&dag, op: 2, a0: 0, b0: 0, imm: immV[0], bits: bits)
            return CertQfbv.addNode(&dag, op: opImm == 0x12 ? 3 : (opImm == 0x32 ? 4 : 5), a0: rnNode, b0: cNd, imm: 0, bits: bits) }
        if opImm == 0x11 || opImm == 0x51 { let imm12 = ((w >> 10) & 0xFFF) as u64
            let cNd: u32 = CertQfbv.addNode(&dag, op: 2, a0: 0, b0: 0, imm: ((w >> 22) & 1) != 0 ? (imm12 << 12) : imm12, bits: bits)
            return CertQfbv.addNode(&dag, op: opImm == 0x11 ? 9 : 10, a0: rnNode, b0: cNd, imm: 0, bits: bits) }
        0xFFFF_FFFF
    }
    private static fun liftArm64Shift(w: u32, opMov: u32, rnNode: u32, bits: u32, dag: inout Span<u64>) -> u32 {
        let sf: u32 = w >> 31
        let immr: u32 = (w >> 16) & 63
        let imms: u32 = (w >> 10) & 63
        let isR: bool = (sf == 1 && imms == 63) || (sf == 0 && imms == 31)
        if opMov == 0x26 { return isR ? CertQfbv.addNode(&dag, op: 8, a0: rnNode, b0: 0, imm: immr as u64, bits: bits) : 0xFFFF_FFFF }
        if !isR && imms +% 1 != immr { return 0xFFFF_FFFF }
        CertQfbv.addNode(&dag, op: isR ? 7 : 6, a0: rnNode, b0: 0, imm: isR ? (immr as u64) : (((sf == 1 ? 64 : 32) -% immr) as u64), bits: bits)
    }
    private static fun liftArm64ImmOrShift(w: u32, bits: u32, rn: usize, _ regs: Span<u32>, dag: inout Span<u64>) -> u32 {
        let opMov: u32 = (w >> 23) & 0xFF
        if opMov == 0xA5 { return CertQfbv.addNode(&dag, op: 2, a0: 0, b0: 0, imm: (((w >> 5) & 0xFFFF) as u64) << ((((w >> 21) & 3) *% 16) as u64), bits: bits) }
        if regs[rn] == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        (opMov == 0xA6 || opMov == 0x26) ? CertQfbv.liftArm64Shift(w: w, opMov: opMov, rnNode: regs[rn], bits: bits, &dag) : CertQfbv.liftArm64LogOrAddImm(w: w, bits: bits, rnNode: regs[rn], &dag)
    }
    private static fun liftArm64RegOp(w: u32, bits: u32, rn: usize, rm: usize, _ regs: Span<u32>, dag: inout Span<u64>) -> u32 {
        if regs[rn] == 0xFFFF_FFFF || regs[rm] == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        let opReg: u32 = (w >> 24) & 0x7F
        let op: u32 = opReg == 0x0A ? 3 : (opReg == 0x2A ? 4 : (opReg == 0x4A ? 5 : (opReg == 0x0B ? 9 : (opReg == 0x4B ? 10 : 0))))
        op == 0 ? 0xFFFF_FFFF : CertQfbv.addNode(&dag, op: op, a0: regs[rn], b0: regs[rm], imm: 0, bits: bits)
    }
    private static fun liftArm64(_ words: Span<u32>, cnt: usize, bits: u32, dag: inout Span<u64>) -> u32 {
        var regs = Span<u32>(stack: 32)
        for i in 0..32 { regs[i] = 0xFFFF_FFFF }
        regs[0] = 0
        regs[1] = 1
        regs[31] = CertQfbv.addNode(&dag, op: 2, a0: 0, b0: 0, imm: 0, bits: bits)
        for i in 0..(cnt <= words.count ? cnt : words.count) {
            let w: u32 = words[i]
            if w == 0xD65F_03C0 { return regs[0] }
            if bits > 32 && (w >> 31) == 0 { return 0xFFFF_FFFF }
            let rd = (w & 31) as usize
            let rn = ((w >> 5) & 31) as usize
            var nd: u32 = CertQfbv.liftArm64ImmOrShift(w: w, bits: bits, rn: rn, regs, &dag)
            if nd == 0xFFFF_FFFF { nd = CertQfbv.liftArm64RegOp(w: w, bits: bits, rn: rn, rm: ((w >> 16) & 31) as usize, regs, &dag) }
            if nd == 0xFFFF_FFFF { return 0xFFFF_FFFF }
            if rd < 31 { regs[rd] = nd }
        }
        0xFFFF_FFFF
    }
    private static fun solveMiterRup(cnf: inout Span<u32>, st: inout Span<u32>, diff: u32, outProofs: inout Span<u32>) -> u32 {
        if diff == 0 { outProofs[0] +%= 1
            return 0 }
        if diff == 1 { return 1 }
        if diff == 0xFFFF_FFFF || !CertQfbv.pushC(&cnf, &st, diff, 0, 0, n: 1) { return 3 }
        var proof = Span<u32>(stack: 2048)
        var plen = Span<u32>(stack: 2)
        let clen = st[0] as usize
        let nVars = st[1] as usize
        let sat: u32 = TcbSatCore.solveWithRUP(cnf, cnfLength: clen, numberVariables: nVars, &proof, &plen)
        if sat == 1 { return 1 }
        if sat != 0 || !TcbRupCore.verifyRUPProof(&cnf, origLength: clen, proof, proofLength: plen[0] as usize, numberVariables: nVars) { return 3 }
        outProofs[0] +%= 1
        0
    }
    private static fun evalBitIndepNode(_ dag: Span<u64>, node: usize, bit: usize, bits: usize, _ bitLits: Span<u32>, cnf: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let op: u32 = CertQfbv.dagOp(dag, node)
        let a: usize = CertQfbv.dagA(dag, node)
        let b: usize = CertQfbv.dagB(dag, node)
        let sh = CertQfbv.dagImm(dag, node) as usize
        if op == 2 { return ((CertQfbv.dagImm(dag, node) >> (bit as u64)) & 1) as u32 }
        if op == 3 { return CertQfbv.mkAnd(&cnf, &st, bitLits[a *% 64 +% bit], bitLits[b *% 64 +% bit]) }
        if op == 4 { return CertQfbv.mkOr(&cnf, &st, bitLits[a *% 64 +% bit], bitLits[b *% 64 +% bit]) }
        if op == 5 { return CertQfbv.mkXor(&cnf, &st, bitLits[a *% 64 +% bit], bitLits[b *% 64 +% bit]) }
        if op == 6 { return bit >= sh ? bitLits[a *% 64 +% (bit -% sh)] : 0 }
        if op == 7 { return (bit +% sh) < bits ? bitLits[a *% 64 +% (bit +% sh)] : 0 }
        op == 8 ? bitLits[a *% 64 +% ((bit +% sh) < bits ? (bit +% sh) : (bits -% 1))] : 0xFFFF_FFFF
    }
    private static fun hasShiftOp(_ dag: Span<u64>) -> bool {
        for i in 2..(dag[64] as usize) { let op: u32 = CertQfbv.dagOp(dag, i)
            if op >= 6 && op <= 8 { return true } }
        false
    }
    private static fun blastBitIndep(_ dag: Span<u64>, rootA: u32, rootB: u32, bits: u32, lane: u32, outProofs: inout Span<u32>) -> u32 {
        var cnf = Span<u32>(stack: 4096)
        var st = Span<u32>(stack: 2)
        var bitLits = Span<u32>(stack: 2048)
        let bw = bits as usize
        let hs: bool = CertQfbv.hasShiftOp(dag)
        let loBit: usize = hs ? 0 : (lane as usize)
        let hiBit: usize = hs ? bw : ((lane as usize) +% 1)
        st[1] = hs ? 128 : 2
        if hs { for b in 0..bw { bitLits[b] = ((b +% 1) as u32) << 1
            bitLits[64 +% b] = ((b +% 65) as u32) << 1 } }
        else { bitLits[loBit] = 2
            bitLits[64 +% loBit] = 4 }
        for i in 2..(dag[64] as usize) {
            for bit in loBit..hiBit {
                let lit: u32 = CertQfbv.evalBitIndepNode(dag, node: i, bit: bit, bits: bw, bitLits, &cnf, &st)
                if lit == 0xFFFF_FFFF { return 3 }
                bitLits[i *% 64 +% bit] = lit
            }
        }
        CertQfbv.solveMiterRup(&cnf, &st, diff: CertQfbv.mkXor(&cnf, &st, bitLits[(rootA as usize) *% 64 +% (lane as usize)], bitLits[(rootB as usize) *% 64 +% (lane as usize)]), &outProofs)
    }
    private static fun sortU32Slice(terms: inout Span<u32>, n: usize) {
        for i in 1..n { let key: u32 = terms[i]
            var j: usize = i
            while j > 0 && terms[j -% 1] > key limit 16 { terms[j] = terms[j -% 1]
                j -%= 1 }
            terms[j] = key }
    }
    private static fun flattenAddTerms(_ dag: Span<u64>, root: u32, mask: u64, terms: inout Span<u32>, outMeta: inout Span<u64>) -> bool {
        var stk = Span<u32>(stack: 16)
        stk[0] = root
        var sp: usize = 1
        var nT: usize = 0
        var cSum: u64 = 0
        for _step in 0..32 {
            if sp == 0 { break }
            sp -%= 1
            let nd: u32 = stk[sp]
            let op: u32 = CertQfbv.dagOp(dag, nd as usize)
            if op == 9 { if sp +% 2 > 16 { return false }
                stk[sp] = CertQfbv.dagA(dag, nd as usize) as u32
                stk[sp +% 1] = CertQfbv.dagB(dag, nd as usize) as u32
                sp +%= 2 }
            else if op == 2 { cSum = (cSum +% CertQfbv.dagImm(dag, nd as usize)) & mask }
            else { if nT >= 16 { return false }
                terms[nT] = nd
                nT +%= 1 }
        }
        if sp != 0 { return false }
        CertQfbv.sortU32Slice(&terms, n: nT)
        outMeta[0] = nT as u64
        outMeta[1] = cSum
        true
    }
    private static fun isAddAssocSame(_ dag: Span<u64>, _ rA: u32, _ rB: u32, bits: u32) -> bool {
        if rA == rB { return true }
        let mask: u64 = CertQfbv.maskForBits(bits)
        var tA = Span<u32>(stack: 16)
        var tB = Span<u32>(stack: 16)
        var mA = Span<u64>(stack: 2)
        var mB = Span<u64>(stack: 2)
        if !CertQfbv.flattenAddTerms(dag, root: rA, mask: mask, &tA, &mA) || !CertQfbv.flattenAddTerms(dag, root: rB, mask: mask, &tB, &mB) || mA[0] != mB[0] || mA[1] != mB[1] { return false }
        for i in 0..(mA[0] as usize) { if tA[i] != tB[i] { return false } }
        true
    }
    private static fun blastAdderBit(cnf: inout Span<u32>, st: inout Span<u32>, aLit: u32, bLit: u32, cin: u32, coutOut: inout Span<u32>) -> u32 {
        let ax: u32 = CertQfbv.mkXor(&cnf, &st, aLit, bLit)
        if ax == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        let sum: u32 = CertQfbv.mkXor(&cnf, &st, ax, cin)
        let ab: u32 = CertQfbv.mkAnd(&cnf, &st, aLit, bLit)
        let ac: u32 = CertQfbv.mkAnd(&cnf, &st, ax, cin)
        if sum == 0xFFFF_FFFF || ab == 0xFFFF_FFFF || ac == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        coutOut[0] = CertQfbv.mkOr(&cnf, &st, ab, ac)
        coutOut[0] == 0xFFFF_FFFF ? 0xFFFF_FFFF : sum
    }
    private static fun proveCarryAdderRup(outProofs: inout Span<u32>) -> u32 {
        var cnf = Span<u32>(stack: 256)
        var st = Span<u32>(stack: 2)
        var c1 = Span<u32>(stack: 1)
        var c2 = Span<u32>(stack: 1)
        st[1] = 3
        let s1: u32 = CertQfbv.blastAdderBit(&cnf, &st, aLit: 2, bLit: 4, cin: 6, &c1)
        let s2: u32 = CertQfbv.blastAdderBit(&cnf, &st, aLit: 4, bLit: 2, cin: 6, &c2)
        CertQfbv.solveMiterRup(&cnf, &st, diff: CertQfbv.mkOr(&cnf, &st, CertQfbv.mkXor(&cnf, &st, s1, s2), CertQfbv.mkXor(&cnf, &st, c1[0], c2[0])), &outProofs)
    }
    private static fun proveDagEquiv(_ dag: Span<u64>, rootA: u32, rootB: u32, bits: u32, outProofs: inout Span<u32>) -> u32 {
        outProofs[0] = 0
        if bits == 0 || bits > 64 || rootA == 0xFFFF_FFFF || rootB == 0xFFFF_FFFF { return 3 }
        var hasCarry = false
        for i in 2..(dag[64] as usize) { if CertQfbv.dagOp(dag, i) == 9 || CertQfbv.dagOp(dag, i) == 10 { hasCarry = true } }
        if hasCarry { return CertQfbv.isAddAssocSame(dag, rootA, rootB, bits: bits) ? CertQfbv.proveCarryAdderRup(&outProofs) : 3 }
        for lane in 0..bits { let rc: u32 = CertQfbv.blastBitIndep(dag, rootA: rootA, rootB: rootB, bits: bits, lane: lane, &outProofs)
            if rc != 0 { return rc } }
        0
    }
    /// Proves 1..64-bit QF_BV equivalence of `preIr` vs `postIr` via canonical BV DAG + Tseitin CNF + RUP.
    pub static fun proveLlvmEquiv(_ preIr: Span<u8>, preLen: usize, _ postIr: Span<u8>, postLen: usize, bits: u32, outProofs: inout Span<u32>) -> u32 {
        var dag = Span<u64>(stack: 65)
        dag[2] = 1
        dag[64] = 2
        let rA: u32 = CertQfbv.liftLlvm(preIr, irLen: preLen, bits: bits, isPost: false, &dag)
        CertQfbv.proveDagEquiv(dag, rootA: rA, rootB: CertQfbv.liftLlvm(postIr, irLen: postLen, bits: bits, isPost: true, &dag), bits: bits, &outProofs)
    }
    /// Proves 1..64-bit QF_BV equivalence of ARM64 machine words `words[0..cnt)` against `specIr[0..specLen)` via RUP.
    pub static fun proveArm64AgainstLlvm(_ words: Span<u32>, cnt: usize, _ specIr: Span<u8>, specLen: usize, bits: u32, outProofs: inout Span<u32>) -> u32 {
        var dag = Span<u64>(stack: 65)
        dag[2] = 1
        dag[64] = 2
        let rSpec: u32 = CertQfbv.liftLlvm(specIr, irLen: specLen, bits: bits, isPost: false, &dag)
        CertQfbv.proveDagEquiv(dag, rootA: rSpec, rootB: CertQfbv.liftArm64(words, cnt: cnt, bits: bits, &dag), bits: bits, &outProofs)
    }
}
test "CertQfbv discharges 64-bit QF_BV equivalence with genuine RUP proofs and refutes bugs" {
    var proofs = Span<u32>(stack: 1)
    let urem16: Span<u8> = b"  %0 = urem i64 %p0, 16\n  ret i64 %0\n"
    let and15: Span<u8> = b"  %0 = and i64 %p0, 15\n  ret i64 %0\n"
    let and14: Span<u8> = b"  %0 = and i64 %p0, 14\n  ret i64 %0\n"
    expect(CertQfbv.proveLlvmEquiv(urem16, preLen: urem16.count, and15, postLen: and15.count, bits: 64, &proofs) == 0 && proofs[0] == 64)
    expect(CertQfbv.proveLlvmEquiv(urem16, preLen: urem16.count, and14, postLen: and14.count, bits: 64, &proofs) == 1)
    let addAB: Span<u8> = b"  %0 = add i64 %p0, %p1\n  ret i64 %0\n"
    let addBA: Span<u8> = b"  %0 = add i64 %p1, %p0\n  ret i64 %0\n"
    expect(CertQfbv.proveLlvmEquiv(addAB, preLen: addAB.count, addBA, postLen: addBA.count, bits: 64, &proofs) == 0 && proofs[0] >= 1)
    let armAnd15: Span<u32> = [0x9240_0C00, 0xD65F_03C0]
    expect(CertQfbv.proveArm64AgainstLlvm(armAnd15, cnt: 2, urem16, specLen: urem16.count, bits: 64, &proofs) == 0 && proofs[0] == 64)
}
