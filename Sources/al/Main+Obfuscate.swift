internal import Foundation

/// Built-in `al obfuscate` CLI subcommand generating SplitMix64 Fisher-Yates + XOR payloads
/// wire-compatible with both `stdlib/crypto/obfuscation.al` (`ObfuscatedString` / `DecodedSecret`)
/// and Swift's `ObfuscationRuntime` (`SI.v`).
extension AlCLI {
    static func runObfuscateCommand(_ args: [String]) {
        guard !args.isEmpty, !args.contains("--help"), !args.contains("-h") else {
            print(
                """
                Usage: al obfuscate <text> [--layered] [--key <hex>] [--key2 <hex>] [--name <ident>] [--format al|bytes|swift]

                Encodes <text> using SplitMix64 Fisher-Yates permutation + keystream XOR,
                wire-compatible with al.std.crypto.obfuscation and Swift ObfuscationRuntime (SI.v).
                """
            )
            exit(args.isEmpty ? 1 : 0)
        }

        let layered = args.contains("--layered")
        let format = optionValue(args, flag: "--format") ?? "al"
        let ident = optionValue(args, flag: "--name") ?? "secretBytes"
        guard let plaintext = firstPositionalObfuscateArg(args) else {
            writeStderr("al obfuscate: missing <text> argument\n")
            exit(1)
        }

        let key1 = parseHexKey(optionValue(args, flag: "--key")) ?? randomUInt64()
        var keys: [UInt64] = [key1]
        if layered {
            let key2 = parseHexKey(optionValue(args, flag: "--key2")) ?? randomUInt64()
            keys.append(key2)
        }

        let encoded = obfuscateUTF8(plaintext, keys: keys)
        switch format {
            case "bytes":
                let hexBytes = encoded.map { String(format: "0x%02X", $0) }.joined(separator: ", ")
                let hexKeys = keys.map { String(format: "0x%016llX", $0) }.joined(separator: ", ")
                print("bytes: [\(hexBytes)]")
                print("keys:  [\(hexKeys)]")
            case "swift":
                let hexBytes = encoded.map { String(format: "0x%02X", $0) }.joined(separator: ", ")
                if keys.count == 1 {
                    print(String(format: "SI.v([%@], 0x%016llX)", hexBytes, keys[0]))
                } else {
                    let hexKeys = keys.map { String(format: "0x%016llX", $0) }.joined(separator: ", ")
                    print("SI.v([\(hexBytes)], [\(hexKeys)])")
                }
            default:
                print(renderAlObfuscatedSnippet(name: ident, bytes: encoded, keys: keys))
        }
    }

    private static func firstPositionalObfuscateArg(_ args: [String]) -> String? {
        let valueFlags: Set<String> = ["--key", "--key2", "--name", "--format"]
        var index = 0
        while index < args.count {
            let arg = args[index]
            if valueFlags.contains(arg) {
                index += 2
                continue
            }
            if arg.hasPrefix("--") {
                index += 1
                continue
            }
            return arg
        }
        return nil
    }

    private static func parseHexKey(_ raw: String?) -> UInt64? {
        guard let raw else { return nil }
        let cleaned = raw.replacingOccurrences(of: "_", with: "")
        if cleaned.hasPrefix("0x") || cleaned.hasPrefix("0X") {
            return UInt64(cleaned.dropFirst(2), radix: 16)
        }
        return UInt64(cleaned, radix: 16)
    }

    private static func randomUInt64() -> UInt64 {
        var rng = SystemRandomNumberGenerator()
        return rng.next()
    }

    private static func splitMixNext(_ state: inout UInt64) -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    private static func obfuscateLayer(_ bytes: [UInt8], key: UInt64) -> [UInt8] {
        let count = bytes.count
        guard count > 0 else { return [] }
        var shuffleState = key ^ 0xA5A5_A5A5_A5A5_A5A5
        var permutation = Array(0 ..< count)
        if count > 1 {
            for i in stride(from: count - 1, through: 1, by: -1) {
                let j = Int(splitMixNext(&shuffleState) % UInt64(i + 1))
                permutation.swapAt(i, j)
            }
        }
        var streamState = key ^ 0x5A5A_5A5A_5A5A_5A5A
        var output = [UInt8](repeating: 0, count: count)
        for i in 0 ..< count {
            output[i] = bytes[permutation[i]] ^ UInt8(truncatingIfNeeded: splitMixNext(&streamState))
        }
        return output
    }

    private static func obfuscateUTF8(_ text: String, keys: [UInt64]) -> [UInt8] {
        var bytes = Array(text.utf8)
        for key in keys {
            bytes = obfuscateLayer(bytes, key: key)
        }
        return bytes
    }

    private static func renderAlObfuscatedSnippet(name: String, bytes: [UInt8], keys: [UInt64]) -> String {
        var lines: [String] = []
        lines.append("var \(name) = Span<u8>(capacity: \(bytes.count))")
        for (index, byte) in bytes.enumerated() {
            lines.append(String(format: "%@[%d] = 0x%02X", name, index, byte))
        }
        if keys.count == 1 {
            let fmt = "let secret: DecodedSecret = DecodedSecret.decode(%@, key: 0x%016llX)"
            lines.append(String(format: fmt, name, keys[0]))
        } else {
            let fmt =
                "let secret: DecodedSecret = DecodedSecret.decodeLayered(%@, key1: 0x%016llX, key2: 0x%016llX)"
            lines.append(String(format: fmt, name, keys[0], keys[1]))
        }
        lines.append("defer { secret.release() }")
        return lines.joined(separator: "\n")
    }
}
