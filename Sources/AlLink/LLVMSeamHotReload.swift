public import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import Foundation
internal import Synchronization

/// Content-addressed struct layout schema for hot-reload compatibility checking & `migrate` lenses.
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

    /// Extracts a deterministic content-addressed layout schema from a checked `al` module.
    public static func extract(from checked: CheckedModule) -> HotReloadSchema {
        var map: [String: StructLayoutDigest] = [:]
        var overall: UInt64 = 14_695_981_039_346_656_037
        for decl in checked.module.declarations {
            guard case .structDecl(let s) = decl else { continue }
            var fp: UInt64 = 14_695_981_039_346_656_037
            var fields: [(name: String, type: String)] = []
            for field in s.fields {
                let tyDesc = "\(field.type)"
                fields.append((field.name, tyDesc))
                for byte in "\(field.name):\(tyDesc);".utf8 {
                    fp = (fp ^ UInt64(byte)) &* 1_099_511_628_211
                }
            }
            map[s.name] = StructLayoutDigest(name: s.name, fields: fields, fingerprint: fp)
            overall = (overall ^ fp) &* 1_099_511_628_211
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

/// 2-generation monomorphic `seam` dispatch table backed by in-process LLVM 23 ORC LLJIT.
///
/// Keeps the previous generation live while atomically flipping the active slot (`0 <-> 1`),
/// and supports `freeze()` (`--freeze`) for zero-overhead direct monomorphic dispatch.
public final class SeamDispatchTable: @unchecked Sendable {
    public struct PatchReceipt: Sendable, Equatable {
        public let generation: Int
        public let patchMicros: UInt64
        public let compatibility: HotReloadSchema.Compatibility
    }

    private let activeGen = Atomic<Int>(0)
    private let frozen = Atomic<Bool>(false)
    private var sessions: [LLVMOrcSession?] = [nil, nil]
    private var slots: [[String: UnsafeMutableRawPointer]] = [[:], [:]]
    private var currentSchema: HotReloadSchema?

    public init() {}

    public var isFrozen: Bool { frozen.load(ordering: .acquiring) }
    public var generation: Int { activeGen.load(ordering: .acquiring) }

    /// Loads generation 0 or hot-patches into the next generation (`0 <-> 1`) via LLVM ORC LLJIT.
    /// Rejects patches after `freeze()`, or if schema changes lack `hasMigrateLens: true`.
    public func patch(
        checked: CheckedModule,
        hasMigrateLens: Bool = false
    ) throws(LinkError) -> PatchReceipt {
        guard !isFrozen else {
            throw LinkError("cannot hot-patch frozen seam table (--freeze active)")
        }
        let startNs = DispatchTime.now().uptimeNanoseconds
        let nextSchema = HotReloadSchema.extract(from: checked)
        let compat: HotReloadSchema.Compatibility =
            if let prev = currentSchema {
                HotReloadSchema.diff(old: prev, new: nextSchema)
            } else {
                .identical
            }
        if case .requiresMigrateLens(let changed) = compat,
            !AlLinkContracts.canApplySeamPatch(isFrozen: isFrozen, schemaChanged: true, hasMigrateLens: hasMigrateLens)
        {
            throw LinkError(
                "schema changed for \(changed.joined(separator: ", ")) — supply a verified migrate lens"
            )
        }

        let ir = LLVMEmitter.emit(checked)
        let session = try LLVMOrcSession(llvmIR: ir)
        let nextIdx = currentSchema == nil ? 0 : AlLinkContracts.nextSeamGenerationSlot(generation)
        var nextTable: [String: UnsafeMutableRawPointer] = [:]
        for decl in checked.module.declarations {
            if case .function(let fn) = decl, !fn.isNative {
                nextTable[fn.name] = try session.lookup(fn.name)
            }
        }
        sessions[nextIdx] = session
        slots[nextIdx] = nextTable
        currentSchema = nextSchema
        activeGen.store(nextIdx, ordering: .releasing)

        let elapsedUs = (DispatchTime.now().uptimeNanoseconds - startNs) / 1_000
        return PatchReceipt(generation: nextIdx, patchMicros: elapsedUs, compatibility: compat)
    }

    /// Freezes the seam table (`--freeze`), preventing further patches and exposing direct pointers.
    public func freeze() {
        frozen.store(true, ordering: .releasing)
    }

    /// Looks up the active monomorphic entry pointer for `symbol`.
    public func entryPointer(for symbol: String) -> UnsafeMutableRawPointer? {
        slots[generation][symbol]
    }

    public func callI32x3(_ symbol: String, _ a: Int32, _ b: Int32, _ c: Int32) throws(LinkError) -> Int32 {
        guard let ptr = entryPointer(for: symbol) else {
            throw LinkError("missing seam symbol '\(symbol)'")
        }
        typealias FnI32x3 = @convention(c) (Int32, Int32, Int32) -> Int32
        return unsafeBitCast(ptr, to: FnI32x3.self)(a, b, c)
    }
}
