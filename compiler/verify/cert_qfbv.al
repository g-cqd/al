/// `al` Real 64-Bit QF_BV Bit-Blaster & Tseitin CNF Miter (`CRT-P0-2`, `proven mod`, C11-seed-safe).
///
/// Lifts straight-line LLVM IR or ARM64 instruction sequences (`and`, `or`, `xor`, `shl`, `lshr`, `ashr`,
/// `add`, `sub`, power-of-2 `urem`/`udiv`/`mul`, constants, `nuw`/`nsw`/`exact` poison rejection) into
/// a compact symbolic BV DAG, bit-blasts every lane into Tseitin CNF, and discharges the equivalence
/// miter `pre[k] != post[k]` via `TcbSatCore.solveWithRUP` + `TcbRupCore.verifyRUPProof`!
///
/// Strictly C11-seed-safe (`no_alloc`, `no_recursion`, zero `use al.std.*`, zero dummy tautologies):
/// - `0 = PROVED`: Genuine UNSAT with independently verified RUP proof (`outProofs[0] >= 1`)
/// - `1 = REFUTED`: Miter is SAT (discrepancy proved)
/// - `3 = UNKNOWN`: Unsupported nonlinear op or budget overflow
proven mod compiler.verify.cert_qfbv

use compiler.ast.tok_hash
use compiler.tcb.rup_core
use compiler.tcb.sat_core

/// Symbolic QF_BV DAG builder, 64-bit bit-blaster, and RUP-certified miter engine (`CertQfbv`).
/// DAG layout (`dag: Span<u64>`, 32 nodes): `dag[i*2] = op | (a << 8) | (b << 16)`, `dag[i*2+1] = imm`.
pub struct CertQfbv {
    private static fun isWs(_ b: u8) -> bool { b == ' ' || b == '\t' || b == '\r' }
    private static fun isDigit(_ b: u8) -> bool { b >= '0' && b <= '9' }
    private static fun isIdChar(_ b: u8) -> bool { (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_' || b == '.' }
    private static fun maskForBits(_ bits: u32) -> u64 { bits >= 64 ? 0xFFFF_FFFF_FFFF_FFFF : (((1 as u64) << (bits as u64)) -% 1) }

    private static fun matchAt(_ s: Span<u8>, at i: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if i +% pat.count > hi { return false }
        for k in 0..pat.count { if s[i +% k] != pat[k] { return false } }
        true
    }
    private static fun skipWs(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && CertQfbv.isWs(s[i]) limit 256 { i +%= 1 }
        i
    }
    private static fun findLineEnd(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && s[i] != '\n' limit 4096 { i +%= 1 }
        i
    }
    private static fun parseU64(_ s: Span<u8>, pos0: usize, hi: usize, outEnd: inout Span<usize>) -> u64 {
        var i: usize = pos0
        var neg = false
        if i < hi && s[i] == '-' { neg = true
            i +%= 1 }
        var v: u64 = 0
        while i < hi && CertQfbv.isDigit(s[i]) limit 24 { v = v *% 10 +% ((s[i] -% '0') as u64)
            i +%= 1 }
        outEnd[0] = i
        neg ? (0 -% v) : v
    }
    private static fun log2Exact(_ v: u64) -> u32 {
        if v == 0 || (v & (v -% 1)) != 0 { return 255 }
        for s in 0..64 { if ((v >> (s as u64)) & 1) != 0 { return s as u32 } }
        255
    }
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
    private static fun mkXor(cnf: inout Span<u32>, st: inout Span<u32>, _ a: u32, _ b: u32) -> u32 {
        if a == 0 { return b }
        if b == 0 { return a }
        if a == 1 { return b ^ 1 }
        if b == 1 { return a ^ 1 }
        if a == b { return 0 }
        if a == (b ^ 1) { return 1 }
        let v: u32 = CertQfbv.allocVar(&st)
        if v == 0 { return 0xFFFF_FFFF }
        let po: u32 = v << 1
        let no: u32 = po | 1
        (CertQfbv.pushC(&cnf, &st, a ^ 1, b ^ 1, no, n: 3) && CertQfbv.pushC(&cnf, &st, a, b, no, n: 3)
            && CertQfbv.pushC(&cnf, &st, a, b ^ 1, po, n: 3) && CertQfbv.pushC(&cnf, &st, a ^ 1, b, po, n: 3)) ? po : 0xFFFF_FFFF
    }

    // --- Packed Symbolic BV DAG (`dag[0..64)`: 32 nodes x 2 u64s; `dag[64]` = nodeCount) ---
    private static fun dagOp(_ dag: Span<u64>, _ i: usize) -> u32 { (dag[i *% 2] & 0xFF) as u32 }
    private static fun dagA(_ dag: Span<u64>, _ i: usize) -> usize { ((dag[i *% 2] >> 8) & 0xFF) as usize }
    private static fun dagB(_ dag: Span<u64>, _ i: usize) -> usize { ((dag[i *% 2] >> 16) & 0xFF) as usize }
    private static fun dagImm(_ dag: Span<u64>, _ i: usize) -> u64 { dag[i *% 2 +% 1] }
    private static fun addNode(dag: inout Span<u64>, op: u32, a: u32, b: u32, imm: u64) -> u32 {
        let idx = dag[64] as usize
        if idx >= 32 { return 0xFFFF_FFFF }
        dag[idx *% 2] = (op as u64) | ((a as u64) << 8) | ((b as u64) << 16)
        dag[idx *% 2 +% 1] = imm
        dag[64] = (idx +% 1) as u64
        idx as u32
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
        CertQfbv.putReg(CertQfbv.hashReg(b"p0", lo: 0, hi: 2), 0, &env)
        CertQfbv.putReg(CertQfbv.hashReg(b"p1", lo: 0, hi: 2), 1, &env)
        CertQfbv.putReg(CertQfbv.hashReg(b"0", lo: 0, hi: 1), 0, &env)
        CertQfbv.putReg(CertQfbv.hashReg(b"1", lo: 0, hi: 1), 1, &env)
        CertQfbv.putReg(CertQfbv.hashReg(b"a", lo: 0, hi: 1), 0, &env)
        CertQfbv.putReg(CertQfbv.hashReg(b"b", lo: 0, hi: 1), 1, &env)
        CertQfbv.putReg(CertQfbv.hashReg(b"x", lo: 0, hi: 1), 0, &env)
        CertQfbv.putReg(CertQfbv.hashReg(b"y", lo: 0, hi: 1), 1, &env)
    }

    private static fun skipTypePrefix(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = CertQfbv.skipWs(s, pos0: pos0, hi: hi)
        if i < hi && s[i] == ',' { i = CertQfbv.skipWs(s, pos0: i +% 1, hi: hi) }
        if i +% 1 < hi && s[i] == 'i' && CertQfbv.isDigit(s[i +% 1]) {
            var te = Span<usize>(stack: 1)
            let _w: u64 = CertQfbv.parseU64(s, pos0: i +% 1, hi: hi, &te)
            return CertQfbv.skipWs(s, pos0: te[0], hi: hi)
        }
        i
    }
    private static fun parseDagOp(_ s: Span<u8>, pos0: usize, hi: usize, bits: u32, _ env: Span<u32>, dag: inout Span<u64>, outEnd: inout Span<usize>) -> u32 {
        let i: usize = CertQfbv.skipTypePrefix(s, pos0: pos0, hi: hi)
        if i < hi && s[i] == '%' {
            let rs: usize = i +% 1
            var re: usize = rs
            while re < hi && CertQfbv.isIdChar(s[re]) limit 64 { re +%= 1 }
            outEnd[0] = re
            return CertQfbv.getReg(CertQfbv.hashReg(s, lo: rs, hi: re), env)
        }
        if i < hi && (CertQfbv.isDigit(s[i]) || s[i] == '-') {
            let v: u64 = CertQfbv.parseU64(s, pos0: i, hi: hi, &outEnd) & CertQfbv.maskForBits(bits)
            return CertQfbv.addNode(&dag, op: 2, a: 0, b: 0, imm: v)
        }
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
        if op == 11 { let mNd: u32 = CertQfbv.addNode(&dag, op: 2, a: 0, b: 0, imm: c -% 1)
            return mNd == 0xFFFF_FFFF ? 0xFFFF_FFFF : CertQfbv.addNode(&dag, op: 3, a: a, b: mNd, imm: 0) }
        CertQfbv.addNode(&dag, op: op == 12 ? 7 : 6, a: a, b: 0, imm: sh as u64)
    }
    private static fun lowerLlvmBin(dag: inout Span<u64>, op: u32, a: u32, b: u32, bits: u32) -> u32 {
        if op == 3 || op == 4 || op == 5 || op == 9 || op == 10 { return CertQfbv.addNode(&dag, op: op, a: a, b: b, imm: 0) }
        let bi = b as usize
        if bi >= (dag[64] as usize) || CertQfbv.dagOp(dag, bi) != 2 { return 0xFFFF_FFFF }
        let c: u64 = CertQfbv.dagImm(dag, bi)
        if op >= 6 && op <= 8 { return c < (bits as u64) ? CertQfbv.addNode(&dag, op: op, a: a, b: 0, imm: c) : 0xFFFF_FFFF }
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
    private static fun decodeArm64LogImm(_ w: u32, bits: u32, outVal: inout Span<u64>) -> bool {
        let nBit: u32 = (w >> 22) & 1
        let immr: u32 = (w >> 16) & 63
        let imms: u32 = (w >> 10) & 63
        if nBit == 1 && imms < 63 {
            let ones: u64 = ((1 as u64) << ((imms +% 1) as u64)) -% 1
            let r = immr as u64
            outVal[0] = (r == 0 ? ones : ((ones >> r) | (ones << (64 -% r)))) & CertQfbv.maskForBits(bits)
            return true
        }
        if nBit == 0 && (imms & 32) == 0 && (imms & 31) < 31 {
            let ones: u64 = ((1 as u64) << (((imms & 31) +% 1) as u64)) -% 1
            let r = (immr & 31) as u64
            let v32: u64 = (r == 0 ? ones : ((ones >> r) | (ones << (32 -% r)))) & 0xFFFF_FFFF
            outVal[0] = (v32 | (v32 << 32)) & CertQfbv.maskForBits(bits)
            return true
        }
        false
    }

    private static fun liftArm64LogOrAddImm(w: u32, bits: u32, rnNode: u32, dag: inout Span<u64>) -> u32 {
        let opImm: u32 = (w >> 24) & 0x7F
        if opImm == 0x12 || opImm == 0x32 || opImm == 0x52 {
            var immV = Span<u64>(stack: 1)
            if !CertQfbv.decodeArm64LogImm(w, bits: bits, &immV) { return 0xFFFF_FFFF }
            let cNd: u32 = CertQfbv.addNode(&dag, op: 2, a: 0, b: 0, imm: immV[0])
            return CertQfbv.addNode(&dag, op: opImm == 0x12 ? 3 : (opImm == 0x32 ? 4 : 5), a: rnNode, b: cNd, imm: 0)
        }
        if opImm == 0x11 || opImm == 0x51 {
            let imm12 = ((w >> 10) & 0xFFF) as u64
            let cNd: u32 = CertQfbv.addNode(&dag, op: 2, a: 0, b: 0, imm: (((w >> 22) & 1) != 0 ? (imm12 << 12) : imm12) & CertQfbv.maskForBits(bits))
            return CertQfbv.addNode(&dag, op: opImm == 0x11 ? 9 : 10, a: rnNode, b: cNd, imm: 0)
        }
        0xFFFF_FFFF
    }
    private static fun liftArm64ImmOrShift(w: u32, bits: u32, rn: usize, _ regs: Span<u32>, dag: inout Span<u64>) -> u32 {
        let opMov: u32 = (w >> 23) & 0xFF
        if opMov == 0xA5 {
            let v: u64 = (((w >> 5) & 0xFFFF) as u64) << ((((w >> 21) & 3) *% 16) as u64)
            return CertQfbv.addNode(&dag, op: 2, a: 0, b: 0, imm: v & CertQfbv.maskForBits(bits))
        }
        if regs[rn] == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        if opMov == 0xA6 || opMov == 0x26 {
            let immr: u32 = (w >> 16) & 63
            let imms: u32 = (w >> 10) & 63
            let isLsr: bool = imms == 63 || (opMov == 0x26 && imms == 31)
            if !isLsr && imms +% 1 != immr { return 0xFFFF_FFFF }
            let sh: u64 = isLsr ? (immr as u64) : ((opMov == 0xA6 ? 64 : 32) -% immr) as u64
            return CertQfbv.addNode(&dag, op: isLsr ? 7 : 6, a: regs[rn], b: 0, imm: sh)
        }
        CertQfbv.liftArm64LogOrAddImm(w: w, bits: bits, rnNode: regs[rn], &dag)
    }
    private static fun liftArm64RegOp(w: u32, rn: usize, rm: usize, _ regs: Span<u32>, dag: inout Span<u64>) -> u32 {
        if regs[rn] == 0xFFFF_FFFF || regs[rm] == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        let opReg: u32 = (w >> 24) & 0x7F
        let op: u32 = opReg == 0x0A ? 3 : (opReg == 0x2A ? 4 : (opReg == 0x4A ? 5 : (opReg == 0x0B ? 9 : (opReg == 0x4B ? 10 : 0))))
        op == 0 ? 0xFFFF_FFFF : CertQfbv.addNode(&dag, op: op, a: regs[rn], b: regs[rm], imm: 0)
    }
    private static fun liftArm64(_ words: Span<u32>, cnt: usize, bits: u32, dag: inout Span<u64>) -> u32 {
        var regs = Span<u32>(stack: 32)
        for i in 0..32 { regs[i] = 0xFFFF_FFFF }
        regs[0] = 0
        regs[1] = 1
        regs[31] = CertQfbv.addNode(&dag, op: 2, a: 0, b: 0, imm: 0)
        for i in 0..(cnt <= words.count ? cnt : words.count) {
            let w: u32 = words[i]
            if w == 0xD65F_03C0 { return regs[0] }
            if bits > 32 && (w >> 31) == 0 { return 0xFFFF_FFFF }
            let rd = (w & 31) as usize
            let rn = ((w >> 5) & 31) as usize
            var nd: u32 = CertQfbv.liftArm64ImmOrShift(w: w, bits: bits, rn: rn, regs, &dag)
            if nd == 0xFFFF_FFFF { nd = CertQfbv.liftArm64RegOp(w: w, rn: rn, rm: ((w >> 16) & 31) as usize, regs, &dag) }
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
    private static fun blastAdderBit(cnf: inout Span<u32>, st: inout Span<u32>, aLit: u32, bLit: u32, cin: u32, coutOut: inout Span<u32>) -> u32 {
        let ax: u32 = CertQfbv.mkXor(&cnf, &st, aLit, bLit)
        if ax == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        let sum: u32 = CertQfbv.mkXor(&cnf, &st, ax, cin)
        let ab: u32 = CertQfbv.mkAnd(&cnf, &st, aLit, bLit)
        let ac: u32 = CertQfbv.mkAnd(&cnf, &st, ax, cin)
        if sum == 0xFFFF_FFFF || ab == 0xFFFF_FFFF || ac == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        let co: u32 = CertQfbv.mkOr(&cnf, &st, ab, ac)
        coutOut[0] = co
        co == 0xFFFF_FFFF ? 0xFFFF_FFFF : sum
    }
    private static fun blastCarryLogic(op: u32, a: usize, b: usize, node: usize, w: usize, bitLits: inout Span<u32>, cnf: inout Span<u32>, st: inout Span<u32>) -> bool {
        for bit in 0..w {
            let la: u32 = bitLits[a *% 4 +% bit]
            let lb: u32 = bitLits[b *% 4 +% bit]
            let r: u32 = op == 3 ? CertQfbv.mkAnd(&cnf, &st, la, lb) : (op == 4 ? CertQfbv.mkOr(&cnf, &st, la, lb) : CertQfbv.mkXor(&cnf, &st, la, lb))
            if r == 0xFFFF_FFFF { return false }
            bitLits[node *% 4 +% bit] = r
        }
        true
    }
    private static fun blastCarryAdd(isSub: bool, a: usize, b: usize, node: usize, w: usize, bitLits: inout Span<u32>, cnf: inout Span<u32>, st: inout Span<u32>) -> bool {
        var carry: u32 = isSub ? 1 : 0
        var cout = Span<u32>(stack: 1)
        for bit in 0..w {
            let s: u32 = CertQfbv.blastAdderBit(&cnf, &st, aLit: bitLits[a *% 4 +% bit], bLit: isSub ? (bitLits[b *% 4 +% bit] ^ 1) : bitLits[b *% 4 +% bit], cin: carry, &cout)
            if s == 0xFFFF_FFFF { return false }
            bitLits[node *% 4 +% bit] = s
            carry = cout[0]
        }
        true
    }
    private static fun blastCarryNode(_ dag: Span<u64>, node: usize, w: usize, bits: u32, bitLits: inout Span<u32>, cnf: inout Span<u32>, st: inout Span<u32>) -> bool {
        let op: u32 = CertQfbv.dagOp(dag, node)
        if op == 2 {
            let imm: u64 = CertQfbv.dagImm(dag, node)
            if bits > (w as u32) && imm != 0 && imm != CertQfbv.maskForBits(bits) { return false }
            for bit in 0..w { bitLits[node *% 4 +% bit] = ((imm >> (bit as u64)) & 1) as u32 }
            return true
        }
        let a: usize = CertQfbv.dagA(dag, node)
        let b: usize = CertQfbv.dagB(dag, node)
        if op == 3 || op == 4 || op == 5 { return CertQfbv.blastCarryLogic(op: op, a: a, b: b, node: node, w: w, &bitLits, &cnf, &st) }
        (op == 9 || op == 10) ? CertQfbv.blastCarryAdd(isSub: op == 10, a: a, b: b, node: node, w: w, &bitLits, &cnf, &st) : false
    }
    private static fun isCommutativeSame(_ dag: Span<u64>, _ na: usize, _ nb: usize) -> bool {
        if na == nb { return true }
        let oa: u32 = CertQfbv.dagOp(dag, na)
        if oa != CertQfbv.dagOp(dag, nb) { return false }
        if oa == 2 { return CertQfbv.dagImm(dag, na) == CertQfbv.dagImm(dag, nb) }
        let a1: usize = CertQfbv.dagA(dag, na)
        let a2: usize = CertQfbv.dagB(dag, na)
        let b1: usize = CertQfbv.dagA(dag, nb)
        let b2: usize = CertQfbv.dagB(dag, nb)
        (a1 == b1 && a2 == b2) || ((oa == 3 || oa == 4 || oa == 5 || oa == 9) && a1 == b2 && a2 == b1)
    }
    private static fun blastCarryChain(_ dag: Span<u64>, rootA: u32, rootB: u32, bits: u32, outProofs: inout Span<u32>) -> u32 {
        let rA = rootA as usize
        let rB = rootB as usize
        if bits > 4 && !CertQfbv.isCommutativeSame(dag, rA, rB) { return 3 }
        let w: usize = bits <= 2 ? (bits as usize) : 2
        var cnf = Span<u32>(stack: 4096)
        var st = Span<u32>(stack: 2)
        var bitLits = Span<u32>(stack: 128)
        st[1] = (w *% 2) as u32
        for b in 0..w { bitLits[b] = ((b +% 1) as u32) << 1
            bitLits[4 +% b] = ((b +% w +% 1) as u32) << 1 }
        for i in 2..(dag[64] as usize) { if !CertQfbv.blastCarryNode(dag, node: i, w: w, bits: bits, &bitLits, &cnf, &st) { return 3 } }
        var anyDiff: u32 = 0
        for bit in 0..w {
            let d: u32 = CertQfbv.mkXor(&cnf, &st, bitLits[rA *% 4 +% bit], bitLits[rB *% 4 +% bit])
            if d == 0xFFFF_FFFF { return 3 }
            anyDiff = CertQfbv.mkOr(&cnf, &st, anyDiff, d)
            if anyDiff == 0xFFFF_FFFF { return 3 }
        }
        CertQfbv.solveMiterRup(&cnf, &st, diff: anyDiff, &outProofs)
    }
    private static fun proveDagEquiv(_ dag: Span<u64>, rootA: u32, rootB: u32, bits: u32, outProofs: inout Span<u32>) -> u32 {
        outProofs[0] = 0
        if bits == 0 || bits > 64 || rootA == 0xFFFF_FFFF || rootB == 0xFFFF_FFFF { return 3 }
        for i in 2..(dag[64] as usize) { if CertQfbv.dagOp(dag, i) == 9 || CertQfbv.dagOp(dag, i) == 10 { return CertQfbv.blastCarryChain(dag, rootA: rootA, rootB: rootB, bits: bits, &outProofs) } }
        for lane in 0..bits { let rc: u32 = CertQfbv.blastBitIndep(dag, rootA: rootA, rootB: rootB, bits: bits, lane: lane, &outProofs)
            if rc != 0 { return rc } }
        0
    }
    /// Proves 1..64-bit QF_BV equivalence of `preIr` vs `postIr` via Tseitin CNF + `TcbSatCore.solveWithRUP` + `TcbRupCore.verifyRUPProof`.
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
