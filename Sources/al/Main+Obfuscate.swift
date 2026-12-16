internal import Foundation

/// Built-in `al obfuscate` CLI subcommand generating SplitMix64 Fisher-Yates + XOR payloads
/// wire-compatible with both `stdlib/crypto/obfuscation.al` (`ObfuscatedString` / `DecodedSecret`)
/// and Swift's `ObfuscationRuntime` (`SI.v`).
extension AlCLI {
    static func runObfuscateCommand(_ args: [String]) {
        guard !args.isEmpty, !args.contains("--help"), !args.contains("-h") else {
            print(
                """
                Usage: al obfuscate [--layered] [--key <hex>] [--key2 <hex>] [--name <ident>] [--format al|bytes|swift] [--] <text>

                Encodes <text> using SplitMix64 Fisher-Yates permutation + keystream XOR,
                wire-compatible with al.std.crypto.obfuscation and Swift ObfuscationRuntime (SI.v).
                """
            )
            exit(args.isEmpty ? 1 : 0)
        }

        let parsed = parseObfuscateOptions(args)
        let encoded = obfuscateUTF8(parsed.plaintext, keys: parsed.keys)
        switch parsed.format {
            case "bytes":
                let hexBytes = encoded.map { String(format: "0x%02X", $0) }.joined(separator: ", ")
                let hexKeys = parsed.keys.map { String(format: "0x%016llX", $0) }.joined(separator: ", ")
                print("bytes: [\(hexBytes)]")
                print("keys:  [\(hexKeys)]")
            case "swift":
                let hexBytes = encoded.map { String(format: "0x%02X", $0) }.joined(separator: ", ")
                if parsed.keys.count == 1 {
                    print(String(format: "SI.v([%@], 0x%016llX)", hexBytes, parsed.keys[0]))
                } else {
                    let hexKeys = parsed.keys.map { String(format: "0x%016llX", $0) }.joined(separator: ", ")
                    print("SI.v([\(hexBytes)], [\(hexKeys)])")
                }
            default:
                print(renderAlObfuscatedSnippet(name: parsed.ident, bytes: encoded, keys: parsed.keys))
        }
    }

    private struct ObfuscateOptions {
        let plaintext: String
        let keys: [UInt64]
        let format: String
        let ident: String
    }

    private static func failObfuscate(_ message: String) -> Never {
        writeStderr("al obfuscate: \(message)\n")
        exit(1)
    }

    private struct RawObfuscateArgs {
        var layered = false
        var format = "al"
        var ident = "secretBytes"
        var rawKey1: String?
        var rawKey2: String?
        var plaintext: String?
    }

    private static func parseObfuscateOptions(_ args: [String]) -> ObfuscateOptions {
        var raw = RawObfuscateArgs()
        var endOfOptions = false
        var index = 0
        while index < args.count {
            let arg = args[index]
            if !endOfOptions && arg == "--" {
                endOfOptions = true
                index += 1
                continue
            }
            if !endOfOptions && arg == "--layered" {
                raw.layered = true
                index += 1
                continue
            }
            if !endOfOptions && assignObfuscateValueOption(arg, args: args, index: index, raw: &raw) {
                index += 2
                continue
            }
            if !endOfOptions && arg.hasPrefix("--") {
                failObfuscate("unknown option '\(arg)' (use '--' before text starting with '--')")
            }
            guard raw.plaintext == nil else { failObfuscate("unexpected extra positional argument '\(arg)'") }
            raw.plaintext = arg
            index += 1
        }
        return validateObfuscateOptions(raw)
    }

    private static func assignObfuscateValueOption(
        _ arg: String,
        args: [String],
        index: Int,
        raw: inout RawObfuscateArgs
    ) -> Bool {
        let isOpt = arg == "--key" || arg == "--key2" || arg == "--name" || arg == "--format"
        guard isOpt else { return false }
        guard index + 1 < args.count else { failObfuscate("missing value for \(arg)") }
        let val = args[index + 1]
        switch arg {
            case "--key": raw.rawKey1 = val
            case "--key2": raw.rawKey2 = val
            case "--name": raw.ident = val
            case "--format": raw.format = val
            default: break
        }
        return true
    }

    private static func validateObfuscateOptions(_ raw: RawObfuscateArgs) -> ObfuscateOptions {
        guard let text = raw.plaintext else { failObfuscate("missing <text> argument") }
        guard raw.format == "al" || raw.format == "bytes" || raw.format == "swift" else {
            failObfuscate("invalid --format '\(raw.format)' (expected al, bytes, or swift)")
        }
        guard isValidAlIdentifier(raw.ident) else {
            failObfuscate("invalid --name '\(raw.ident)' (must match [A-Za-z_][A-Za-z0-9_]*)")
        }
        let key1 = requireHexKey(raw.rawKey1, flag: "--key") ?? randomUInt64()
        var keys: [UInt64] = [key1]
        if raw.layered {
            let key2 = requireHexKey(raw.rawKey2, flag: "--key2") ?? randomUInt64()
            keys.append(key2)
        } else if raw.rawKey2 != nil {
            failObfuscate("--key2 requires --layered")
        }
        return ObfuscateOptions(plaintext: text, keys: keys, format: raw.format, ident: raw.ident)
    }

    private static func isValidAlIdentifier(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first else { return false }
        let isStart =
            (first.value >= 65 && first.value <= 90)
            || (first.value >= 97 && first.value <= 122)
            || first.value == 95
        guard isStart else { return false }
        return name.unicodeScalars.allSatisfy { s in
            (s.value >= 65 && s.value <= 90)
                || (s.value >= 97 && s.value <= 122)
                || (s.value >= 48 && s.value <= 57)
                || s.value == 95
        }
    }

    private static func requireHexKey(_ raw: String?, flag: String) -> UInt64? {
        guard let raw else { return nil }
        let cleaned = raw.replacingOccurrences(of: "_", with: "")
        let digits =
            (cleaned.hasPrefix("0x") || cleaned.hasPrefix("0X"))
            ? String(cleaned.dropFirst(2))
            : cleaned
        guard !digits.isEmpty, let value = UInt64(digits, radix: 16) else {
            failObfuscate("invalid hexadecimal \(flag) '\(raw)'")
        }
        return value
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
