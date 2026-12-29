/// `al` Tier-1 deterministic fuel-bounded bytecode VM for `macro name(...) -> Code` (`#macro(...)`) compile-time evaluation.
///
/// Side-effect-free, zero-I/O, zero-FFI stack bytecode VM with strict fuel cap (`<= 4096` steps) and
/// fail-closed division/overflow checks so compile-time `#macro(...)` evaluators can never diverge or escape the sandbox.
///
/// ```al
/// let prog: Span<u64> = [MacroSandboxVM.opLoadArg, 0, MacroSandboxVM.opPush, 2, MacroSandboxVM.opMul, MacroSandboxVM.opRet]
/// let args: Span<i64> = [21]
/// var out: Span<i64> = [0]
/// MacroSandboxVM.execute(prog, codeLen: prog.count, args, argCount: 1, maxSteps: 32, &out) && out[0] == 42
/// ```
proven mod al.std.meta.macro_vm

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Execution status returned by `MacroSandboxVM.evaluate`.
pub enum MacroEvalStatus: u32, Equatable, TextOutputStreamable, Sendable {
    /// Program executed `opRet` cleanly within its fuel budget (`0`).
    case ok = 0
    /// Program exhausted `maxSteps` fuel without reaching `opRet` (`1`).
    case fuelExhausted = 1
    /// Program trapped on division by zero, stack underflow/overflow, or invalid opcode (`2`).
    case trapped = 2
    /// Caller supplied invalid bytecode length or argument bounds (`3`).
    case invalidInput = 3

    /// `TextOutputStreamable`: streams `"ok"`, `"fuelExhausted"`, `"trapped"`, or `"invalidInput"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        switch self {
            case .ok { TextStreamFmt.writeText(to: &out, b"ok") }
            case .fuelExhausted { TextStreamFmt.writeText(to: &out, b"fuelExhausted") }
            case .trapped { TextStreamFmt.writeText(to: &out, b"trapped") }
            case .invalidInput { TextStreamFmt.writeText(to: &out, b"invalidInput") }
        }
    }

    /// Formats this status into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 20)
        _ = self.write(to: &s)
        s
    }
}

/// Structured fuel-accounted result returned by `MacroSandboxVM.evaluate` (`no_alloc`, `TextOutputStreamable`).
pub struct MacroEvalResult: Equatable, TextOutputStreamable, Sendable {
    /// Execution verdict (`ok`, `fuelExhausted`, `trapped`, `invalidInput`).
    pub let status: MacroEvalStatus
    /// Returned 64-bit integer value (`0` unless `status == .ok`).
    pub let value: i64
    /// Bytecode steps consumed during evaluation (`<= maxSteps`).
    pub let stepsUsed: usize
    /// Effective fuel cap enforced (`<= 4096`).
    pub let maxSteps: usize

    /// `true` iff evaluation succeeded via `opRet`.
    pub var isOk: bool { self.status == MacroEvalStatus.ok }

    /// `TextOutputStreamable`: streams `"MacroEvalResult(status=<s>, value=<v>, steps=<u>/<m>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"MacroEvalResult(status=")
            && self.status.write(to: &out)
            && TextStreamFmt.writeText(to: &out, b", value=")
            && TextStreamFmt.writeI64(to: &out, self.value)
            && TextStreamFmt.writeText(to: &out, b", steps=")
            && TextStreamFmt.writeU64(to: &out, self.stepsUsed as u64)
            && TextStreamFmt.writeByte(to: &out, '/')
            && TextStreamFmt.writeU64(to: &out, self.maxSteps as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this macro evaluation result into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 80)
        _ = self.write(to: &s)
        s
    }
}

/// Tier-1 deterministic fuel-bounded bytecode VM for `macro name(...) -> Code` compile-time evaluation.
pub struct MacroSandboxVM: Sendable {
    /// Opcode: push 64-bit integer immediate (`1`).
    pub static var opPush: u64 { 1 }
    /// Opcode: load macro argument slot (`2`).
    pub static var opLoadArg: u64 { 2 }
    /// Opcode: wrapping add (`3`).
    pub static var opAdd: u64 { 3 }
    /// Opcode: wrapping sub (`4`).
    pub static var opSub: u64 { 4 }
    /// Opcode: wrapping mul (`5`).
    pub static var opMul: u64 { 5 }
    /// Opcode: checked signed div (`6`).
    pub static var opDiv: u64 { 6 }
    /// Opcode: checked signed rem (`7`).
    pub static var opMod: u64 { 7 }
    /// Opcode: equality (`8`, pushes `1` or `0`).
    pub static var opEq: u64 { 8 }
    /// Opcode: signed less-than (`9`).
    pub static var opLt: u64 { 9 }
    /// Opcode: signed less-or-equal (`10`).
    pub static var opLe: u64 { 10 }
    /// Opcode: bitwise AND (`11`).
    pub static var opBitAnd: u64 { 11 }
    /// Opcode: bitwise OR (`12`).
    pub static var opBitOr: u64 { 12 }
    /// Opcode: bitwise XOR (`13`).
    pub static var opBitXor: u64 { 13 }
    /// Opcode: jump if top-of-stack == 0 (`16`).
    pub static var opJz: u64 { 16 }
    /// Opcode: unconditional jump (`17`).
    pub static var opJmp: u64 { 17 }
    /// Opcode: return top-of-stack (`19`).
    pub static var opRet: u64 { 19 }

    private static fun evalDivMod(isMod: bool, a: i64, b: i64, ok: inout Span<u8>) -> i64 {
        if b == 0 || (a == -9223372036854775807 -% 1 && b == -1) {
            ok[0] = 0
            return 0
        }
        isMod ? (a % b) : (a / b)
    }

    private static fun evalCmpOrBit(op: u64, a: i64, b: i64, ok: inout Span<u8>) -> i64 {
        switch op {
            case 8 { a == b ? 1 : 0 }
            case 9 { a < b ? 1 : 0 }
            case 10 { a <= b ? 1 : 0 }
            case 11 { a & b }
            case 12 { a | b }
            case 13 { a ^ b }
            default {
                ok[0] = 0
                0
            }
        }
    }

    private static fun evalBinOp(op: u64, a: i64, b: i64, ok: inout Span<u8>) -> i64 {
        switch op {
            case 3 { a +% b }
            case 4 { a -% b }
            case 5 { a *% b }
            case 6 { MacroSandboxVM.evalDivMod(isMod: false, a: a, b: b, &ok) }
            case 7 { MacroSandboxVM.evalDivMod(isMod: true, a: a, b: b, &ok) }
            default { MacroSandboxVM.evalCmpOrBit(op: op, a: a, b: b, &ok) }
        }
    }

    private static fun stepBinary(op: u64, stack: inout Span<i64>, sp: inout Span<usize>, okFlag: inout Span<u8>) -> bool {
        if sp[0] < 2 {
            return false
        }
        let b: i64 = stack[sp[0] -% 1]
        let a: i64 = stack[sp[0] -% 2]
        okFlag[0] = 1
        let res: i64 = MacroSandboxVM.evalBinOp(op: op, a: a, b: b, &okFlag)
        if okFlag[0] == 0 {
            return false
        }
        stack[sp[0] -% 2] = res
        sp[0] -%= 1
        true
    }

    private static fun stepControl(
        op: u64,
        _ code: Span<u64>,
        codeLen: usize,
        _ args: Span<i64>,
        argCount: usize,
        stack: inout Span<i64>,
        sp: inout Span<usize>,
        pc: inout Span<usize>
    ) -> bool {
        let p: usize = pc[0]
        if p >= codeLen {
            return false
        }
        let imm: u64 = code[p]
        pc[0] = p +% 1
        if op == 1 {
            if sp[0] >= 128 {
                return false
            }
            stack[sp[0]] = imm as i64
            sp[0] +%= 1
            return true
        }
        if op == 2 {
            let slot = imm as usize
            if sp[0] >= 128 || slot >= argCount {
                return false
            }
            stack[sp[0]] = args[slot]
            sp[0] +%= 1
            return true
        }
        if op == 17 {
            pc[0] = imm as usize
            return true
        }
        if sp[0] < 1 {
            return false
        }
        sp[0] -%= 1
        if stack[sp[0]] == 0 {
            pc[0] = imm as usize
        }
        true
    }

    private static fun isControlOp(_ op: u64) -> bool {
        op == 1 || op == 2 || op == 16 || op == 17
    }

    /// Executes `code[0..codeLen)` with arguments `args[0..argCount)` under strict fuel cap `maxSteps` (`<= 4096`).
    /// Returns `true` and writes result to `outResult[0]` on normal `opRet`, or `false` on fuel exhaustion / trap.
    pub static fun execute(
        _ code: Span<u64>,
        codeLen: usize,
        _ args: Span<i64>,
        argCount: usize,
        maxSteps: usize,
        outResult: inout Span<i64>
    ) -> bool {
        if codeLen > code.count || argCount > args.count || outResult.count < 1 {
            return false
        }
        let fuel: usize = maxSteps > 4096 ? 4096 : maxSteps
        var stack = Span<i64>(stack: 128)
        var sp: Span<usize> = [0]
        var pc: Span<usize> = [0]
        var okFlag: Span<u8> = [1]
        for _step in 0..fuel {
            if pc[0] >= codeLen {
                return false
            }
            let op: u64 = code[pc[0]]
            pc[0] +%= 1
            if op == 19 {
                if sp[0] < 1 {
                    return false
                }
                outResult[0] = stack[sp[0] -% 1]
                return true
            }
            let ok: bool = MacroSandboxVM.isControlOp(op)
            ? MacroSandboxVM.stepControl(op: op, code, codeLen: codeLen, args, argCount: argCount, &stack, &sp, &pc)
            : MacroSandboxVM.stepBinary(op: op, &stack, &sp, &okFlag)
            if !ok {
                return false
            }
        }
        false
    }

    /// Fuel-accounted structured evaluator returning `MacroEvalResult` (distinguishing `ok`, `trapped`, `fuelExhausted`, `invalidInput`).
    pub static fun evaluate(
        _ code: Span<u64>,
        codeLen: usize,
        _ args: Span<i64>,
        argCount: usize,
        maxSteps: usize
    ) -> MacroEvalResult {
        let fuel: usize = maxSteps > 4096 ? 4096 : maxSteps
        if codeLen > code.count || argCount > args.count {
            return MacroEvalResult(status: .invalidInput, value: 0, stepsUsed: 0, maxSteps: fuel)
        }
        var stack = Span<i64>(stack: 128)
        var sp: Span<usize> = [0]
        var pc: Span<usize> = [0]
        var okFlag: Span<u8> = [1]
        for step in 0..fuel {
            if pc[0] >= codeLen {
                return MacroEvalResult(status: .trapped, value: 0, stepsUsed: step, maxSteps: fuel)
            }
            let op: u64 = code[pc[0]]
            pc[0] +%= 1
            if op == 19 {
                if sp[0] < 1 { return MacroEvalResult(status: .trapped, value: 0, stepsUsed: step +% 1, maxSteps: fuel) }
                return MacroEvalResult(status: .ok, value: stack[sp[0] -% 1], stepsUsed: step +% 1, maxSteps: fuel)
            }
            let ok: bool = MacroSandboxVM.isControlOp(op)
                ? MacroSandboxVM.stepControl(op: op, code, codeLen: codeLen, args, argCount: argCount, &stack, &sp, &pc)
                : MacroSandboxVM.stepBinary(op: op, &stack, &sp, &okFlag)
            if !ok { return MacroEvalResult(status: .trapped, value: 0, stepsUsed: step +% 1, maxSteps: fuel) }
        }
        MacroEvalResult(status: .fuelExhausted, value: 0, stepsUsed: fuel, maxSteps: fuel)
    }
}

suite "std.meta.macro_vm — Tier-1 Deterministic MacroSandboxVM" {
    test "evaluates polynomial macro bytecode and rejects div-by-zero & fuel bombs" {
        let prog: Span<u64> = [
            MacroSandboxVM.opLoadArg, 0,
            MacroSandboxVM.opLoadArg, 1,
            MacroSandboxVM.opAdd,
            MacroSandboxVM.opPush, 2,
            MacroSandboxVM.opMul,
            MacroSandboxVM.opRet
        ]
        let args: Span<i64> = [15, 6]
        var res: Span<i64> = [0]
        let ok1: bool = MacroSandboxVM.execute(prog, codeLen: prog.count, args, argCount: 2, maxSteps: 64, &res)
        let bomb: Span<u64> = [MacroSandboxVM.opJmp, 0]
        let rejBomb: bool = !MacroSandboxVM.execute(bomb, codeLen: 2, args, argCount: 2, maxSteps: 32, &res)
        let div0: Span<u64> = [
            MacroSandboxVM.opPush, 10,
            MacroSandboxVM.opPush, 0,
            MacroSandboxVM.opDiv,
            MacroSandboxVM.opRet
        ]
        let rejDiv0: bool = !MacroSandboxVM.execute(div0, codeLen: 6, args, argCount: 2, maxSteps: 32, &res)
        expect(ok1)
        expect(res[0] == 42)
        expect(rejBomb)
        expect(rejDiv0)
    }
}
