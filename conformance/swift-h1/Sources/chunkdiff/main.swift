// stdin: hex of a chunked body per line -> "ok <consumed> <body hex>" | "inc" | "err" (AemiHTTP ChunkedDecoder, default limits).
import Foundation
import HTTP1
import HTTPCore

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
                    if let b = try? ChunkedDecoder.decode(&reader, limits: .default) {
                        sum &+= b.count &+ reader.position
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
    var result = "err"
    bytes.withUnsafeBytes { raw in
        var reader = ByteReader(raw)
        do {
            let body = try ChunkedDecoder.decode(&reader, limits: .default)
            result = "ok \(reader.position) " + body.map { String(format: "%02x", $0) }.joined()
        } catch {
            if let e = error as? HTTP1ParseError, e == .incompleteBody || e == .incompleteHeaders {
                result = "inc"
            } else {
                result = "err"
            }
        }
    }
    print(result)
}
