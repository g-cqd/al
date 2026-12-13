mod al.bootstrap.ir.lower_ast

/// Self-hosted frontend-to-SSA-IR lowering pass (`AstToSsaIR`) in pure `al`.
///
/// Lowers a tokenized `.al` function (`let`/`var` bindings, integer literals, local variable
/// references, binary arithmetic/bitwise expressions, and `return`/trailing result) directly
/// into packed `SsaIR` instructions ready for `al_ir_fold_stream`, `al_ir_alloc_regs`, and
/// all three pure-`al` backends (`al_ir_emit_arm64`, `al_ir_emit_wasm`, `al_ir_emit_llvm`).
pub struct AstToSsaIR {
    /// Maps an `al` binary operator token kind (`+`, `-`, `*`, `^`, `&`, `|`, `==`, `<`, `>`, `!=`, `<=`)
    /// to its `SsaIR` opcode (`2..7`, `10..12`, `14..15`), or `0` if not a supported binary operator.
    pub fun tokenToSSAOpcode(_ kind: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result <= 15
    } {
        switch kind {
            case 52, 57 { 2 }  // + / +%
            case 53, 58 { 3 }  // - / -%
            case 54, 59 { 4 }  // * / *%
            case 69     { 5 }  // ^
            case 65     { 6 }  // &
            case 67     { 7 }  // |
            case 48     { 10 } // ==
            case 45     { 11 } // <
            case 46     { 12 } // >
            case 49     { 14 } // !=
            case 50     { 15 } // <=
            default     { 0 }
        }
    }

    private fun hashToken(_ src: Span<u8>, _ tok: u64) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        var h: u64 = 14695981039346656037
        for i in 0..len {
            if off + i < src.count {
                h = (h ^ (src[off + i] as u64)) *% 1099511628211
            }
        }
        h
    }

    private fun parseDecision(_ src: Span<u8>, _ tok: u64) -> u32 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        var acc: u32 = 0
        for i in 0..len {
            if off + i < src.count {
                let b: u8 = src[off + i]
                if b >= 48 && b <= 57 {
                    acc = acc *% 10 +% ((b - 48) as u32)
                }
            }
        }
        acc & 0xFFFFF
    }

    private fun lookupSymbol(_ key: u64, _ symbolKeys: Span<u64>, _ symbolRegisters: Span<u32>, symbolN: usize) -> u32 {
        for i in 0..symbolN {
            if i < symbolKeys.count && i < symbolRegisters.count && symbolKeys[i] == key {
                return symbolRegisters[i]
            }
        }
        0xFFFF
    }

    private fun findFirstBody(_ src: Span<u8>, _ tokens: Span<u64>) -> usize {
        let n: usize = tokens.count
        for i in 0..n {
            if tokenKind(tokens[i]) == 4 {
                var j: usize = i + 2
                if j < n && tokenKind(tokens[j]) == 35 {
                    j = ModuleChecker.skipBalanced(tokens, start: j, openK: 35, closeK: 36)
                }
                j = ModuleChecker.findFunSpecOrBody(src, tokens, from: j)
                if j < n && isWord(src, tokens[j], expected: 0x63657073, expectedLength: 4) && j + 1 < n {
                    j = ModuleChecker.skipBalanced(tokens, start: j + 1, openK: 33, closeK: 34)
                }
                if j < n && tokenKind(tokens[j]) == 33 { return j }
            }
        }
        n
    }

    private fun emitAtom(
        _ src: Span<u8>,
        _ tok: u64,
        _ symbolKeys: Span<u64>,
        _ symbolRegisters: Span<u32>,
        symbolN: usize,
        mut state: Span<u32>,
        mut outputInstructions: Span<u64>
    ) -> u32 {
        let k: u8 = tokenKind(tok)
        if k == 25 {
            let found: u32 = AstToSsaIR.lookupSymbol(AstToSsaIR.hashToken(src, tok), symbolKeys, symbolRegisters, symbolN: symbolN)
            if found != 0xFFFF { return found }
        }
        let val: u32 = k == 26 ? AstToSsaIR.parseDecision(src, tok) : (k == 23 ? 1 : 0)
        let vreg: u32 = state[1]
        let cnt: usize = state[0] as usize
        if cnt < outputInstructions.count && vreg < 4096 {
            outputInstructions[cnt] = SsaIR.pack(1, dst: vreg, lhs: 0, rhs: 0, imm20: val)
            state[0] = (cnt + 1) as u32
            state[1] = vreg + 1
        }
        vreg
    }

    private fun emitSelect(
        conditionRegister: u32,
        thenRegister: u32,
        elseRegister: u32,
        mut state: Span<u32>,
        mut outputInstructions: Span<u64>
    ) -> u32 {
        let dst: u32 = state[1]
        let cnt: usize = state[0] as usize
        if cnt < outputInstructions.count && dst < 4096 && thenRegister < 4096 && elseRegister < 4096 && conditionRegister < 4096 {
            outputInstructions[cnt] = SsaIR.pack(13, dst: dst, lhs: thenRegister, rhs: elseRegister, imm20: conditionRegister)
            state[0] = (cnt + 1) as u32
            state[1] = dst + 1
            return dst
        }
        thenRegister
    }

    private fun lowerBinaryExpression(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at pos: usize,
        limitIndex: usize,
        _ symbolKeys: Span<u64>,
        _ symbolRegisters: Span<u32>,
        symbolN: usize,
        mut state: Span<u32>,
        mut outputInstructions: Span<u64>
    ) -> u32 {
        if pos >= limitIndex { return 0 }
        var acc: u32 = AstToSsaIR.emitAtom(src, tokens[pos], symbolKeys, symbolRegisters, symbolN: symbolN, mut state, mut outputInstructions)
        var cur: usize = pos + 1
        for cur + 1 < limitIndex limit limitIndex - cur {
            let op: u8 = AstToSsaIR.tokenToSSAOpcode(tokenKind(tokens[cur]))
            if op == 0 {
                state[2] = cur as u32
                return acc
            }
            let rhs: u32 = AstToSsaIR.emitAtom(
                src, tokens[cur + 1], symbolKeys, symbolRegisters, symbolN: symbolN, mut state, mut outputInstructions
            )
            let dst: u32 = state[1]
            let cnt: usize = state[0] as usize
            if cnt < outputInstructions.count && dst < 4096 && acc < 4096 && rhs < 4096 {
                outputInstructions[cnt] = SsaIR.pack(op, dst: dst, lhs: acc, rhs: rhs, imm20: 0)
                state[0] = (cnt + 1) as u32
                state[1] = dst + 1
                acc = dst
            }
            cur += 2
        }
        state[2] = cur as u32
        acc
    }

    private fun lowerIfExpression(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at pos: usize,
        limitIndex: usize,
        _ symbolKeys: Span<u64>,
        _ symbolRegisters: Span<u32>,
        symbolN: usize,
        mut state: Span<u32>,
        mut outputInstructions: Span<u64>
    ) -> u32 {
        let conditionRegister: u32 = AstToSsaIR.lowerBinaryExpression(
            src, tokens, at: pos + 1, limitIndex: limitIndex, symbolKeys, symbolRegisters, symbolN: symbolN, mut state, mut outputInstructions
        )
        let tOpen: usize = state[2] as usize
        if tOpen >= limitIndex || tokenKind(tokens[tOpen]) != 33 { return conditionRegister }
        let tEnd: usize = ModuleChecker.skipBalanced(tokens, start: tOpen, openK: 33, closeK: 34)
        let tLimit: usize = tEnd > 0 ? tEnd - 1 : 0
        let thenRegister: u32 = AstToSsaIR.lowerBinaryExpression(
            src, tokens, at: tOpen + 1, limitIndex: tLimit, symbolKeys, symbolRegisters, symbolN: symbolN, mut state, mut outputInstructions
        )
        if tEnd + 1 >= limitIndex || tokenKind(tokens[tEnd]) != 15 || tokenKind(tokens[tEnd + 1]) != 33 {
            state[2] = tEnd as u32
            return thenRegister
        }
        let eOpen: usize = tEnd + 1
        let eEnd: usize = ModuleChecker.skipBalanced(tokens, start: eOpen, openK: 33, closeK: 34)
        let eLimit: usize = eEnd > 0 ? eEnd - 1 : 0
        let elseRegister: u32 = AstToSsaIR.lowerBinaryExpression(
            src, tokens, at: eOpen + 1, limitIndex: eLimit, symbolKeys, symbolRegisters, symbolN: symbolN, mut state, mut outputInstructions
        )
        state[2] = eEnd as u32
        AstToSsaIR.emitSelect(conditionRegister: conditionRegister, thenRegister: thenRegister, elseRegister: elseRegister, mut state, mut outputInstructions)
    }

    private fun lowerExpression(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at pos: usize,
        limitIndex: usize,
        _ symbolKeys: Span<u64>,
        _ symbolRegisters: Span<u32>,
        symbolN: usize,
        mut state: Span<u32>,
        mut outputInstructions: Span<u64>
    ) -> u32 {
        if pos >= limitIndex { return 0 }
        if tokenKind(tokens[pos]) == 14 {
            return AstToSsaIR.lowerIfExpression(
                src, tokens, at: pos, limitIndex: limitIndex, symbolKeys, symbolRegisters, symbolN: symbolN, mut state, mut outputInstructions
            )
        }
        let conditionRegister: u32 = AstToSsaIR.lowerBinaryExpression(
            src, tokens, at: pos, limitIndex: limitIndex, symbolKeys, symbolRegisters, symbolN: symbolN, mut state, mut outputInstructions
        )
        let qpos: usize = state[2] as usize
        if qpos + 2 < limitIndex && tokenKind(tokens[qpos]) == 44 {
            let thenRegister: u32 = AstToSsaIR.lowerBinaryExpression(
                src, tokens, at: qpos + 1, limitIndex: limitIndex, symbolKeys, symbolRegisters, symbolN: symbolN, mut state, mut outputInstructions
            )
            let cpos: usize = state[2] as usize
            if cpos + 1 < limitIndex && tokenKind(tokens[cpos]) == 41 {
                let elseRegister: u32 = AstToSsaIR.lowerBinaryExpression(
                    src, tokens, at: cpos + 1, limitIndex: limitIndex, symbolKeys, symbolRegisters, symbolN: symbolN, mut state, mut outputInstructions
                )
                return AstToSsaIR.emitSelect(
                    conditionRegister: conditionRegister, thenRegister: thenRegister, elseRegister: elseRegister, mut state, mut outputInstructions
                )
            }
        }
        conditionRegister
    }

    private fun skipToEquals(_ tokens: Span<u64>, from start: usize, end: usize) -> usize {
        var i: usize = start
        for i < end limit end - i {
            if tokenKind(tokens[i]) == 47 { return i }
            i += 1
        }
        end
    }

    private fun lowerLetStatement(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at i: usize,
        end: usize,
        mut symbolKeys: Span<u64>,
        mut symbolRegisters: Span<u32>,
        mut state: Span<u32>,
        mut outputInstructions: Span<u64>
    ) -> usize {
        if i + 2 >= end { return end }
        let nameKey: u64 = AstToSsaIR.hashToken(src, tokens[i + 1])
        let equalsPosition: usize = AstToSsaIR.skipToEquals(tokens, from: i + 2, end: end)
        if equalsPosition + 1 >= end { return end }
        let symbolN: usize = state[3] as usize
        let reg: u32 = AstToSsaIR.lowerExpression(
            src, tokens, at: equalsPosition + 1, limitIndex: end, symbolKeys, symbolRegisters, symbolN: symbolN, mut state, mut outputInstructions
        )
        if symbolN < symbolKeys.count && symbolN < symbolRegisters.count {
            symbolKeys[symbolN] = nameKey
            symbolRegisters[symbolN] = reg
            state[3] = (symbolN + 1) as u32
        }
        state[2] as usize
    }

    /// Lowers the first function in tokenized `.al` source into packed `SsaIR` instructions.
    /// `state` is a 4-element scratch `Span<u32>` (`[inst_count, next_vreg, cursor, sym_count]`).
    /// Returns the number of `SsaIR` instructions written to `out_insts`.
    pub fun lowerFirstFun(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut symbolKeys: Span<u64>,
        mut symbolRegisters: Span<u32>,
        mut state: Span<u32>,
        mut outputInstructions: Span<u64>
    ) -> usize {
        if state.count < 4 { return 0 }
        state[0] = 0; state[1] = 0; state[2] = 0; state[3] = 0
        let bstart: usize = AstToSsaIR.findFirstBody(src, tokens)
        if bstart >= tokens.count { return 0 }
        let bend: usize = ModuleChecker.skipBalanced(tokens, start: bstart, openK: 33, closeK: 34)
        let lim: usize = bend > 0 ? bend - 1 : 0
        var i: usize = bstart + 1
        var lastRegister: u32 = 0
        for i < lim limit lim - i {
            let k: u8 = tokenKind(tokens[i])
            if k == 40 { i += 1; continue }
            if k == 11 || k == 12 {
                i = AstToSsaIR.lowerLetStatement(src, tokens, at: i, end: lim, mut symbolKeys, mut symbolRegisters, mut state, mut outputInstructions)
                continue
            }
            let expressionPosition: usize = k == 17 ? i + 1 : i
            lastRegister = AstToSsaIR.lowerExpression(
                src, tokens, at: expressionPosition, limitIndex: lim, symbolKeys, symbolRegisters, symbolN: state[3] as usize, mut state, mut outputInstructions
            )
            i = state[2] as usize
            if k == 17 { break }
        }
        let cnt: usize = state[0] as usize
        if cnt < outputInstructions.count && lastRegister < 4096 {
            outputInstructions[cnt] = SsaIR.pack(9, dst: 0, lhs: lastRegister, rhs: 0, imm20: 0)
            state[0] = (cnt + 1) as u32
        }
        state[0] as usize
    }
}

/// Top-level C-ABI bootstrap entry point: lower tokenized `.al` function directly into packed `SsaIR`.
pub fun al_lower_fn_to_ir(
    _ src: Span<u8>,
    _ tokens: Span<u64>,
    mut symbolKeys: Span<u64>,
    mut symbolRegisters: Span<u32>,
    mut state: Span<u32>,
    mut outputInstructions: Span<u64>
) -> usize {
    AstToSsaIR.lowerFirstFun(src, tokens, mut symbolKeys, mut symbolRegisters, mut state, mut outputInstructions)
}
