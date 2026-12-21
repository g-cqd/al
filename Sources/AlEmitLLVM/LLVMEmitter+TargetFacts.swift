public import AlCheck
public import AlParse

extension LLVMEmitter.TargetPlatform {
    /// Converts this `TargetPlatform` to `TargetFacts` with an optional deployment-target override.
    public func toTargetFacts(
        minimumOS: TargetFacts.OSVersion? = nil,
        isDebug: Bool = false
    ) -> TargetFacts {
        switch self {
            case .darwinArm64:
                return TargetFacts(
                    os: .macOS,
                    arch: .arm64,
                    environment: .device,
                    minimumOS: minimumOS,
                    isDebug: isDebug
                )
            case .iosArm64:
                return TargetFacts(
                    os: .iOS,
                    arch: .arm64,
                    environment: .device,
                    minimumOS: minimumOS,
                    isDebug: isDebug
                )
            case .iosArm64Simulator:
                return TargetFacts(
                    os: .iOS,
                    arch: .arm64,
                    environment: .simulator,
                    minimumOS: minimumOS,
                    isDebug: isDebug
                )
            case .linuxX86_64:
                return TargetFacts(
                    os: .linux,
                    arch: .x86_64,
                    environment: .device,
                    minimumOS: minimumOS,
                    isDebug: isDebug
                )
            case .linuxArm64:
                return TargetFacts(
                    os: .linux,
                    arch: .arm64,
                    environment: .device,
                    minimumOS: minimumOS,
                    isDebug: isDebug
                )
            case .wasm32:
                return TargetFacts(
                    os: .wasm,
                    arch: .wasm32,
                    environment: .device,
                    minimumOS: minimumOS,
                    isDebug: isDebug
                )
        }
    }

    /// Maps a `TargetFacts` value back to the nearest Lane-2 `TargetPlatform`.
    public static func from(_ facts: TargetFacts) -> LLVMEmitter.TargetPlatform {
        switch facts.os {
            case .macOS: return .darwinArm64
            case .iOS: return facts.environment == .simulator ? .iosArm64Simulator : .iosArm64
            case .linux: return facts.arch == .arm64 ? .linuxArm64 : .linuxX86_64
            case .wasm: return .wasm32
        }
    }
}

extension LLVMEmitter {
    /// Target-aware emission backstop error (Rule 8 / S3).
    public struct TargetMismatchError: Error, Sendable, Equatable, CustomStringConvertible {
        public let message: String
        public var description: String { message }
    }

    /// Emits LLVM IR only after verifying `checked` was type-checked for `platform` (Rule 8 / S3 backstop).
    public static func emitChecked(
        _ checked: CheckedModule,
        externalSignatures: [String: FunctionSignature] = [:],
        platform: TargetPlatform = .host,
        minimumOS: TargetFacts.OSVersion? = nil,
        weakNativeFunctions: Set<String> = [],
        debugSourcePath: String? = nil,
        sanitizeThread: Bool = false
    ) throws(TargetMismatchError) -> String {
        if let mismatch = checked.targetMismatch(with: platform.toTargetFacts(minimumOS: minimumOS)) {
            throw TargetMismatchError(message: mismatch)
        }
        return emit(
            checked,
            externalSignatures: externalSignatures,
            platform: platform,
            minimumOS: minimumOS,
            weakNativeFunctions: weakNativeFunctions,
            debugSourcePath: debugSourcePath,
            sanitizeThread: sanitizeThread
        )
    }

    /// Runtime OS version helper backing `OS.version` (Slice S5):
    /// On Darwin, calls `sysctlbyname("kern.osproductversion", ...)` once, parses `major.minor.patch`
    /// into a 48-bit monotonic `u64` `(major << 32) | (minor << 16) | patch`, and caches it in an
    /// atomic global (`@__al_os_ver_cache`) with zero heap allocation and zero Foundation dependency.
    /// On Linux, returns `0`.
    public static func emitOSVersionRuntimeIR(
        platform: TargetPlatform,
        sanitizeThread: Bool = false
    ) -> String {
        let base = platform.isLinux ? linuxOSVersionRuntimeIR : darwinOSVersionRuntimeIR
        guard sanitizeThread else { return base }
        return base.replacing(
            "@__al_os_version_packed() nounwind {",
            with: "@__al_os_version_packed() nounwind sanitize_thread {"
        )
    }

    private static let linuxOSVersionRuntimeIR: String = """
        define internal i64 @__al_os_version_packed() nounwind {
        entry:
          ret i64 0
        }

        """

    private static let darwinOSVersionRuntimeIR: String = """
        @__al_os_ver_cache = internal global i64 0, align 8
        @__al_os_ver_key = private unnamed_addr constant [22 x i8] c"kern.osproductversion\\00", align 1
        declare i32 @sysctlbyname(ptr, ptr, ptr, ptr, i64) nounwind

        define internal i64 @__al_os_version_packed() nounwind {
        entry:
          %cached = load atomic i64, ptr @__al_os_ver_cache acquire, align 8
          %has = icmp ne i64 %cached, 0
          br i1 %has, label %ret_cached, label %query
        ret_cached:
          ret i64 %cached
        query:
          %buf = alloca [64 x i8], align 1
          %len = alloca i64, align 8
          store i64 63, ptr %len, align 8
          %rc = call i32 @sysctlbyname(ptr @__al_os_ver_key, ptr %buf, ptr %len, ptr null, i64 0)
          %ok = icmp eq i32 %rc, 0
          br i1 %ok, label %init_parse, label %fail
        fail:
          ret i64 0
        init_parse:
          %nraw = load i64, ptr %len, align 8
          %nclamped = icmp ugt i64 %nraw, 63
          %n = select i1 %nclamped, i64 63, i64 %nraw
          br label %loop
        loop:
          %idx = phi i64 [ 0, %init_parse ], [ %idx_next, %step ]
          %comp = phi i32 [ 0, %init_parse ], [ %comp_next, %step ]
          %cur = phi i64 [ 0, %init_parse ], [ %cur_next, %step ]
          %maj = phi i64 [ 0, %init_parse ], [ %maj_next, %step ]
          %min = phi i64 [ 0, %init_parse ], [ %min_next, %step ]
          %pat = phi i64 [ 0, %init_parse ], [ %pat_next, %step ]
          %done = icmp uge i64 %idx, %n
          br i1 %done, label %finish, label %body
        body:
          %p = getelementptr inbounds [64 x i8], ptr %buf, i64 0, i64 %idx
          %ch = load i8, ptr %p, align 1
          %is_nul = icmp eq i8 %ch, 0
          br i1 %is_nul, label %finish, label %check_dot
        check_dot:
          %is_dot = icmp eq i8 %ch, 46
          br i1 %is_dot, label %on_dot, label %check_digit
        on_dot:
          %clamped_d = icmp ugt i64 %cur, 65535
          %val_d = select i1 %clamped_d, i64 65535, i64 %cur
          %is_c0 = icmp eq i32 %comp, 0
          %is_c1 = icmp eq i32 %comp, 1
          %maj_d = select i1 %is_c0, i64 %val_d, i64 %maj
          %min_d = select i1 %is_c1, i64 %val_d, i64 %min
          %comp_d = add i32 %comp, 1
          br label %step
        check_digit:
          %ge0 = icmp uge i8 %ch, 48
          %le9 = icmp ule i8 %ch, 57
          %is_dig = and i1 %ge0, %le9
          br i1 %is_dig, label %on_digit, label %finish
        on_digit:
          %sub = sub i8 %ch, 48
          %dig = zext i8 %sub to i64
          %mul10 = mul i64 %cur, 10
          %acc = add i64 %mul10, %dig
          br label %step
        step:
          %comp_next = phi i32 [ %comp_d, %on_dot ], [ %comp, %on_digit ]
          %cur_next = phi i64 [ 0, %on_dot ], [ %acc, %on_digit ]
          %maj_next = phi i64 [ %maj_d, %on_dot ], [ %maj, %on_digit ]
          %min_next = phi i64 [ %min_d, %on_dot ], [ %min, %on_digit ]
          %pat_next = phi i64 [ %pat, %on_dot ], [ %pat, %on_digit ]
          %idx_next = add i64 %idx, 1
          br label %loop
        finish:
          %clamped_f = icmp ugt i64 %cur, 65535
          %val_f = select i1 %clamped_f, i64 65535, i64 %cur
          %f_c0 = icmp eq i32 %comp, 0
          %f_c1 = icmp eq i32 %comp, 1
          %f_c2 = icmp eq i32 %comp, 2
          %maj_f = select i1 %f_c0, i64 %val_f, i64 %maj
          %min_f = select i1 %f_c1, i64 %val_f, i64 %min
          %pat_f = select i1 %f_c2, i64 %val_f, i64 %pat
          %maj_sh = shl i64 %maj_f, 32
          %min_sh = shl i64 %min_f, 16
          %p1 = or i64 %maj_sh, %min_sh
          %packed = or i64 %p1, %pat_f
          store atomic i64 %packed, ptr @__al_os_ver_cache release, align 8
          ret i64 %packed
        }

        """

    /// Returns per-function LLVM attribute-group refs (`#86`/`#87`/`#88`) when an ARM64 function emits
    /// `@llvm.aarch64.crypto.{aes,sha256,eor3u,xar}` intrinsics, so generic ARM64 JIT/AOT targets
    /// (including `macos-26` CI VMs and Linux ARM64) lower them without `Cannot select` fatal errors.
    static func arm64CryptoFeatureAttrRefs(platform: TargetPlatform, into ir: inout IRBuilder) -> String {
        guard isArm64Platform(platform) else { return "" }
        var refs = ""
        if ir.lines.contains(where: {
            $0.contains("@llvm.aarch64.crypto.aes") || $0.contains("@llvm.aarch64.neon.pmull64")
        }) {
            ir.runtime.needsArm64AesFeature = true
            refs += " #86"
        }
        if ir.lines.contains(where: { $0.contains("@llvm.aarch64.crypto.sha256") }) {
            ir.runtime.needsArm64Sha2Feature = true
            refs += " #87"
        }
        if ir.lines.contains(where: {
            $0.contains("@llvm.aarch64.crypto.eor3u") || $0.contains("@llvm.aarch64.crypto.xar")
        }) {
            ir.runtime.needsArm64Sha3Feature = true
            refs += " #88"
        }
        return refs
    }

    static func emitModuleTrailer(ctx: EmitContext) -> String {
        var out = ""
        if !ctx.runtime.workerThunks.isEmpty {
            out += "\n" + ctx.runtime.workerThunks.joined(separator: "\n")
        }
        if let dbg = ctx.debugInfo {
            out += "\n" + dbg.emitTrailer()
        }
        if ctx.runtime.needsUnlikelyBranchWeights {
            out += "\n!9 = !{!\"branch_weights\", i32 2000, i32 1}\n"
        }
        if ctx.runtime.needsColdThenBranchWeights {
            out += "\n!10 = !{!\"branch_weights\", i32 1, i32 2000}\n"
        }
        if ctx.runtime.needsArm64AesFeature {
            out += "\nattributes #86 = { \"target-features\"=\"+aes\" }\n"
        }
        if ctx.runtime.needsArm64Sha2Feature {
            out += "\nattributes #87 = { \"target-features\"=\"+sha2\" }\n"
        }
        if ctx.runtime.needsArm64Sha3Feature {
            out += "\nattributes #88 = { \"target-features\"=\"+sha3\" }\n"
        }
        if !ctx.rangeMetadataDefs.isEmpty {
            out += "\n" + ctx.rangeMetadataDefs.joined(separator: "\n") + "\n"
        }
        return out
    }

    static let primitiveExtendTypeNames: Set<String> = [
        "bool", "u8", "u16", "u32", "u64", "usize", "u128", "i32", "i64", "i128", "f32", "f64"
    ]

    static func receiverTypeName(_ ty: AlType) -> String? {
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n), .enumType(let n): return n
            case .bool: return "bool"
            case .u8: return "u8"
            case .u16: return "u16"
            case .u32: return "u32"
            case .u64: return "u64"
            case .usize: return "usize"
            case .u128: return "u128"
            case .i32: return "i32"
            case .i64: return "i64"
            case .i128: return "i128"
            case .f32: return "f32"
            case .f64: return "f64"
            default: return nil
        }
    }

    private static func isDarwinOnlyNativeSymbol(_ name: String) -> Bool {
        name.hasPrefix("CG") || name.hasPrefix("objc_") || name.hasPrefix("sel_")
            || name == "MTLCreateSystemDefaultDevice" || name == "kqueue" || name == "kevent"
    }

    static func emitExternalDeclaration(
        name: String,
        sig: FunctionSignature,
        isNative: Bool,
        isWeak: Bool = false,
        platform: TargetPlatform = .host
    ) -> String {
        let linkage = isWeak ? "extern_weak " : ""
        if isNative, name == "open" {
            return "declare \(linkage)i32 @open(ptr, i32, ...)\n"
        }
        var params: [String] = []
        for (idx, ty) in sig.params.enumerated() {
            let isMut = idx < sig.paramModes.count && sig.paramModes[idx] == .mut
            if case .span = ty.unwrappedSecret {
                params.append("ptr")
                if !isNative { params.append("i64") }
            } else if isMut {
                params.append("ptr")
            } else {
                params.append(llvmType(ty))
            }
        }
        let retAttr = sig.returnType.unwrappedSecret == .bool ? "zeroext " : ""
        let retTy = llvmReturnType(sig.returnType)
        if isNative, platform.isLinux, isDarwinOnlyNativeSymbol(name) {
            let namedParams = params.enumerated().map { "\($0.element) %p\($0.offset)" }.joined(separator: ", ")
            let retStmt = retTy == "void" ? "ret void" : "ret \(retTy) zeroinitializer"
            return "define internal \(retAttr)\(retTy) @\(mangleSymbol(name))(\(namedParams)) { \(retStmt) }\n"
        }
        return "declare \(linkage)\(retAttr)\(retTy) @\(mangleSymbol(name))(\(params.joined(separator: ", ")))\n"
    }
}
