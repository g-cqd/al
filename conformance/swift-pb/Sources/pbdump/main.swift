// -i (default): stdin hex message per line -> "ok\n<number wire value pstart pend>...\n.\n=" or "err\n=" (WireReader loop identical to ProtoMessageView's index).
// -e: stdin spec lines "kind number value [payloadhex]", blank line ends a message -> hex of the WireWriter output.
import AemiProtobufCore
import Foundation

func unhex(_ s: String) -> [UInt8] {
    var out: [UInt8] = []
    var i = s.startIndex
    while i < s.endIndex {
        let j = s.index(i, offsetBy: 2, limitedBy: s.endIndex) ?? s.endIndex
        if j == i { break }
        out.append(UInt8(s[i ..< j], radix: 16) ?? 0)
        i = j
    }
    return out
}
func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "-b", let iters = Int(CommandLine.arguments[2]),
    let line = readLine(strippingNewline: true)
{
    let bytes = unhex(line)
    let clock = ContinuousClock()
    for _ in 0 ..< 9 {
        var sum = 0
        let t = clock.measure {
            for _ in 0 ..< iters {
                sum &+=
                    (try? WireReader.withReader(over: bytes) { (reader) throws(WireError) -> Int in
                        var count = 0
                        while let tag = try reader.nextTag() {
                            switch tag.wireType {
                                case .varint: _ = try reader.readVarint()
                                case .fixed32: _ = try reader.readFixed32()
                                case .fixed64: _ = try reader.readFixed64()
                                case .lengthDelimited: _ = try reader.readPayloadRange()
                                case .startGroup: _ = try reader.readGroupRange(tag)
                                case .endGroup: throw .unexpectedEndGroup(at: reader.offset)
                            }
                            count += 1
                        }
                        return count
                    }) ?? 0
            }
        }
        precondition(sum != 0)
        print(t.components.seconds * 1_000_000_000 + t.components.attoseconds / 1_000_000_000)
    }
    exit(0)
}
if CommandLine.arguments.dropFirst().first == "-f" {
    // stdin: "msghex number mode" -> absent | wrongtype | err | list:...   (the LAST occurrence of `number`; AemiProtobufCore packed readers)
    while let line = readLine(strippingNewline: true) {
        let p = line.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        let bytes = unhex(p[0])
        let number = UInt32(p[1])!
        let mode = Int(p[2])!
        // pass 1: byte range [start, end) of the last occurrence of the field, and its wire type
        var lastStart = -1
        var lastEnd = -1
        var lastWire = WireType.varint
        let scanned: Bool =
            (try? WireReader.withReader(over: bytes) { (reader) throws(WireError) -> Bool in
                while true {
                    let before = reader.offset
                    guard let tag = try reader.nextTag() else { return true }
                    switch tag.wireType {
                        case .varint: _ = try reader.readVarint()
                        case .fixed32: _ = try reader.readFixed32()
                        case .fixed64: _ = try reader.readFixed64()
                        case .lengthDelimited: _ = try reader.readPayloadRange()
                        case .startGroup: _ = try reader.readGroupRange(tag)
                        case .endGroup: throw .unexpectedEndGroup(at: reader.offset)
                    }
                    if tag.fieldNumber.rawValue == number {
                        lastStart = before
                        lastEnd = reader.offset
                        lastWire = tag.wireType
                    }
                }
            }) ?? false
        if !scanned {
            print("err")
            continue
        }
        if lastStart < 0 {
            print("absent")
            continue
        }
        if lastWire != .lengthDelimited {
            print("wrongtype")
            continue
        }
        let slice = Array(bytes[lastStart ..< lastEnd])
        func list<T>(_ v: [T]) -> String { "list:" + v.map { "\($0)" }.joined(separator: ",") }
        let result: String? = try? WireReader.withReader(over: slice) { (reader) throws(WireError) -> String in
            _ = try reader.nextTag()
            switch mode {
                case 0: return list(try reader.readPackedVarints(UInt64.self))
                case 1: return list(try reader.readPackedVarints(UInt32.self))
                case 2: return list(try reader.readPackedVarints(Int64.self, .plain))
                case 3: return list(try reader.readPackedVarints(Int32.self, .plain))
                case 4: return list(try reader.readPackedVarints(Int64.self, .zigzag))
                case 5: return list(try reader.readPackedVarints(Int32.self, .zigzag))
                case 6: return list(try reader.readPackedLittleEndian(UInt32.self))
                case 7: return list(try reader.readPackedLittleEndian(UInt64.self))
                case 8: return list(try reader.readPackedLittleEndian(Int32.self))
                default: return list(try reader.readPackedLittleEndian(Int64.self))
            }
        }
        print(result ?? "err")
    }
    exit(0)
}
if CommandLine.arguments.dropFirst().first == "-e" {
    var w = WireWriter()
    func flush() {
        print(hex(w.bytes))
        w = WireWriter()
    }
    while let line = readLine(strippingNewline: true) {
        if line.isEmpty {
            flush()
            continue
        }
        let p = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        let kind = Int(p[0])!
        let number = FieldNumber(rawValue: UInt32(p[1])!)!
        let value = UInt64(p[2]) ?? 0
        switch kind {
            case 0:
                w.appendTag(number, .varint)
                w.appendVarint(value)
            case 1:
                w.appendTag(number, .fixed64)
                w.appendFixed64(value)
            case 5:
                w.appendTag(number, .fixed32)
                w.appendFixed32(UInt32(truncatingIfNeeded: value))
            case 2:
                w.appendTag(number, .lengthDelimited)
                let pl = p.count > 3 ? unhex(p[3]) : []
                w.appendVarint(UInt64(pl.count))
                w.appendRaw(pl)
            case 10:
                w.appendTag(number, .varint)
                w.appendVarint(UInt64(ZigZag.encode(Int32(truncatingIfNeeded: value))))
            case 11:
                w.appendTag(number, .varint)
                w.appendVarint(ZigZag.encode(Int64(bitPattern: value)))
            case 12: w.appendTag(number, .startGroup)
            default: w.appendTag(number, .endGroup)
        }
    }
    exit(0)
}

while let line = readLine(strippingNewline: true) {
    let bytes = unhex(line)
    var out = ""
    do {
        let entries: [String] = try WireReader.withReader(over: bytes) { (reader) throws(WireError) -> [String] in
            var list: [String] = []
            while let tag = try reader.nextTag() {
                var value: UInt64 = 0
                var payload = 0 ..< 0
                switch tag.wireType {
                    case .varint: value = try reader.readVarint()
                    case .fixed32: value = UInt64(try reader.readFixed32())
                    case .fixed64: value = try reader.readFixed64()
                    case .lengthDelimited: payload = try reader.readPayloadRange()
                    case .startGroup: payload = try reader.readGroupRange(tag)
                    case .endGroup: throw .unexpectedEndGroup(at: reader.offset)
                }
                list.append(
                    "\(tag.fieldNumber.rawValue) \(tag.wireType.rawValue) \(value) \(payload.lowerBound) \(payload.upperBound)"
                )
            }
            return list
        }
        out = "ok\n" + entries.map { $0 + "\n" }.joined() + ".\n"
    } catch { out = "err\n" }
    print(out + "=")
}
