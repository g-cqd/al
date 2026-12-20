// "<file>\tok\t<canonical JSON>" via AemiJSON (JSONValue, duplicate keys use-last), or "<file>\terr".
import AemiJSON
import Foundation

func esc(_ s: String, _ out: inout [UInt8]) {
    out.append(0x22)
    for b in s.utf8 {
        switch b {
            case 0x22: out += [0x5C, 0x22]
            case 0x5C: out += [0x5C, 0x5C]
            case 0x0A: out += [0x5C, 0x6E]
            case 0x0D: out += [0x5C, 0x72]
            case 0x09: out += [0x5C, 0x74]
            case 0 ..< 0x20: out += Array(String(format: "\\u%04x", b).utf8)
            default: out.append(b)
        }
    }
    out.append(0x22)
}
func emit(_ v: JSONValue, _ out: inout [UInt8]) {
    switch v {
        case .null: out += Array("null".utf8)
        case .bool(let b): out += Array((b ? "true" : "false").utf8)
        case .int(let i): out += Array(String(i).utf8)
        case .number(let d): out += Array((d.isInfinite ? (d < 0 ? "-1e999" : "1e999") : d.description).utf8)
        case .string(let s): esc(s, &out)
        case .array(let a):
            out.append(0x5B)
            for (i, e) in a.enumerated() {
                if i > 0 { out.append(0x2C) }
                emit(e, &out)
            }
            out.append(0x5D)
        case .object(let o):
            out.append(0x7B)
            var first = true
            for (k, e) in o {
                if !first { out.append(0x2C) }
                first = false
                esc(k, &out)
                out.append(0x3A)
                emit(e, &out)
            }
            out.append(0x7D)
    }
}
let writerMode = CommandLine.arguments.dropFirst().first == "-w"
for path in CommandLine.arguments.dropFirst(writerMode ? 2 : 1) {
    let bytes = [UInt8](FileManager.default.contents(atPath: path) ?? Data())
    let name = (path as NSString).lastPathComponent
    guard let doc = try? AemiJSON.parse(bytes) else {
        print("\(name)\terr")
        continue
    }
    var out: [UInt8] = []
    if writerMode {
        out = (try? JSONValue(doc.root).encodedBytes(options: .rfc8259)) ?? Array("ENCODE-FAILED".utf8)
    } else {
        emit(JSONValue(doc.root), &out)
    }
    print("\(name)\tok\t\(String(decoding: out, as: UTF8.self))")
}
