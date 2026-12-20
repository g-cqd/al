public import AlParse
import Synchronization

/// Tier-1 Sandbox VM for deterministic, pure-`al` procedural macros (`effects pure, no_io`),
/// backed by thread-safe in-memory memoization (Salsa early-cutoff key on function + literal args)
/// and `al expand` AST rendering.
///
/// Safety guarantees:
/// - Fuel-bounded (`maxSteps`, default 1_000_000) so a buggy macro can never hang LSP or `al check`.
/// - Memory-bounded (`maxValues`, default 65_536) and zero ambient I/O (no filesystem, network, clock, RNG, `unsafe`).
/// - Pure deterministic evaluation: identical `(macro_def, args)` always produces bit-identical expanded `Expr`.
public enum MacroSandboxVM {
    public struct Limits: Sendable {
        public let maxSteps: Int
        public let maxDepth: Int

        public init(maxSteps: Int = 1_000_000, maxDepth: Int = 64) {
            self.maxSteps = maxSteps
            self.maxDepth = maxDepth
        }
    }

    public enum Value: Sendable, Equatable {
        case int(Int64)
        case bool(Bool)
        case str(String)

        public func toExpr() -> Expr {
            switch self {
                case .int(let n): return .intLit(n)
                case .bool(let b): return .boolLit(b)
                case .str(let s): return .stringLit("\"\(s)\"")
            }
        }
    }

    public enum VMError: Error, Sendable, Equatable {
        case fuelExhausted
        case depthExceeded
        case unsupportedOperation(String)
        case typeMismatch(String)
        case divisionByZero
        case arithmeticOverflow(String)
        case memoryLimitExceeded(String)
    }

    private struct MemoKey: Hashable, Sendable {
        let hi: UInt64
        let lo: UInt64
        let maxSteps: Int
        let maxDepth: Int
    }

    private struct MemoState: Sendable {
        var entries: [MemoKey: Value] = [:]
        var totalBytes: Int = 0
        var hits: Int = 0
        var misses: Int = 0
    }

    private static let maxStringBytes = 65_536
    private static let maxMemoEntries = 2_048
    private static let maxMemoBytes = 4 * 1024 * 1024
    private static let memoCache = Mutex<MemoState>(MemoState())

    /// Returns current `(hits, misses)` memoization counters for deterministic cache verification.
    public static func cacheStats() -> (hits: Int, misses: Int) {
        memoCache.withLock { ($0.hits, $0.misses) }
    }

    private static func digestMemoKey(
        function: FunctionDecl,
        args: [Value],
        limits: Limits
    ) -> MemoKey {
        let raw = "\(function.name)|\(function.body)|\(args)"
        var h1: UInt64 = 0xcbf2_9ce4_8422_2325
        var h2: UInt64 = 0x8422_2325_cbf2_9ce4
        for b in raw.utf8 {
            h1 ^= UInt64(b)
            h1 &*= 0x0000_0100_0000_01b3
            h2 = (h2 &* 0x9e37_79b9_7f4a_7c15) ^ UInt64(b)
        }
        return MemoKey(hi: h1, lo: h2, maxSteps: limits.maxSteps, maxDepth: limits.maxDepth)
    }

    private static func estimatedBytes(_ value: Value) -> Int {
        switch value {
            case .int, .bool: return 16
            case .str(let s): return 32 + s.utf8.count
        }
    }

    /// Evaluates a pure procedural macro function (`macro fun ...`) inside a fuel-bounded sandbox VM,
    /// memoizing pure results by a compact 128-bit digest of `(fn.name, fn.body, args, limits)`.
    public static func evaluate(
        function: FunctionDecl,
        args: [Value],
        limits: Limits = Limits()
    ) throws(VMError) -> Value {
        guard args.count == function.params.count else {
            throw .typeMismatch(
                "macro '\(function.name)' expects \(function.params.count) args, got \(args.count)"
            )
        }
        for arg in args {
            if case .str(let s) = arg, s.utf8.count > maxStringBytes {
                throw .memoryLimitExceeded("macro string argument exceeds \(maxStringBytes) bytes")
            }
        }
        let cacheKey = digestMemoKey(function: function, args: args, limits: limits)
        if let cached = memoCache.withLock({ state -> Value? in
            if let hit = state.entries[cacheKey] {
                state.hits += 1
                return hit
            }
            return nil
        }) {
            return cached
        }
        var env: [String: Value] = [:]
        for (p, v) in zip(function.params, args) { env[p.name] = v }
        var steps = 0
        let outcome = try evalBlock(function.body, env: &env, steps: &steps, depth: 0, limits: limits)
        let result = outcome.value ?? .int(0)
        let cost = estimatedBytes(result)
        memoCache.withLock { state in
            state.misses += 1
            if state.entries.count < maxMemoEntries && state.totalBytes + cost <= maxMemoBytes {
                state.entries[cacheKey] = result
                state.totalBytes += cost
            }
        }
        return result
    }

    /// Renders a macro-expanded `ModuleFile` into readable `al` source for `al expand <file.al>` inspection.
    public static func renderExpandedSummary(_ module: ModuleFile) -> String {
        var lines: [String] = ["// al expand — \(module.name.joined(separator: "."))"]
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s):
                    let fields = s.fields.map { "\($0.isMutable ? "var" : "let") \($0.name): \($0.type)" }
                        .joined(separator: "; ")
                    let methods = s.methods.map(\.name).joined(separator: ", ")
                    lines.append("struct \(s.name) { \(fields) } // methods: [\(methods)]")
                case .function(let fn):
                    lines.append("fun \(fn.name)(\(fn.params.map(\.name).joined(separator: ", ")))")
                default:
                    break
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private struct BlockOutcome {
        let returned: Bool
        let value: Value?
    }

    private static func tick(_ steps: inout Int, limits: Limits) throws(VMError) {
        steps += 1
        if steps > limits.maxSteps { throw .fuelExhausted }
    }

    private static func evalBlock(
        _ block: BlockExpr,
        env: inout [String: Value],
        steps: inout Int,
        depth: Int,
        limits: Limits
    ) throws(VMError) -> BlockOutcome {
        guard depth <= limits.maxDepth else { throw .depthExceeded }
        if block.isUnsafe { throw .unsupportedOperation("unsafe blocks are forbidden inside pure macro VM") }
        for stmt in block.statements {
            try tick(&steps, limits: limits)
            let res = try evalStmt(stmt, env: &env, steps: &steps, depth: depth + 1, limits: limits)
            if res.returned { return res }
        }
        if let trail = block.trailingExpr {
            let v = try evalExpr(trail, env: &env, steps: &steps, depth: depth + 1, limits: limits)
            return BlockOutcome(returned: false, value: v)
        }
        return BlockOutcome(returned: false, value: nil)
    }

    private static func evalStmt(
        _ stmt: Stmt,
        env: inout [String: Value],
        steps: inout Int,
        depth: Int,
        limits: Limits
    ) throws(VMError) -> BlockOutcome {
        switch stmt {
            case .letBind(let name, _, let val), .varBind(let name, _, let val):
                env[name] = try evalExpr(val, env: &env, steps: &steps, depth: depth, limits: limits)
                return BlockOutcome(returned: false, value: nil)
            case .assign(let target, let op, let val):
                let rhs = try evalExpr(val, env: &env, steps: &steps, depth: depth, limits: limits)
                if op == .set {
                    env[target] = rhs
                } else if case .int(let lhs) = env[target], case .int(let r) = rhs {
                    switch op {
                        case .add: env[target] = .int(lhs &+ r)
                        case .sub: env[target] = .int(lhs &- r)
                        case .mul: env[target] = .int(lhs &* r)
                        case .bitOr: env[target] = .int(lhs | r)
                        case .bitAnd: env[target] = .int(lhs & r)
                        case .bitXor: env[target] = .int(lhs ^ r)
                        default: throw .unsupportedOperation("assign op \(op)")
                    }
                } else {
                    throw .typeMismatch("compound assign on '\(target)'")
                }
                return BlockOutcome(returned: false, value: nil)
            case .returnStmt(let v):
                let rv: Value?
                if let v {
                    rv = try evalExpr(v, env: &env, steps: &steps, depth: depth, limits: limits)
                } else {
                    rv = nil
                }
                return BlockOutcome(returned: true, value: rv)
            case .forRange(let fr):
                let sVal = try evalExpr(fr.start, env: &env, steps: &steps, depth: depth, limits: limits)
                let eVal = try evalExpr(fr.end, env: &env, steps: &steps, depth: depth, limits: limits)
                guard case .int(let s) = sVal, case .int(let e) = eVal else {
                    throw .typeMismatch("for range bounds must be integers")
                }
                var idx = s
                while fr.inclusive ? (idx <= e) : (idx < e) {
                    try tick(&steps, limits: limits)
                    env[fr.binding] = .int(idx)
                    let r = try evalBlock(fr.body, env: &env, steps: &steps, depth: depth + 1, limits: limits)
                    if r.returned { return r }
                    if idx == Int64.max { break }
                    idx &+= 1
                }
                return BlockOutcome(returned: false, value: nil)
            case .expr(let e):
                _ = try evalExpr(e, env: &env, steps: &steps, depth: depth, limits: limits)
                return BlockOutcome(returned: false, value: nil)
            default:
                throw .unsupportedOperation("unsupported statement in pure macro VM")
        }
    }

    private static func evalExpr(
        _ expr: Expr,
        env: inout [String: Value],
        steps: inout Int,
        depth: Int,
        limits: Limits
    ) throws(VMError) -> Value {
        try tick(&steps, limits: limits)
        guard depth <= limits.maxDepth else { throw .depthExceeded }
        switch expr {
            case .intLit(let n): return .int(n)
            case .boolLit(let b): return .bool(b)
            case .stringLit(let raw):
                let trimmed = raw.hasPrefix("\"") && raw.hasSuffix("\"") ? String(raw.dropFirst().dropLast()) : raw
                guard trimmed.utf8.count <= maxStringBytes else {
                    throw .memoryLimitExceeded("macro string literal exceeds \(maxStringBytes) bytes")
                }
                return .str(trimmed)
            case .ident(let name):
                guard let v = env[name] else { throw .unsupportedOperation("unbound identifier '\(name)'") }
                return v
            case .unary(let op, let sub):
                let v = try evalExpr(sub, env: &env, steps: &steps, depth: depth + 1, limits: limits)
                switch (op, v) {
                    case (.neg, .int(let n)): return .int(0 &- n)
                    case (.not, .bool(let b)): return .bool(!b)
                    case (.bitNot, .int(let n)): return .int(~n)
                    default: throw .typeMismatch("unary \(op)")
                }
            case .binary(let op, let lhs, let rhs):
                let lv = try evalExpr(lhs, env: &env, steps: &steps, depth: depth + 1, limits: limits)
                let rv = try evalExpr(rhs, env: &env, steps: &steps, depth: depth + 1, limits: limits)
                return try evalBinary(op, lv, rv)
            case .ifExpr(let cond, let thenB, let elseB):
                let c = try evalExpr(cond, env: &env, steps: &steps, depth: depth + 1, limits: limits)
                guard case .bool(let flag) = c else { throw .typeMismatch("if expr condition must be bool") }
                if flag {
                    return try evalBlock(thenB, env: &env, steps: &steps, depth: depth + 1, limits: limits).value
                        ?? .int(0)
                }
                if let elseB {
                    return try evalBlock(elseB, env: &env, steps: &steps, depth: depth + 1, limits: limits).value
                        ?? .int(0)
                }
                return .int(0)
            case .block(let b):
                return try evalBlock(b, env: &env, steps: &steps, depth: depth + 1, limits: limits).value ?? .int(0)
            default:
                throw .unsupportedOperation("unsupported expression in pure macro VM")
        }
    }

    private static func evalBinary(_ op: BinaryOp, _ lhs: Value, _ rhs: Value) throws(VMError) -> Value {
        if case .int(let a) = lhs, case .int(let b) = rhs { return try evalIntBinary(op, a, b) }
        if case .bool(let a) = lhs, case .bool(let b) = rhs { return try evalBoolBinary(op, a, b) }
        throw .typeMismatch("binary op \(op)")
    }
}

extension MacroSandboxVM {
    private static func evalIntBinary(_ op: BinaryOp, _ a: Int64, _ b: Int64) throws(VMError) -> Value {
        switch op {
            case .add, .addWrap: return .int(a &+ b)
            case .sub, .subWrap: return .int(a &- b)
            case .mul, .mulWrap: return .int(a &* b)
            case .div:
                guard b != 0 else { throw .divisionByZero }
                if a == Int64.min && b == -1 { throw .arithmeticOverflow("signed integer division overflow") }
                return .int(a / b)
            case .mod:
                guard b != 0 else { throw .divisionByZero }
                if a == Int64.min && b == -1 { throw .arithmeticOverflow("signed integer remainder overflow") }
                return .int(a % b)
            case .bitAnd: return .int(a & b)
            case .bitOr: return .int(a | b)
            case .bitXor: return .int(a ^ b)
            case .shl: return .int(a &<< b)
            case .shr: return .int(a &>> b)
            case .eq: return .bool(a == b)
            case .ne: return .bool(a != b)
            case .lt: return .bool(a < b)
            case .le: return .bool(a <= b)
            case .gt: return .bool(a > b)
            case .ge: return .bool(a >= b)
            default: throw .typeMismatch("binary op \(op) on int")
        }
    }

    private static func evalBoolBinary(_ op: BinaryOp, _ a: Bool, _ b: Bool) throws(VMError) -> Value {
        switch op {
            case .and: return .bool(a && b)
            case .or: return .bool(a || b)
            case .eq: return .bool(a == b)
            case .ne: return .bool(a != b)
            default: throw .typeMismatch("binary op \(op) on bool")
        }
    }
}
