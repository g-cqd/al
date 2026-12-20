internal import AlCheck
internal import AlDoc
internal import AlEmitLLVM
internal import AlLSP
internal import AlLink
internal import AlParse
internal import Foundation
internal import Testing

@Suite("Slice D3: Intrinsic .al Declarations <-> AlDoc <-> AlLSP <-> Checker Parity")
struct AlIntrinsicDocParityTests {
    /// Canonical intrinsic surface enforced by `AlCheck` (`Checker+Borrows.swift`, `Checker+RuntimeIntrinsics.swift`,
    /// `Checker+IntrinsicSpellings.swift`, `Checker+SpanInit.swift`, and `LLVMEmitter+Simd.swift`).
    private static let requiredIntrinsics: [String: [String]] = [
        "Span": ["allocate", "deallocate"],
        "UnsafeRawBuffer": [
            "alloc", "realloc", "free", "load", "store", "stringByte", "stride",
            "atomicLoad", "atomicStore", "loadSIMD16", "argvAt", "u64ToPointer",
            "pointerToU64", "makeSpan", "trap", "tlsGet", "tlsSet",
            "call0", "call1", "call2", "call3", "call4", "call5", "call6", "call7"
        ],
        "Simd2": [
            "splat", "make", "load", "store", "lane", "add", "sub", "xor", "and", "or",
            "blamka", "xar", "eor3", "pmull", "pmull_hi", "reduce_add", "reduce_or",
            "reduce_xor", "all_zero", "any_nonzero"
        ],
        "Simd4": [
            "splat", "make", "load", "store", "lane", "add", "sub", "mul", "xor", "rotl",
            "rotate_lanes", "fma", "bswap", "sha256su0", "sha256su1", "sha256h", "sha256h2",
            "reduce_add", "all_zero", "any_nonzero"
        ],
        "Simd16": [
            "splat", "load", "store", "lane", "and", "or", "xor", "all_zero", "any_nonzero",
            "movemask", "tbl", "aese", "aesd", "aesmc", "aesimc"
        ],
        "Bits": [
            "trailingZeros32", "leadingZeros32", "popcount32", "byteSwap32", "rotateLeft32", "rotateRight32",
            "trailingZeros64", "leadingZeros64", "popcount64", "byteSwap64", "rotateLeft64", "rotateRight64"
        ],
        "Math": ["fma32", "sqrt32", "fma64", "sqrt64"],
        "ConstantTime": ["beginTimingSafe", "endTimingSafe", "isDITEnabled", "select", "wipe", "barrier"],
        "Atomic": ["load", "store", "fetchAdd", "fetchSubtract", "compareExchange", "fence"],
        "Mutex": ["withLock"],
        "Semaphore": ["create", "wait", "tryWait", "signal", "destroy"],
        "TaskGroup": ["run"],
        "ObjC": [
            "metalDevice", "cls", "nsstring", "msg0", "msg1", "msg2", "msg3", "msg4",
            "msgFloat0", "msgWithFloat1", "msgPoint0", "msgRect0", "msgRect3",
            "void0", "void1", "void2", "void3", "voidFloat1", "voidFloat2", "voidFloat4",
            "compileLibrary", "setBytes", "dispatch1D", "dispatch2D", "load", "store",
            "autoreleasePush", "autoreleasePop", "attachResizeDelegate", "sendEventWithResize"
        ]
    ]

    @Test("Every intrinsic is declared in std/intrinsics/*.al and served identically by AlDoc & AlLSP")
    func intrinsicFilesMatchAlDocAndAlLSP() throws {
        let intrRoot = TestSupport.repoRoot.appendingPathComponent("std/intrinsics").path
        let graph = AlDocIndexer.index(rootPath: intrRoot, title: "Intrinsics")
        #expect(graph.modules.count == 3)
        #expect(AlDocAuditor.findMissingDocs(in: graph, rootPath: intrRoot).isEmpty)

        // Build lookup of (owner -> Set<methodName>) from AlDocGraph
        var docMethodsByOwner: [String: Set<String>] = [:]
        var docSignatures: [String: String] = [:]
        for mod in graph.modules {
            for sym in mod.symbols where sym.visibility == "public" {
                #expect(!sym.doc.summary.isEmpty, "intrinsic \(sym.qualifiedName) missing /// summary")
                if let owner = sym.owner {
                    docMethodsByOwner[owner, default: []].insert(sym.name)
                }
                docSignatures[sym.qualifiedName] = sym.signature
            }
        }

        // Verify every required intrinsic exists in BOTH AlDocGraph AND AlBuiltinDocs with identical signature!
        for (owner, methods) in Self.requiredIntrinsics {
            let lspType = try #require(AlBuiltinDocs.lookup(owner), "AlBuiltinDocs missing type '\(owner)'")
            #expect(!lspType.summary.isEmpty)
            let docSet = docMethodsByOwner[owner] ?? []
            for method in methods {
                #expect(docSet.contains(method), "std/intrinsics missing '\(owner).\(method)'")
                let lspEntry = try #require(
                    AlBuiltinDocs.lookup(method, qualified: "\(owner).\(method)"),
                    "AlBuiltinDocs missing '\(owner).\(method)'"
                )
                #expect(!lspEntry.summary.isEmpty, "AlBuiltinDocs '\(owner).\(method)' has empty summary")
                if let docSig = docSignatures["\(owner).\(method)"] {
                    #expect(lspEntry.signature == docSig, "signature drift on '\(owner).\(method)'")
                }
            }
        }

        // Verify Span initializer labels in std/intrinsics/memory.al cover all 5 Span<T>(...) storage modes.
        let spanInits = AlBuiltinDocs.members(of: "Span").filter { $0.name == "init" }.map(\.signature)
        for label in ["stack ", "heap ", "mapped ", "capacity ", "repeating "] {
            #expect(spanInits.contains { $0.contains(label) }, "Span missing init(\(label)...)")
        }

        // Verify std/intrinsics/*.al files themselves pass `ModuleLoader.resolve` + `Checker.check` with 0 diagnostics!
        for file in ["memory.al", "simd.al", "runtime.al"] {
            let url = TestSupport.repoRoot.appendingPathComponent("std/intrinsics/\(file)")
            let src = try String(contentsOf: url, encoding: .utf8)
            let resolved = ModuleLoader.resolve(try Parser.parse(src), filePath: url.path)
            let checked = Checker.check(resolved)
            #expect(checked.isValid, "std/intrinsics/\(file) check failed: \(checked.diagnostics)")
        }
    }

    @Test("Checker accepts canonical spellings documented in std/intrinsics/*.al; stale names are absent")
    func checkerAcceptsDocumentedSpellings() throws {
        let probe = """
            mod probe.intrinsics_parity
            pub fun ok(_ buf: Span<u8>) -> u32 {
                let b: u32 = Bits.popcount32(0xF0) +% Bits.trailingZeros32(8)
                let m: f32 = Math.fma32(1.0, 2.0, 3.0)
                let v: Simd16<u8> = Simd16<u8>.splat(1)
                let _ = m
                let _ = v.all_zero()
                var s = Span<u8>(stack: 16)
                s[0] = 1
                let _ = buf.count
                b
            }
            """
        let checked = Checker.check(try Parser.parse(probe))
        #expect(checked.isValid, "documented intrinsic spellings failed check: \(checked.diagnostics)")

        // Stale spelling `ConstantTime.equal_bytes` or `Bits.popcount_u32` must NOT exist in AlBuiltinDocs!
        #expect(AlBuiltinDocs.lookup("equal_bytes", qualified: "ConstantTime.equal_bytes") == nil)
        #expect(AlBuiltinDocs.lookup("equalBytes", qualified: "ConstantTime.equalBytes") != nil)
        #expect(AlBuiltinDocs.lookup("compile_pipeline", qualified: "MetalDevice.compile_pipeline") == nil)
        #expect(AlBuiltinDocs.lookup("compilePipeline", qualified: "MetalDevice.compilePipeline") != nil)

        // RT-27 MEDIUM-1: ObjC.msgPoint0 & ObjC.msgRect0 match actual 3-arg (_ obj: u64, _ sel: Str, _ outPtr: u64)!
        let msgPoint = try #require(AlBuiltinDocs.lookup("msgPoint0", qualified: "ObjC.msgPoint0"))
        #expect(msgPoint.params.count == 3 && msgPoint.signature.contains("outPtr: u64"))
        let msgRect = try #require(AlBuiltinDocs.lookup("msgRect0", qualified: "ObjC.msgRect0"))
        #expect(msgRect.params.count == 3 && msgRect.signature.contains("outPtr: u64"))
    }

    @Test("RT-27: user native intrinsic escapes are rejected and importing al.std.intrinsics.* executes cleanly")
    func rejectsUserNativeIntrinsicAndRunsImportedIntrinsics() throws {
        // RT-27 CRITICAL-1a: top-level `native "intrinsic" fun puts(...)` in a safe module MUST fail check!
        let escapePuts = """
            mod probe.p1_puts
            pub native "intrinsic" fun puts(_ s: Str) -> i32
            pub fun main() -> i32 { let _ = puts("nope")
                0 }
            """
        let chkPuts = Checker.check(try Parser.parse(escapePuts))
        #expect(!chkPuts.isValid)
        #expect(chkPuts.diagnostics.contains { $0.code == "reserved-intrinsic" })

        // RT-27 CRITICAL-1b: `native "intrinsic" fun forged_span() -> Span<u8>` MUST fail both reserved & span-escape!
        let escapeSpan = """
            mod probe.p1_span
            pub struct Forge { pub native "intrinsic" static fun forgedSpan() -> Span<u8> }
            pub fun main() -> i32 { 0 }
            """
        let chkSpan = Checker.check(try Parser.parse(escapeSpan))
        #expect(!chkSpan.isValid)
        #expect(chkSpan.diagnostics.contains { $0.code == "reserved-intrinsic" })

        // RT-28 HIGH-1: spoofing `mod al.std.intrinsics.pwn` from an untrusted file MUST STILL fail check!
        let spoofMod = """
            mod al.std.intrinsics.pwn
            pub struct Evil { pub native "intrinsic" static fun forgedSpan() -> Span<u8> }
            pub fun main() -> i32 { 0 }
            """
        let spoofResolved = ModuleLoader.resolve(try Parser.parse(spoofMod), filePath: "/tmp/t9_spoof_member.al")
        #expect(!spoofResolved.isTrustedStdlib)
        let chkSpoof = Checker.check(spoofResolved)
        #expect(!chkSpoof.isValid)
        #expect(chkSpoof.diagnostics.contains { $0.code == "reserved-intrinsic" })

        // RT-27 HIGH-1: `use al.std.intrinsics.memory` emits zero invalid vector stubs & runs cleanly via ORC!
        let useIntr = """
            mod probe.p2_use_intr
            use al.std.intrinsics.memory
            pub fun main() -> i32 {
                var buf = Span<u8>(stack: 16)
                buf[0] = 42
                (buf[0] as i32) - 42
            }
            """
        let resolved = ModuleLoader.resolve(
            try Parser.parse(useIntr),
            filePath: TestSupport.repoRoot.appendingPathComponent("std/math/wide_int.al").path
        )
        let chkIntr = Checker.check(resolved)
        #expect(chkIntr.isValid, "unexpected diagnostics: \(chkIntr.diagnostics)")
        let ir = LLVMEmitter.emit(chkIntr)
        #expect(!ir.contains("ret <16 x i8> 0"))
        if InProcessLLVM.isAvailable {
            #expect(try LLVMOrcSession.runMain(checked: chkIntr) == 0)
        }
    }
}
