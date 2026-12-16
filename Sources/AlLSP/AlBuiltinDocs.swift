/// Comprehensive hover, completion, and signature-help documentation catalog for every language
/// keyword, primitive type, safety policy, effect, hardware intrinsic, and standard library API
/// exposed by `al` to IDE users.
public enum AlBuiltinDocs {
    public struct Entry: Sendable, Equatable {
        public let name: String
        public let owner: String?
        public let signature: String
        public let summary: String
        public let example: String?
        public let params: [String]

        public init(
            name: String,
            owner: String? = nil,
            signature: String,
            summary: String,
            example: String? = nil,
            params: [String] = []
        ) {
            self.name = name
            self.owner = owner
            self.signature = signature
            self.summary = summary
            self.example = example
            self.params = params
        }

        public var qualifiedName: String {
            if let owner { return "\(owner).\(name)" }
            return name
        }

        public var hoverMarkdown: String {
            var md = "```al\n\(signature)\n```\n\n\(summary)"
            if let example {
                md += "\n\n**Example**\n```al\n\(example)\n```"
            }
            return md
        }
    }

    public static func lookup(_ symbol: String, qualified: String? = nil) -> Entry? {
        if let qualified, let hit = byQualified[qualified] { return hit }
        return byQualified[symbol] ?? byName[symbol]
    }

    public static func members(of typeName: String) -> [Entry] {
        allEntries.filter { $0.owner == typeName }
    }

    public static let allEntries: [Entry] = languageEntries + primitiveEntries + sourceLoadedEntries

    private static let byQualified: [String: Entry] = Dictionary(
        allEntries.map { ($0.qualifiedName, $0) },
        uniquingKeysWith: { first, _ in first }
    )

    private static let byName: [String: Entry] = Dictionary(
        allEntries.filter { $0.owner == nil }.map { ($0.name, $0) },
        uniquingKeysWith: { first, _ in first }
    )

    static let languageEntries: [Entry] = [
        Entry(
            name: "mod",
            signature: "[draft|safe|proven|sealed] [seam] mod a.b.c",
            summary:
                "Declares the module path and verification policy. Multiple `.al` files may share the same `mod` header (`internal` visibility spans all files of the module).",
            example: "proven mod app.crypto"
        ),
        Entry(
            name: "use",
            signature: "use a.b.c",
            summary:
                "Imports non-`private` declarations from another module (such as `al.std.crypto.blake2b` or `al.std.platform.gpu.device`). Checked by `TLC.TarjanSCC` for import cycles.",
            example: "use al.std.platform.gpu.device"
        ),
        Entry(
            name: "proven",
            signature: "proven mod <path>",
            summary:
                "Module safety policy requiring `spec { ... }` contracts on every `pub` function and discharging all overflow, bounds, termination, and postcondition obligations with `FormalSAT`."
        ),
        Entry(
            name: "sealed",
            signature: "sealed mod <path>",
            summary:
                "Highest safety policy: requires `proven` proofs plus forbids `unsafe` effects and unverified FFI boundaries."
        ),
        Entry(
            name: "seam",
            signature: "seam mod <path>",
            summary:
                "Marks a module as a monomorphic 2-generation hot-reload seam (`SeamDispatchTable` with `MAP_JIT` patching, schema layout fingerprinting, and `--freeze` devirtualization)."
        ),
        Entry(
            name: "spec",
            signature: "spec { effects ...; requires ...; ensures ... }",
            summary:
                "Formal specification block checked at compile time by `AemiFormal.FormalSAT` (`QF_BV`). Pure `total` functions are the implicit default."
        ),
        Entry(
            name: "requires",
            signature: "requires <bool_expr>",
            summary: "Precondition assumed on entry to a function and verified at every call site by `FormalSAT`."
        ),
        Entry(
            name: "ensures",
            signature: "ensures <bool_expr>",
            summary:
                "Postcondition proven over `result` for all inputs satisfying `requires`. Proven upper bounds also emit LLVM `range` metadata."
        ),
        Entry(
            name: "limit",
            signature: "for <cond> limit <measure> { ... }",
            summary:
                "Loop termination variant proven strictly decreasing by `FormalSAT` (`loop_limit_decreases`), guaranteeing total termination."
        ),
        Entry(
            name: "effects",
            signature: "effects constant_time | alloc | div | io<Cap> | async | unsafe",
            summary:
                "Declares computational effects. `effects constant_time` automatically enables ARMv8.4 `PSTATE.DIT` + `csdb` barriers and restores hardware state before return."
        ),
        Entry(
            name: "constant_time",
            signature: "effects constant_time",
            summary:
                "Hardware timing-safety effect: emits Darwin `timingsafe_enable_if_supported()` (`PSTATE.DIT` bit 24) + ARM64 `csdb` on entry, forbids secret-dependent branches/indexing, and restores `PSTATE.DIT` on exit."
        ),
        Entry(
            name: "secret",
            signature: "secret <T>",
            summary:
                "Information-flow secrecy qualifier checked by `AlCheck`: prevents leaking secret values through branches, memory addresses, or public returns."
        ),
        Entry(
            name: "linear",
            signature: "linear struct <Name>",
            summary:
                "Affine/linear resource type that must be explicitly consumed (`move`) before scope exit and cannot be held across an `await` suspension point."
        ),
        Entry(
            name: "defer",
            signature: "defer [(on_error)] { ... }",
            summary:
                "Registers a cleanup block executed in strict LIFO order on scope exit (including early `return` and `throw`). `defer(on_error) { ... }` runs only when unwinding through a `throw`.",
            example: "let buf: MetalBuffer = try dev.newSharedBuffer(bytes: 16384)\ndefer { buf.release() }"
        ),
        Entry(
            name: "throws",
            signature: "fun f(...) throws(ErrorType) -> T",
            summary:
                "Zero-cost typed error declaration lowering to a tagged register aggregate `{ i8, T, ErrorType }` — zero stack-unwinding tables, zero heap allocation, works in `wasm32` and `no_std` kernels.",
            example: "pub fun open(path: Str) throws(IOError) -> File"
        ),
        Entry(
            name: "throw",
            signature: "throw <error_expr>",
            summary:
                "Exits the enclosing `throws(E)` function or jumps directly into an enclosing `do { ... } catch err { ... }` block after running active LIFO `defer` and `defer(on_error)` blocks."
        ),
        Entry(
            name: "try",
            signature: "try <throwing_expr>",
            summary:
                "Marks every call to a `throws(E)` function explicitly. Propagates errors to the enclosing `throws(E)` caller or `do { ... } catch` handler with zero overhead."
        ),
        Entry(
            name: "do",
            signature: "do { ... } catch err { ... }",
            summary:
                "Catches typed errors thrown inside the `do` block and binds the exact error enum/value to `err` inside `catch`."
        ),
        Entry(
            name: "catch",
            signature: "do { ... } catch err { ... }",
            summary:
                "Handles a typed error thrown from a `do` block; supports exhaustive `switch err { case ... }`."
        ),
        Entry(
            name: "async",
            signature: "async fun / async let x: T = expr / async test",
            summary:
                "Structured concurrency primitive. `async let x: T = expr` immediately spawns a POSIX `pthread` worker with stack-allocated captures and joins idempotently on `await x` returning typed `T`."
        ),
        Entry(
            name: "await",
            signature: "await <expr>",
            summary:
                "Suspends/joins an `async let` binding or cross-actor isolated call. Holding a linear `Lock`/`Permit` across `await` is rejected at compile time."
        ),
        Entry(
            name: "protocol",
            signature: "pub protocol <Name> { ... }",
            summary:
                "Type interface supporting inheritance and behavioral `spec` laws proven by `FormalSAT` on every conforming `struct` or `extend`."
        ),
        Entry(
            name: "session",
            signature: "pub session <Name> { ... }",
            summary:
                "Actor state-machine protocol proven unboundedly over all reachable states by `AemiFormal.Symbolic` IC3/PDR."
        ),
        Entry(
            name: "actor",
            signature: "[global] actor <Name> { ... }",
            summary:
                "Serialized concurrency domain backed by Darwin `os_unfair_lock` mailboxes. Methods default to actor-isolated unless marked `concurrent` or `nonisolated`."
        ),
        Entry(
            name: "extend",
            signature: "extend <Type>[: <Protocol>] { ... }",
            summary:
                "Adds methods or retroactive protocol conformances to an existing `struct` or `enum`."
        ),
        Entry(
            name: "suite",
            signature: "[serialized] suite \"Name\" { test \"...\" { ... } }",
            summary:
                "Native test suite compiled via LLVM `-O2` and executed in parallel on POSIX threads (or sequentially with `serialized`)."
        ),
        Entry(
            name: "test",
            signature: "[serialized] [async] [throws] test \"name\" [for x in [...]] { ... }",
            summary:
                "Inline or parameterized native test case returning `bool`. Run via `al test <file_or_dir>`."
        )
    ]
}
