public import AlCheck
public import Foundation

#if os(macOS)
    internal import Darwin
#endif

/// Cross-platform parser & auditor for Apple Neural Engine `0xBEEFFACE` HWX binaries
/// (`cputype == 0x80`, `cpusubtype` spanning `m10`, `h13`–`h19`, `m11`, `m12`).
public enum ANEHWXArchive {
    public static let magic: UInt32 = 0xbeef_face
    public static let cpuTypeANE: UInt32 = 0x80

    public struct Audit: Sendable, Equatable {
        public let cpuType: UInt32
        public let cpuSubtype: UInt32
        public let isaGeneration: ANEISAGeneration
        public let canonicalTarget: String?
        public let textByteCount: Int
        public let kern0ByteCount: Int
        public let totalByteCount: Int

        public func formatText() -> String {
            let tgt = canonicalTarget ?? String(format: "0x%x", cpuSubtype)
            return
                "ANE HWX [\(tgt) \(isaGeneration.rawValue) sub=0x\(String(cpuSubtype, radix: 16))]: "
                + "text=\(textByteCount) B, kern0=\(kern0ByteCount) B, total=\(totalByteCount) B"
        }
    }

    /// Parses and audits an Apple Neural Engine `0xBEEFFACE` HWX container.
    public static func audit(_ hwxData: Data) throws(MetalEmitError) -> Audit {
        let bytes = [UInt8](hwxData)
        guard bytes.count >= 32 else {
            throw MetalEmitError("ANE HWX image too small (\(bytes.count) bytes)")
        }
        let headerMagic = readU32(bytes, at: 0)
        guard headerMagic == magic else {
            throw MetalEmitError(String(format: "invalid ANE HWX magic 0x%08x (expected 0xbeefface)", headerMagic))
        }
        let cpuType = readU32(bytes, at: 4)
        let cpuSubtype = readU32(bytes, at: 8)
        let ncmds = Int(readU32(bytes, at: 16))
        var textBytes = 0
        var kern0Bytes = 0
        var off = 32
        for _ in 0 ..< ncmds {
            guard off + 8 <= bytes.count else { break }
            let cmd = readU32(bytes, at: off)
            let cmdSize = Int(readU32(bytes, at: off + 4))
            guard cmdSize >= 8, off + cmdSize <= bytes.count else { break }
            if cmd == 0x19, off + 72 <= bytes.count {
                let nsects = Int(readU32(bytes, at: off + 64))
                var sectOff = off + 72
                for _ in 0 ..< nsects {
                    guard sectOff + 80 <= off + cmdSize else { break }
                    let sect = readASCII(bytes, at: sectOff, maxLen: 16)
                    let seg = readASCII(bytes, at: sectOff + 16, maxLen: 16)
                    let sz = Int(readU64(bytes, at: sectOff + 40))
                    if seg == "__TEXT", sect == "__text" { textBytes = sz }
                    if sect.lowercased() == "__kern_0" { kern0Bytes = sz }
                    sectOff += 80
                }
            }
            off += cmdSize
        }
        return Audit(
            cpuType: cpuType,
            cpuSubtype: cpuSubtype,
            isaGeneration: ANEISAGeneration.classify(hwxSubtype: cpuSubtype),
            canonicalTarget: extractCanonicalTarget(from: bytes),
            textByteCount: textBytes,
            kern0ByteCount: kern0Bytes,
            totalByteCount: bytes.count
        )
    }

    private static func extractCanonicalTarget(from bytes: [UInt8]) -> String? {
        let needle: [UInt8] = [0x2d, 0x74, 0x20]  // "-t "
        guard bytes.count > needle.count else { return nil }
        for idx in 0 ..< (bytes.count - needle.count) {
            if bytes[idx] == needle[0], bytes[idx + 1] == needle[1], bytes[idx + 2] == needle[2] {
                var token: [UInt8] = []
                var j = idx + 3
                while j < bytes.count, token.count < 16 {
                    let b = bytes[j]
                    guard (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5a) || (b >= 0x61 && b <= 0x7a) || b == 0x5f
                    else {
                        break
                    }
                    token.append(b)
                    j += 1
                }
                if token.count >= 2, token[0] == 0x68 || token[0] == 0x6d {
                    return String(decoding: token, as: UTF8.self)
                }
            }
        }
        return nil
    }

    private static func readU32(_ b: [UInt8], at off: Int) -> UInt32 {
        UInt32(b[off]) | (UInt32(b[off + 1]) << 8)
            | (UInt32(b[off + 2]) << 16) | (UInt32(b[off + 3]) << 24)
    }

    private static func readU64(_ b: [UInt8], at off: Int) -> UInt64 {
        UInt64(readU32(b, at: off)) | (UInt64(readU32(b, at: off + 4)) << 32)
    }

    private static func readASCII(_ b: [UInt8], at off: Int, maxLen: Int) -> String {
        var out: [UInt8] = []
        for idx in 0 ..< maxLen {
            let v = b[off + idx]
            if v == 0 { break }
            out.append(v)
        }
        return String(decoding: out, as: UTF8.self)
    }
}

/// Offline Apple Neural Engine compiler bridge invoking `ANECompiler.framework`'s `ANECCompile`
/// to compile pure-`al` `target(ane)` functions -> MIL 1.3 -> `0xBEEFFACE` HWX for any supported ANE
/// generation (`m10`, `h13`–`h19`, `m11`, `m12`: A14–A20, M1–M6, Watch S6–S11+).
public enum ANEToolchain {
    /// Returns `true` when macOS `ANECompiler.framework` (`ANECCompile`) is loadable on this host.
    public static let isOfflineCompilerAvailable: Bool = {
        #if os(macOS)
            let fwPath = "/System/Library/PrivateFrameworks/ANECompiler.framework/ANECompiler"
            guard let handle = dlopen(fwPath, RTLD_LAZY) else { return false }
            defer { dlclose(handle) }
            return dlsym(handle, "ANECCompile") != nil
        #else
            return false
        #endif
    }()

    /// Compiles `target(ane)` `al` code to a target-specific `0xBEEFFACE` ANE HWX binary on macOS.
    public static func compileHWX(
        _ checked: CheckedModule,
        arch: String = "h15g",
        tensorShape: [Int] = [1, 64, 1, 32],
        opset: ANEMILOpset? = nil
    ) throws(MetalEmitError) -> (hwxData: Data, mil: ANEMILEmitter.EmittedMIL) {
        let resolvedArch = ANEArchitecture.resolveTargetName(arch)
        let target = ANEArchitecture.named(resolvedArch) ?? .defaultMac
        guard target.supportsOfflineANECCompile else {
            throw MetalEmitError(
                "ANE target '\(target.name)' (\(target.isaGeneration.rawValue)) is CoreML/MIL-only; "
                    + "emit portable MIL via --target ane-mil --arch \(target.name)"
            )
        }
        let mil = try ANEMILEmitter.emit(checked, tensorShape: tensorShape, target: target, opset: opset)
        let hwxData = try compileMILToHWX(mil.text, targetArchitecture: target.name)
        return (hwxData, mil)
    }

    /// End-to-end ANE compile & HWX audit for any offline-supported ANE target (`m10`, `h13`–`h19`, `m11`, `m12`).
    public static func auditANE(
        _ checked: CheckedModule,
        arch: String = "h15g",
        tensorShape: [Int] = [1, 64, 1, 32]
    ) throws(MetalEmitError) -> ANEHWXArchive.Audit {
        let (hwx, _) = try compileHWX(checked, arch: arch, tensorShape: tensorShape)
        return try ANEHWXArchive.audit(hwx)
    }

    /// Compiles raw Apple MIL text (and optional packed `ANEWeightsBlob` `weights/weight.bin`)
    /// to `0xBEEFFACE` HWX bytes via `ANECompiler.framework`.
    public static func compileMILToHWX(
        _ milText: String,
        weights: Data? = nil,
        targetArchitecture: String
    ) throws(MetalEmitError) -> Data {
        #if os(macOS)
            typealias ANECCompileFn =
                @convention(c) (
                    CFDictionary, CFDictionary, UnsafeMutableRawPointer?
                ) -> Int32
            let fwPath = "/System/Library/PrivateFrameworks/ANECompiler.framework/ANECompiler"
            guard let handle = dlopen(fwPath, RTLD_NOW) else {
                throw MetalEmitError("failed to load ANECompiler.framework")
            }
            defer { dlclose(handle) }
            guard let sym = dlsym(handle, "ANECCompile") else {
                throw MetalEmitError("ANECCompile symbol not found in ANECompiler.framework")
            }
            let compileFn = unsafeBitCast(sym, to: ANECCompileFn.self)

            let fm = FileManager.default
            let workDir = fm.temporaryDirectory.appendingPathComponent("al-ane-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: workDir) }
            do {
                try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
            } catch {
                throw MetalEmitError("failed to create temp ANE dir: \(error)")
            }
            let milFile = workDir.appendingPathComponent("model.mil")
            let hwxFile = workDir.appendingPathComponent("model.hwx")
            do {
                try milText.write(to: milFile, atomically: true, encoding: .utf8)
                if let weights, !weights.isEmpty {
                    let weightsDir = workDir.appendingPathComponent("weights")
                    try fm.createDirectory(at: weightsDir, withIntermediateDirectories: true)
                    try weights.write(to: weightsDir.appendingPathComponent("weight.bin"))
                }
            } catch {
                throw MetalEmitError("failed to write MIL / weights files: \(error)")
            }

            // ANECCompile concatenates directory prefix + filename directly: trailing slash is mandatory.
            let dirPrefix = workDir.path.hasSuffix("/") ? workDir.path : "\(workDir.path)/"
            let options: NSDictionary = [
                "InputNetworks": [
                    [
                        "NetworkSourceFileName": "model.mil",
                        "NetworkSourcePath": dirPrefix
                    ]
                ],
                "OutputFilePath": dirPrefix,
                "OutputFileName": "model.hwx"
            ]
            let targetDict: NSDictionary = ["TargetArchitecture": targetArchitecture]
            let status = compileFn(options, targetDict, nil)
            guard status == 0 else {
                throw MetalEmitError("ANECCompile failed for target '\(targetArchitecture)' (status \(status))")
            }
            do {
                return try Data(contentsOf: hwxFile)
            } catch {
                throw MetalEmitError("failed to read compiled ANE HWX: \(error)")
            }
        #else
            throw MetalEmitError("ANECompiler.framework offline HWX compilation requires macOS")
        #endif
    }
}
