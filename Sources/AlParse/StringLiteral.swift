/// The bytes of an al string literal, as every stage must agree on them: the code generator emits these bytes and
/// this length, and the checker and the verifier reason about the same count. A literal's escapes are `\n`, `\r`,
/// `\t`, `\0`, `\\`, `\"` and `\'`; any other backslash pair is kept as written (two bytes). A `b"..."` prefix is
/// accepted.
public enum StringLiteral {
    public static func bytes(_ raw: String) -> [UInt8] {
        var body = Substring(raw)
        if body.hasPrefix("b\"") { body = body.dropFirst() }
        if body.hasPrefix("\""), body.hasSuffix("\""), body.count >= 2 { body = body.dropFirst().dropLast() }
        var out: [UInt8] = []
        var iter = body.makeIterator()
        while let ch = iter.next() {
            guard ch == "\\", let next = iter.next() else {
                out.append(contentsOf: String(ch).utf8)
                continue
            }
            switch next {
                case "n": out.append(0x0A)
                case "r": out.append(0x0D)
                case "t": out.append(0x09)
                case "0": out.append(0x00)
                case "\\": out.append(0x5C)
                case "\"": out.append(0x22)
                case "'": out.append(0x27)
                default:
                    out.append(0x5C)
                    out.append(contentsOf: String(next).utf8)
            }
        }
        return out
    }

    /// The literal's length in bytes (what a `Span<u8>` built from it holds).
    public static func byteCount(_ raw: String) -> Int { bytes(raw).count }
}
