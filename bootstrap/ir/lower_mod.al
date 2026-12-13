/// Pure-`al` multi-function module-to-`SsaIR` frontend lowering (Track 2 B3).
///
/// Lowers a multi-function `.al` module (`fun name(p0: i64, p1: i64) -> i64 { ... }`, `let`/`var`,
/// binary ops, and direct inter-function calls `helper(a, b)`) into one flat packed `SsaIR` stream:
/// - `16` = `FN_BEGIN` (`dst = fn_id`, `lhs = param_count`)
/// - `17` = `PARAM`    (`dst = vreg`, `lhs = param_index`)
/// - `18` = `CALL`     (`dst = vreg`, `lhs = arg0_reg`, `rhs = arg1_reg`, `imm20 = callee_id | (argc << 16)`)
mod bootstrap.ir.lower_mod

use bootstrap.lexer.token
use bootstrap.checker.check
use bootstrap.ir.ssa_ir
use bootstrap.ir.lower_ast

/// Multi-function pure-`al` source-to-`SsaIR` lowering engine.
pub struct ModToSsaIR {
    /// Encodes a `CALL` immediate packing `callee_id` (low 16 bits) and `argc` (bits 16..19).
    pub fun packCallImmediate(calleeIdentifier: u32, argc: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires calleeIdentifier < 65_536 && argc <= 2
        ensures  (result & 0xFFFF) == calleeIdentifier
        ensures  ((result >> 16) & 0xF) == argc
    } {
        (calleeIdentifier & 0xFFFF) | ((argc & 0xF) << 16)
    }

    private fun lookupFunction(_ functionKeys: Span<u64>, functionN: usize, _ key: u64) -> u32 {
        let hi: usize = functionN <= functionKeys.count ? functionN : functionKeys.count
        for i in 0..hi {
            if functionKeys[i] == key { return i as u32 }
        }
        0xFFFF
    }

    private fun lookupSymbol(_ symbolKeys: Span<u64>, _ symbolRegisters: Span<u32>, symbolN: usize, _ key: u64) -> u32 {
        let hi: usize = symbolN <= symbolKeys.count && symbolN <= symbolRegisters.count ? symbolN : 0
        var found: u32 = 0xFFFF
        for i in 0..hi {
            if symbolKeys[i] == key { found = symbolRegisters[i] }
        }
        found
    }

    private fun pushInstruction(mut out: Span<u64>, mut state: Span<u32>, _ word: u64) {
        let cnt: usize = state[0] as usize
        if cnt < out.count {
            out[cnt] = word
            state[0] = (cnt + 1) as u32
        }
    }

    private fun parseDecision(_ src: Span<u8>, _ tok: u64) -> u32 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        var acc: u32 = 0
        for i in 0..len {
            if off + i < src.count {
                let b: u8 = src[off + i]
                if b >= 48 && b <= 57 { acc = (acc *% 10) +% ((b - 48) as u32) }
            }
        }
        acc & 0xFFFFF
    }

    private fun lowerAtom(
        _ src: Span<u8>, _ tokens: Span<u64>, at pos: usize, lim: usize,
        _ functionKeys: Span<u64>, functionN: usize, _ symbolKeys: Span<u64>, _ symbolRegisters: Span<u32>,
        mut state: Span<u32>, mut out: Span<u64>
    ) -> u32 {
        if pos >= lim { state[2] = pos as u32; return 0 }
        let tok: u64 = tokens[pos]
        let k: u8 = tokenKind(tok)
        if k == 25 && pos + 2 < lim && tokenKind(tokens[pos + 1]) == 35 {
            let cid: u32 = ModToSsaIR.lookupFunction(functionKeys, functionN: functionN, AstToSsaIR.hashToken(src, tok))
            if cid < 65_535 {
                return ModToSsaIR.lowerCall(
                    src, tokens, at: pos + 2, lim: lim, calleeIdentifier: cid, functionKeys, functionN: functionN, symbolKeys, symbolRegisters, mut state, mut out
                )
            }
        }
        if k == 25 {
            let sym: u32 = ModToSsaIR.lookupSymbol(symbolKeys, symbolRegisters, symbolN: state[3] as usize, AstToSsaIR.hashToken(src, tok))
            state[2] = (pos + 1) as u32
            if sym < 4096 { return sym }
        }
        let val: u32 = k == 26 ? ModToSsaIR.parseDecision(src, tok) : (k == 23 ? 1 : 0)
        let vreg: u32 = state[1]
        if vreg < 4096 {
            ModToSsaIR.pushInstruction(mut out, mut state, SsaIR.pack(1, dst: vreg, lhs: 0, rhs: 0, imm20: val))
            state[1] = vreg + 1
        }
        state[2] = (pos + 1) as u32
        vreg
    }

    private fun lowerCall(
        _ src: Span<u8>, _ tokens: Span<u64>, at argumentStart: usize, lim: usize, calleeIdentifier: u32,
        _ functionKeys: Span<u64>, functionN: usize, _ symbolKeys: Span<u64>, _ symbolRegisters: Span<u32>,
        mut state: Span<u32>, mut out: Span<u64>
    ) -> u32 {
        var cur: usize = argumentStart
        var a0: u32 = 0; var a1: u32 = 0; var argc: u32 = 0
        if cur < lim && tokenKind(tokens[cur]) != 36 {
            a0 = ModToSsaIR.lowerExpression(src, tokens, at: cur, lim: lim, functionKeys, functionN: functionN, symbolKeys, symbolRegisters, mut state, mut out)
            argc = 1; cur = state[2] as usize
            if cur < lim && tokenKind(tokens[cur]) == 39 {
                a1 = ModToSsaIR.lowerExpression(src, tokens, at: cur + 1, lim: lim, functionKeys, functionN: functionN, symbolKeys, symbolRegisters, mut state, mut out)
                argc = 2; cur = state[2] as usize
            }
        }
        if cur < lim && tokenKind(tokens[cur]) == 36 { cur += 1 }
        let dst: u32 = state[1]
        if dst < 4096 && a0 < 4096 && a1 < 4096 {
            let imm: u32 = ModToSsaIR.packCallImmediate(calleeIdentifier: calleeIdentifier, argc: argc)
            ModToSsaIR.pushInstruction(mut out, mut state, SsaIR.pack(18, dst: dst, lhs: a0, rhs: a1, imm20: imm))
            state[1] = dst + 1
        }
        state[2] = cur as u32
        dst
    }

    private fun lowerExpression(
        _ src: Span<u8>, _ tokens: Span<u64>, at pos: usize, lim: usize,
        _ functionKeys: Span<u64>, functionN: usize, _ symbolKeys: Span<u64>, _ symbolRegisters: Span<u32>,
        mut state: Span<u32>, mut out: Span<u64>
    ) -> u32 {
        var acc: u32 = ModToSsaIR.lowerAtom(src, tokens, at: pos, lim: lim, functionKeys, functionN: functionN, symbolKeys, symbolRegisters, mut state, mut out)
        var cur: usize = state[2] as usize
        for cur + 1 < lim limit lim - cur {
            let op: u8 = AstToSsaIR.tokenToSSAOpcode(tokenKind(tokens[cur]))
            if op == 0 { state[2] = cur as u32; return acc }
            let rhs: u32 = ModToSsaIR.lowerAtom(src, tokens, at: cur + 1, lim: lim, functionKeys, functionN: functionN, symbolKeys, symbolRegisters, mut state, mut out)
            cur = state[2] as usize
            let dst: u32 = state[1]
            if dst < 4096 && acc < 4096 && rhs < 4096 {
                ModToSsaIR.pushInstruction(mut out, mut state, SsaIR.pack(op, dst: dst, lhs: acc, rhs: rhs, imm20: 0))
                state[1] = dst + 1; acc = dst
            }
        }
        state[2] = cur as u32
        acc
    }

    private fun parseParameters(
        _ src: Span<u8>, _ tokens: Span<u64>, lparen: usize, rparen: usize,
        mut symbolKeys: Span<u64>, mut symbolRegisters: Span<u32>, mut state: Span<u32>, mut out: Span<u64>
    ) -> u32 {
        var argc: u32 = 0
        var i: usize = lparen + 1
        for i < rparen limit rparen - i {
            if tokenKind(tokens[i]) == 25 && i + 1 < rparen && tokenKind(tokens[i + 1]) == 41 {
                let vreg: u32 = state[1]; let sn: usize = state[3] as usize
                if vreg < 4096 && argc < 4096 && sn < symbolKeys.count && sn < symbolRegisters.count {
                    ModToSsaIR.pushInstruction(mut out, mut state, SsaIR.pack(17, dst: vreg, lhs: argc, rhs: 0, imm20: 0))
                    symbolKeys[sn] = AstToSsaIR.hashToken(src, tokens[i]); symbolRegisters[sn] = vreg
                    state[1] = vreg + 1; state[3] = (sn + 1) as u32; argc += 1
                }
            }
            i += 1
        }
        argc
    }

    private fun findToken(_ tokens: Span<u64>, from start: usize, end: usize, kind: u8) -> usize {
        var i: usize = start
        for i < end limit end - i {
            if tokenKind(tokens[i]) == kind { return i }
            i += 1
        }
        end
    }

    private fun lowerLetInFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, at i: usize, end: usize,
        _ functionKeys: Span<u64>, functionN: usize, mut symbolKeys: Span<u64>, mut symbolRegisters: Span<u32>,
        mut state: Span<u32>, mut out: Span<u64>
    ) -> u32 {
        let eqp: usize = ModToSsaIR.findToken(tokens, from: i + 2, end: end, kind: 47)
        if eqp + 1 >= end { state[2] = end as u32; return 0 }
        let nk: u64 = AstToSsaIR.hashToken(src, tokens[i + 1])
        let r: u32 = ModToSsaIR.lowerExpression(src, tokens, at: eqp + 1, lim: end, functionKeys, functionN: functionN, symbolKeys, symbolRegisters, mut state, mut out)
        let sn: usize = state[3] as usize
        if sn < symbolKeys.count && sn < symbolRegisters.count {
            symbolKeys[sn] = nk; symbolRegisters[sn] = r; state[3] = (sn + 1) as u32
        }
        r
    }

    private fun lowerFunctionBody(
        _ src: Span<u8>, _ tokens: Span<u64>, from start: usize, end: usize,
        _ functionKeys: Span<u64>, functionN: usize, mut symbolKeys: Span<u64>, mut symbolRegisters: Span<u32>,
        mut state: Span<u32>, mut out: Span<u64>
    ) -> u32 {
        var lastRegister: u32 = 0
        var i: usize = start
        for i < end limit end - i {
            let k: u8 = tokenKind(tokens[i])
            if k == 11 || k == 12 {
                lastRegister = ModToSsaIR.lowerLetInFunction(src, tokens, at: i, end: end, functionKeys, functionN: functionN, mut symbolKeys, mut symbolRegisters, mut state, mut out)
                i = state[2] as usize
            } else if k == 13 || k == 25 || k == 26 {
                let sp: usize = k == 13 ? i + 1 : i
                lastRegister = ModToSsaIR.lowerExpression(src, tokens, at: sp, lim: end, functionKeys, functionN: functionN, symbolKeys, symbolRegisters, mut state, mut out)
                i = state[2] as usize
            } else { i += 1 }
        }
        lastRegister
    }

    private fun lowerOneFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, functionKeywordPosition: usize, functionIdentifier: u32,
        _ functionKeys: Span<u64>, functionN: usize, mut symbolKeys: Span<u64>, mut symbolRegisters: Span<u32>,
        mut state: Span<u32>, mut out: Span<u64>
    ) -> usize {
        let n: usize = tokens.count
        let lp: usize = ModToSsaIR.findToken(tokens, from: functionKeywordPosition + 1, end: n, kind: 35)
        if lp >= n { return n }
        let rpAfter: usize = ModuleChecker.skipBalanced(tokens, start: lp, openK: 35, closeK: 36)
        let lb: usize = ModToSsaIR.findToken(tokens, from: rpAfter, end: n, kind: 33)
        if lb >= n { return n }
        let rbAfter: usize = ModuleChecker.skipBalanced(tokens, start: lb, openK: 33, closeK: 34)
        let end: usize = rbAfter > 0 ? rbAfter - 1 : lb
        let rp: usize = rpAfter > 0 ? rpAfter - 1 : lp

        let beginIndex: usize = state[0] as usize
        state[1] = 0; state[3] = 0
        ModToSsaIR.pushInstruction(mut out, mut state, SsaIR.pack(16, dst: functionIdentifier, lhs: 0, rhs: 0, imm20: 0))
        let argc: u32 = ModToSsaIR.parseParameters(src, tokens, lparen: lp, rparen: rp, mut symbolKeys, mut symbolRegisters, mut state, mut out)
        if beginIndex < out.count { out[beginIndex] = SsaIR.pack(16, dst: functionIdentifier, lhs: argc, rhs: 0, imm20: 0) }

        let lastRegister: u32 = ModToSsaIR.lowerFunctionBody(
            src, tokens, from: lb + 1, end: end, functionKeys, functionN: functionN, mut symbolKeys, mut symbolRegisters, mut state, mut out
        )
        if lastRegister < 4096 { ModToSsaIR.pushInstruction(mut out, mut state, SsaIR.pack(9, dst: 0, lhs: lastRegister, rhs: 0, imm20: 0)) }
        rbAfter
    }

    /// Lowers all functions in a tokenized `.al` module into one packed multi-function `SsaIR` stream.
    pub fun lowerModule(
        _ src: Span<u8>, _ tokens: Span<u64>, mut functionKeys: Span<u64>,
        mut symbolKeys: Span<u64>, mut symbolRegisters: Span<u32>, mut state: Span<u32>, mut out: Span<u64>
    ) -> usize {
        if state.count < 4 { return 0 }
        state[0] = 0; state[1] = 0; state[2] = 0; state[3] = 0
        var functionN: usize = 0
        for i in 0..tokens.count {
            if tokenKind(tokens[i]) == 4 && i + 1 < tokens.count && tokenKind(tokens[i + 1]) == 25 {
                if functionN < functionKeys.count { functionKeys[functionN] = AstToSsaIR.hashToken(src, tokens[i + 1]); functionN += 1 }
            }
        }
        var cur: usize = 0; var functionIdentifier: u32 = 0
        for cur < tokens.count && (functionIdentifier as usize) < functionN limit tokens.count - cur {
            if tokenKind(tokens[cur]) == 4 {
                cur = ModToSsaIR.lowerOneFunction(
                    src, tokens, functionKeywordPosition: cur, functionIdentifier: functionIdentifier, functionKeys, functionN: functionN, mut symbolKeys, mut symbolRegisters, mut state, mut out
                )
                functionIdentifier += 1
            } else { cur += 1 }
        }
        state[0] as usize
    }
}

/// Exported pure-`al` C-ABI multi-function lowering entrypoint compiled into `CAlBootstrap`.
pub fun al_lower_module_to_ir(
    _ src: Span<u8>, _ tokens: Span<u64>, mut functionKeys: Span<u64>,
    mut symbolKeys: Span<u64>, mut symbolRegisters: Span<u32>, mut state: Span<u32>, mut out: Span<u64>
) -> usize {
    ModToSsaIR.lowerModule(src, tokens, mut functionKeys, mut symbolKeys, mut symbolRegisters, mut state, mut out)
}
