public import Foundation

/// Errors raised during Metal AIR compilation, `metal-tt` translation, or AGX archive patching.
public struct MetalEmitError: Error, CustomStringConvertible, Sendable {
    public let message: String
    public var description: String { message }
    public init(_ message: String) { self.message = message }
}

/// Cross-platform Apple GPU (`AGX2` / `AGX3`) binary-archive parser, disassembler, auditor, and
/// checked equal-length machine-code patcher for `MTLBinaryArchive` (`0xCBFEBABE` fat) and
/// `metal-tt` thin (`0xFEEDFACF`) GPU Mach-O images (ported from Basalt).
public enum AGXBinaryArchive {
    public struct Slice: Sendable, Equatable {
        public let subtype: UInt32
        public let architectureName: String?
        public let isa: AGXISA
        public let revision: AGXRevision
        public let textRange: Range<Int>
        public let textBytes: [UInt8]
    }

    public struct AGX3Audit: Sendable, Equatable {
        public let subtype: UInt32
        public let architectureName: String?
        public let revision: AGXRevision
        public let textByteCount: Int
        public let hmmaCount: Int
        public let raytraceCount: Int
        public let simdCount: Int
        public let barrierCount: Int
        public let memoryWaitCount: Int
        public let nopCount: Int
        public let stopCount: Int

        public func formatText() -> String {
            let arch = architectureName ?? String(format: "0x%x", subtype)
            return
                "AGX3 [\(arch) \(revision.rawValue)]: \(textByteCount) B, hmma=\(hmmaCount), rt=\(raytraceCount), "
                + "simd=\(simdCount), barrier=\(barrierCount), wait_mem=\(memoryWaitCount), "
                + "nop=\(nopCount), stop=\(stopCount)"
        }
    }

    public struct DecodedEntry: Sendable, Equatable {
        public let offset: Int
        public let length: Int
        public let instruction: AGX3Instruction
    }

    /// Extracts every Apple GPU (`0x0100_0013`) Mach-O `__TEXT,__text` slice from `archiveData`.
    public static func slices(in archiveData: Data) -> [Slice] {
        var found: [Slice] = []
        let bytes = [UInt8](archiveData)
        var pos = 0
        while pos + 32 <= bytes.count {
            guard bytes[pos] == 0xcf, bytes[pos + 1] == 0xfa,
                bytes[pos + 2] == 0xed, bytes[pos + 3] == 0xfe
            else {
                pos += 4
                continue
            }
            let cputype = readU32(bytes, at: pos + 4)
            let subtype = readU32(bytes, at: pos + 8)
            let ncmds = Int(readU32(bytes, at: pos + 16))
            if cputype == 0x0100_0013,
                let range = extractTextRange(bytes: bytes, machoBase: pos, ncmds: ncmds),
                !range.isEmpty
            {
                found.append(
                    Slice(
                        subtype: subtype,
                        architectureName: AGXArchitecture.named(subtype: subtype)?.name,
                        isa: AGXISA(cpuSubtype: subtype),
                        revision: AGXRevision.classify(subtype: subtype),
                        textRange: range,
                        textBytes: Array(bytes[range])
                    )
                )
            }
            pos += 4
        }
        return found
    }

    public static func auditAGX2(_ slice: Slice) -> AGX2Audit {
        AGX2Decoder.audit(slice.textBytes, subtype: slice.subtype)
    }

    public static func auditAGX2Slices(in archiveData: Data) -> [AGX2Audit] {
        slices(in: archiveData).filter { $0.isa == .agx2 }.map(auditAGX2)
    }

    public static func disassembleAGX3(
        _ textBytes: [UInt8],
        revision: AGXRevision = .agx3RevA
    ) -> [DecodedEntry] {
        var entries: [DecodedEntry] = []
        var i = 0
        while i + 2 <= textBytes.count {
            if let (inst, len) = AGX3Instruction.decode(textBytes, at: i, revision: revision) {
                entries.append(DecodedEntry(offset: i, length: len, instruction: inst))
                i += max(len, 2)
            } else {
                i += 2
            }
        }
        return entries
    }

    public static func auditAGX3(_ slice: Slice) -> AGX3Audit {
        var hmma = 0
        var rt = 0
        var simd = 0
        var barriers = 0
        var waits = 0
        var nops = 0
        var stops = 0
        for entry in disassembleAGX3(slice.textBytes, revision: slice.revision) {
            switch entry.instruction {
                case .simdgroupMma, .simdgroupMmaRevCD: hmma += 1
                case .rayTrace: rt += 1
                case .simdReduce, .simdShuffle, .simdReduceRevC, .simdReduceRevD, .simdShuffleRevCD: simd += 1
                case .barrier, .barrierCompact: barriers += 1
                case .wait(let mask) where mask == 0x80 || mask == 0x04: waits += 1
                case .memoryWaitRevC, .memoryWaitRevD: waits += 1
                case .wait(let mask) where mask == 0x00: nops += 1
                case .nopRevD: nops += 1
                case .stop, .stopRevD: stops += 1
                default: break
            }
        }
        return AGX3Audit(
            subtype: slice.subtype,
            architectureName: slice.architectureName,
            revision: slice.revision,
            textByteCount: slice.textBytes.count,
            hmmaCount: hmma,
            raytraceCount: rt,
            simdCount: simd,
            barrierCount: barriers,
            memoryWaitCount: waits,
            nopCount: nops,
            stopCount: stops
        )
    }

    public static func auditAGX3Slices(in archiveData: Data) -> [AGX3Audit] {
        slices(in: archiveData).filter { $0.isa == .agx3 }.map(auditAGX3)
    }

    /// Applies a checked, equal-length AGX3 instruction replacement inside every AGX3 `__TEXT,__text`
    /// slice of `archiveData`, preserving Mach-O section sizes and branch offsets.
    public static func patchAGX3(
        archiveData: Data,
        replacing original: AGX3Instruction,
        with replacement: AGX3Instruction
    ) throws(MetalEmitError) -> (data: Data, replacements: Int) {
        let oldBytes = original.encode()
        let newBytes = replacement.encode()
        guard oldBytes.count == newBytes.count, !oldBytes.isEmpty else {
            throw MetalEmitError(
                "AGX3 patch requires identical instruction length (\(oldBytes.count) vs \(newBytes.count))"
            )
        }
        var mutable = [UInt8](archiveData)
        var count = 0
        for slice in slices(in: archiveData) where slice.isa == .agx3 {
            for entry in disassembleAGX3(slice.textBytes, revision: slice.revision)
            where entry.instruction == original {
                let absStart = slice.textRange.lowerBound + entry.offset
                mutable.replaceSubrange(absStart ..< (absStart + newBytes.count), with: newBytes)
                count += 1
            }
        }
        return (Data(mutable), count)
    }

    private static func extractTextRange(bytes: [UInt8], machoBase: Int, ncmds: Int) -> Range<Int>? {
        var off = machoBase + 32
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
                    let sectName = readASCII(bytes, at: sectOff, maxLen: 16)
                    let segName = readASCII(bytes, at: sectOff + 16, maxLen: 16)
                    if segName == "__TEXT", sectName == "__text" {
                        let size = Int(readU64(bytes, at: sectOff + 40))
                        let fileOff = Int(readU32(bytes, at: sectOff + 48))
                        let start = machoBase + fileOff
                        let end = start + size
                        if start >= 0, end <= bytes.count, size > 0 { return start ..< end }
                    }
                    sectOff += 80
                }
            }
            off += cmdSize
        }
        return nil
    }

    private static func readU32(_ bytes: [UInt8], at off: Int) -> UInt32 {
        UInt32(bytes[off]) | (UInt32(bytes[off + 1]) << 8)
            | (UInt32(bytes[off + 2]) << 16) | (UInt32(bytes[off + 3]) << 24)
    }

    private static func readU64(_ bytes: [UInt8], at off: Int) -> UInt64 {
        UInt64(readU32(bytes, at: off)) | (UInt64(readU32(bytes, at: off + 4)) << 32)
    }

    private static func readASCII(_ bytes: [UInt8], at off: Int, maxLen: Int) -> String {
        var chars: [UInt8] = []
        for idx in 0 ..< maxLen {
            let b = bytes[off + idx]
            if b == 0 { break }
            chars.append(b)
        }
        return String(decoding: chars, as: UTF8.self)
    }
}
