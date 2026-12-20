// stdin: hex-encoded raw request per line -> "ok <method> <target hex> <version> <framing> <contentLength> <consumed> name=value,..." | "inc" | "err"
import Foundation
import HTTP1
import HTTPCore

func hex<S: Sequence>(_ s: S) -> String where S.Element == UInt8 { s.map { String(format: "%02x", $0) }.joined() }
func unhex(_ s: String) -> [UInt8] {
    var out: [UInt8] = []
    var i = s.startIndex
    while i < s.endIndex {
        let j = s.index(i, offsetBy: 2)
        out.append(UInt8(s[i ..< j], radix: 16) ?? 0)
        i = j
    }
    return out
}
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "-b", let iters = Int(CommandLine.arguments[2]),
    let line = readLine(strippingNewline: true)
{
    let bytes = unhex(line)
    let clock = ContinuousClock()
    for _ in 0 ..< 9 {
        var sum = 0
        let t = clock.measure {
            for _ in 0 ..< iters {
                bytes.withUnsafeBytes { raw in
                    var reader = ByteReader(raw)
                    if let head = try? RequestParser.parseHead(&reader, limits: .default) {
                        sum &+= reader.position &+ head.request.headerFields.count
                    }
                }
            }
        }
        precondition(sum != 0)
        print(t.components.seconds * 1_000_000_000 + t.components.attoseconds / 1_000_000_000)
    }
    exit(0)
}
while let line = readLine(strippingNewline: true) {
    let bytes = unhex(line)
    var consumed = 0
    var result = "err"
    bytes.withUnsafeBytes { raw in
        var reader = ByteReader(raw)
        do {
            let head = try RequestParser.parseHead(&reader, limits: .default)
            consumed = reader.position
            var framing = 0
            var cl = 0
            switch head.framing { case .none: framing = 0 case .contentLength(let n):
                framing = 1
                cl = n
                case .chunked: framing = 2
            }
            let ver = head.version == .http10 ? 1 : (head.version == .http11 ? 2 : 9)
            let hs = head.request.headerFields.map { "\(hex($0.name.rawName.utf8))=\(hex($0.value.utf8))" }
                .joined(separator: ",")
            result =
                "ok \(head.request.method.rawValue) \(hex(head.request.path.utf8)) \(ver) \(framing) \(cl) \(consumed) \(hs)"
        } catch {
            if let e = error as? HTTP1ParseError, e == .incompleteHeaders { result = "inc" } else { result = "err" }
        }
    }
    print(result)
}
