// Stdin: one connection per line, space-separated hex header blocks. Output matches the al driver: "H name value n|-" per field,
// "." per block, "E" on the first error (connection dead), "=" after each line.
import Foundation
import HPACK
import HTTPCore

func hex<S: Sequence>(_ s: S) -> String where S.Element == UInt8 { s.map { String(format: "%02x", $0) }.joined() }
func unhex(_ s: Substring) -> [UInt8] {
    var out: [UInt8] = []
    var i = s.startIndex
    while i < s.endIndex {
        let j = s.index(i, offsetBy: 2)
        out.append(UInt8(s[i ..< j], radix: 16) ?? 0)
        i = j
    }
    return out
}
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "-e" {
    // Encode mode: stdin lines "namehex:valuehex;..." -> one hex block per line (AemiHTTP HPACKEncoder, 4096 table, fresh per line).
    while let line = readLine(strippingNewline: true) {
        var enc = HPACKEncoder(maxDynamicTableSize: 4096)
        var fields: [HPACKField] = []
        for item in line.split(separator: ";", omittingEmptySubsequences: true) {
            let kv = item.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            fields.append(
                HPACKField(
                    name: String(decoding: unhex(kv[0]), as: UTF8.self),
                    value: String(decoding: unhex(kv[1]), as: UTF8.self)
                )
            )
        }
        print(hex(enc.encode(fields)))
    }
    exit(0)
}
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "-b", let iters = Int(CommandLine.arguments[2]),
    let line = readLine(strippingNewline: true)
{
    let block = unhex(Substring(line))
    let clock = ContinuousClock()
    let lim = HTTPLimits.default.with {
        $0.maxHeaderListSize = 1_000_000
        $0.maxFieldCount = 1_000_000
        $0.maxFieldSize = 1_000_000
    }
    for _ in 0 ..< 9 {
        var sum = 0
        let t = clock.measure {
            for _ in 0 ..< iters {
                var d = HPACKDecoder(maxDynamicTableSize: 4096, limits: lim)
                if let f = try? block.withUnsafeBytes({ try d.decode($0.bytes) }) { sum &+= f.count }
            }
        }
        precondition(sum != 0)
        print(t.components.seconds * 1_000_000_000 + t.components.attoseconds / 1_000_000_000)
    }
    exit(0)
}
let table = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 4096 : 4096
let limits = HTTPLimits.default.with {
    $0.maxHeaderListSize = 1_000_000
    $0.maxFieldCount = 1_000_000
    $0.maxFieldSize = 1_000_000
}
while let line = readLine(strippingNewline: true) {
    var decoder = HPACKDecoder(maxDynamicTableSize: table, limits: limits)
    var out = ""
    for blockHex in line.split(separator: " ") {
        let block = unhex(blockHex)
        do {
            let fields = try block.withUnsafeBytes { try decoder.decode($0.bytes) }
            for f in fields { out += "H \(hex(f.name.utf8)) \(hex(f.value.utf8)) -\n" }
            out += ".\n"
        } catch {
            out += "E\n"
            break
        }
    }
    print(out + "=")
}
