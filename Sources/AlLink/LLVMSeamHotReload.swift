public import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import Foundation
internal import Synchronization

/// Content-addressed layout schema for hot-reload compatibility checking & `migrate` lenses.
/// Covers `struct` (including `packed`/`linear`/`local` modifiers), `enum` (tag/rawType/payloads),
/// and `actor` state fields so any ABI-breaking change requires an explicit verified `migrate` lens.
public struct HotReloadSchema: Sendable, Equatable {
    public struct StructLayoutDigest: Sendable, Equatable {
        public let name: String
        public let fields: [(name: String, type: String)]
        public let fingerprint: UInt64

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.name == rhs.name && lhs.fingerprint == rhs.fingerprint
                && lhs.fields.count == rhs.fields.count
                && zip(lhs.fields, rhs.fields).allSatisfy { $0.name == $1.name && $0.type == $1.type }
        }
    }

    public enum Compatibility: Sendable, Equatable {
        case identical
        case requiresMigrateLens(changedStructs: [String])
    }

    public let structs: [String: StructLayoutDigest]
    public let overallFingerprint: UInt64

    private static func fnvMix(_ fp: UInt64, _ text: String) -> UInt64 {
        var h = fp
        for byte in text.utf8 { h = (h ^ UInt64(byte)) &* 1_099_511_628_211 }
        return h
    }

    /// Extracts a deterministic content-addressed layout schema from a checked `al` module.
    public static func extract(from checked: CheckedModule) -> HotReloadSchema {
        var map: [String: StructLayoutDigest] = [:]
        var overall: UInt64 = 14_695_981_039_346_656_037
        for decl in checked.module.declarations {
            switch decl {
                case .structDecl(let s):
                    var fp = fnvMix(
                        14_695_981_039_346_656_037,
                        "struct:\(s.name):packed=\(s.isPacked):linear=\(s.isLinear):local=\(s.isLocal);"
                    )
                    var fields: [(name: String, type: String)] = []
                    for field in s.fields {
                        let tyDesc = "\(field.type)"
                        fields.append((field.name, tyDesc))
                        fp = fnvMix(fp, "\(field.name):\(tyDesc);")
                    }
                    map[s.name] = StructLayoutDigest(name: s.name, fields: fields, fingerprint: fp)
                    overall = (overall ^ fp) &* 1_099_511_628_211
                case .enumDecl(let e):
                    var fp = fnvMix(
                        14_695_981_039_346_656_037,
                        "enum:\(e.name):packed=\(e.isPacked):linear=\(e.isLinear):raw=\(e.rawType.map { "\($0)" } ?? "none");"
                    )
                    var cases: [(name: String, type: String)] = []
                    for c in e.cases {
                        let payDesc = c.payload.map { "\($0.label ?? "_"):\($0.type)" }.joined(separator: ",")
                        let rawDesc = c.rawValue.map { "\($0)" } ?? ""
                        let desc = "\(payDesc)|raw=\(rawDesc)"
                        cases.append((c.name, desc))
                        fp = fnvMix(fp, "\(c.name)(\(desc));")
                    }
                    map["enum.\(e.name)"] = StructLayoutDigest(name: e.name, fields: cases, fingerprint: fp)
                    overall = (overall ^ fp) &* 1_099_511_628_211
                case .actorDecl(let a):
                    var fp = fnvMix(14_695_981_039_346_656_037, "actor:\(a.name);")
                    var fields: [(name: String, type: String)] = []
                    for field in a.fields {
                        let tyDesc = "\(field.type)"
                        fields.append((field.name, tyDesc))
                        fp = fnvMix(fp, "\(field.name):\(tyDesc);")
                    }
                    map["actor.\(a.name)"] = StructLayoutDigest(name: a.name, fields: fields, fingerprint: fp)
                    overall = (overall ^ fp) &* 1_099_511_628_211
                default:
                    continue
            }
        }
        return HotReloadSchema(structs: map, overallFingerprint: overall)
    }

    /// Compares two schemas to decide if a zero-copy hot swap is safe or a `migrate` lens is required.
    public static func diff(old: HotReloadSchema, new: HotReloadSchema) -> Compatibility {
        if old.overallFingerprint == new.overallFingerprint, old.structs == new.structs {
            return .identical
        }
        var changed: [String] = []
        let allNames = Set(old.structs.keys).union(new.structs.keys).sorted()
        for name in allNames where old.structs[name] != new.structs[name] {
            changed.append(name)
        }
        return changed.isEmpty ? .identical : .requiresMigrateLens(changedStructs: changed)
    }
}

/// Synchronized monomorphic `seam` dispatch table backed by in-process LLVM 23 ORC LLJIT.
///
/// Security (RT-9 C-5 hardened):
/// - Protects `slots`, `sessions`, and `currentSchema` with `Synchronization.Mutex` (zero Swift COW race).
/// - Retains retired `LLVMOrcSession` JIT executable pages in `retiredSessions` for the table's lifetime
///   so concurrent callers executing an older generation pointer NEVER hit unmapped-code UAF (`SIGSEGV`)!
public final class SeamDispatchTable: Sendable {
    public struct PatchReceipt: Sendable, Equatable {
        public let generation: Int
        public let patchMicros: UInt64
        public let compatibility: HotReloadSchema.Compatibility
    }

    private struct TableState: @unchecked Sendable {
        var activeGen: Int = 0
        var frozen: Bool = false
        var sessions: [LLVMOrcSession?] = [nil, nil]
        var retiredSessions: [LLVMOrcSession] = []
        var slots: [[String: UnsafeMutableRawPointer]] = [[:], [:]]
        var currentSchema: HotReloadSchema?
    }

    private let state = Mutex<TableState>(TableState())

    public init() {}

    public var isFrozen: Bool { state.withLock { $0.frozen } }
    public var generation: Int { state.withLock { $0.activeGen } }

    /// Loads generation 0 or hot-patches into the next generation (`0 <-> 1`) via LLVM ORC LLJIT.
    /// Rejects patches after `freeze()`, or if schema changes lack `hasMigrateLens: true`.
    public func patch(
        checked: CheckedModule,
        hasMigrateLens: Bool = false
    ) throws(LinkError) -> PatchReceipt {
        let startNs = DispatchTime.now().uptimeNanoseconds
        let nextSchema = HotReloadSchema.extract(from: checked)

        let preCheck = try state.withLock {
            st throws(LinkError) -> (compat: HotReloadSchema.Compatibility, isFirst: Bool, curGen: Int) in
            guard !st.frozen else {
                throw LinkError("cannot hot-patch frozen seam table (--freeze active)")
            }
            let compat: HotReloadSchema.Compatibility =
                if let prev = st.currentSchema {
                    HotReloadSchema.diff(old: prev, new: nextSchema)
                } else {
                    .identical
                }
            if case .requiresMigrateLens(let changed) = compat,
                !AlLinkContracts.canApplySeamPatch(
                    isFrozen: st.frozen,
                    schemaChanged: true,
                    hasMigrateLens: hasMigrateLens
                )
            {
                throw LinkError(
                    "schema changed for \(changed.joined(separator: ", ")) — supply a verified migrate lens"
                )
            }
            return (compat, st.currentSchema == nil, st.activeGen)
        }

        let ir = LLVMEmitter.emit(checked)
        let session = try LLVMOrcSession(llvmIR: ir)
        var nextTable: [String: UnsafeMutableRawPointer] = [:]
        for decl in checked.module.declarations {
            if case .function(let fn) = decl, !fn.isNative {
                nextTable[fn.name] = try session.lookup(fn.name)
            }
        }

        let nextIdx = try state.withLock { st throws(LinkError) -> Int in
            guard !st.frozen else {
                throw LinkError("cannot hot-patch frozen seam table (--freeze active)")
            }
            let idx = preCheck.isFirst ? 0 : AlLinkContracts.nextSeamGenerationSlot(st.activeGen)
            // Retain the replaced JIT session so in-flight callers on previous-generation pointers never UAF!
            if let displaced = st.sessions[idx] {
                st.retiredSessions.append(displaced)
            }
            st.sessions[idx] = session
            st.slots[idx] = nextTable
            st.currentSchema = nextSchema
            st.activeGen = idx
            return idx
        }

        let elapsedUs = (DispatchTime.now().uptimeNanoseconds - startNs) / 1_000
        return PatchReceipt(generation: nextIdx, patchMicros: elapsedUs, compatibility: preCheck.compat)
    }

    /// Freezes the seam table (`--freeze`), preventing further patches and exposing direct pointers.
    public func freeze() {
        state.withLock { $0.frozen = true }
    }

    /// Looks up the active monomorphic entry pointer for `symbol`.
    public func entryPointer(for symbol: String) -> UnsafeMutableRawPointer? {
        state.withLock { st in st.slots[st.activeGen][symbol] }
    }

    public func callI32x3(_ symbol: String, _ a: Int32, _ b: Int32, _ c: Int32) throws(LinkError) -> Int32 {
        guard let ptr = entryPointer(for: symbol) else {
            throw LinkError("missing seam symbol '\(symbol)'")
        }
        typealias FnI32x3 = @convention(c) (Int32, Int32, Int32) -> Int32
        return unsafeBitCast(ptr, to: FnI32x3.self)(a, b, c)
    }
}
