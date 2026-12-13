/// One decoded AGX2 (Apple G13/G14: M1 & M2 family) machine-code item.
public enum AGX2Item: Sendable, Equatable {
    case instruction(offset: Int, length: Int, mnemonic: String, word: UInt128)
    case padding(offset: Int, length: Int)
    case unknown(offset: Int)
}

/// Summary of instruction-mix density extracted from an AGX2 (`g13`/`g14`) `__TEXT,__text` slice.
public struct AGX2Audit: Sendable, Equatable {
    public let subtype: UInt32
    public let architectureName: String?
    public let textByteCount: Int
    public let instructionCount: Int
    public let unknownHalfwordCount: Int
    public let fmaCount: Int
    public let memoryOpCount: Int
    public let barrierCount: Int
    public let controlFlowCount: Int
    public let simdCount: Int
    public let stopCount: Int

    public func formatText() -> String {
        let arch = architectureName ?? "0x\(String(subtype, radix: 16))"
        return
            "AGX2 [\(arch)]: \(textByteCount) B, \(instructionCount) insts (\(unknownHalfwordCount) unknown), "
            + "fma/fp=\(fmaCount), mem=\(memoryOpCount), barrier=\(barrierCount), cf=\(controlFlowCount), "
            + "simd=\(simdCount), stop=\(stopCount)"
    }
}

/// Complete AGX2 (Apple G13/G14) decoder & auditor backed by the 161-descriptor `AGX2Table`.
public enum AGX2Decoder {
    private static let maxLength = 12

    public static func word(in code: [UInt8], at offset: Int) -> UInt128 {
        var value: UInt128 = 0
        let count = min(maxLength, code.count - offset)
        guard count > 0 else { return 0 }
        for idx in 0 ..< count {
            value |= UInt128(code[offset + idx]) << UInt128(idx * 8)
        }
        return value
    }

    public static func recognise(_ word: UInt128) -> (AGX2Descriptor, Int)? {
        for desc in AGX2Table.descriptors {
            let isLong = ((word >> UInt128(desc.lengthBit)) & 1) == 1
            let byteLen = Int(isLong ? desc.longSize : desc.shortSize)
            let masked = word & lowBits(byteWidth: byteLen)
            if (masked & desc.mask) == desc.bits {
                return (desc, byteLen)
            }
        }
        return nil
    }

    public static func decode(_ code: [UInt8]) -> [AGX2Item] {
        var items: [AGX2Item] = []
        var offset = 0
        while offset < code.count {
            let w = word(in: code, at: offset)
            if w.trailingZeroBitCount >= 32 {
                let start = offset
                while offset < code.count, word(in: code, at: offset).trailingZeroBitCount >= 16 {
                    offset += 2
                }
                items.append(.padding(offset: start, length: offset - start))
                continue
            }
            if let (desc, len) = recognise(w) {
                items.append(
                    .instruction(
                        offset: offset,
                        length: len,
                        mnemonic: desc.mnemonic,
                        word: w & lowBits(byteWidth: len)
                    )
                )
                offset += max(len, 2)
            } else {
                items.append(.unknown(offset: offset))
                offset += 2
            }
        }
        return items
    }

    public static func audit(_ code: [UInt8], subtype: UInt32) -> AGX2Audit {
        var counts = AGX2Counters()
        for item in decode(code) {
            counts.record(item)
        }
        return AGX2Audit(
            subtype: subtype,
            architectureName: AGXArchitecture.named(subtype: subtype)?.name,
            textByteCount: code.count,
            instructionCount: counts.insts,
            unknownHalfwordCount: counts.unknown,
            fmaCount: counts.fma,
            memoryOpCount: counts.mem,
            barrierCount: counts.barriers,
            controlFlowCount: counts.cf,
            simdCount: counts.simd,
            stopCount: counts.stops
        )
    }

    private struct AGX2Counters {
        var insts = 0
        var unknown = 0
        var fma = 0
        var mem = 0
        var barriers = 0
        var cf = 0
        var simd = 0
        var stops = 0

        mutating func record(_ item: AGX2Item) {
            switch item {
                case .instruction(_, _, let m, _):
                    insts += 1
                    classify(m)
                case .unknown: unknown += 1
                case .padding: break
            }
        }

        private mutating func classify(_ m: String) {
            if m.hasPrefix("fmadd") || m.hasPrefix("fadd") || m.hasPrefix("fmul") {
                fma += 1
            } else if m.contains("load") || m.contains("store") || m.hasPrefix("atomic") {
                mem += 1
            } else if m.contains("barrier") || m == "memory_barrier" {
                barriers += 1
            } else if m.hasPrefix("if_") || m.hasPrefix("else_") || m.hasPrefix("while_")
                || m.hasPrefix("jmp") || m == "pop_exec"
            {
                cf += 1
            } else if m.hasPrefix("simd") || m.hasPrefix("quad") {
                simd += 1
            } else if m == "stop" {
                stops += 1
            }
        }
    }

    private static func lowBits(byteWidth: Int) -> UInt128 {
        let bits = byteWidth * 8
        guard bits < 128 else { return ~UInt128(0) }
        return (UInt128(1) << UInt128(bits)) &- 1
    }
}
