/// The bytes of an al string literal, as every stage must agree on them: the code generator emits these bytes and
/// this length, and the checker and the verifier reason about the same count.
///
/// Forms (from the language guide):
/// - `"..."`: escapes `\n`, `\r`, `\t`, `\0`, `\\`, `\"` and `\'`; any other backslash pair is kept as written.
/// - `#"..."#`, `##"..."##`: raw; a backslash is literal unless followed by as many `#` as the delimiter (`\#n`).
/// - `"""` and `#"""`: multiline; the line break after the opening delimiter and the one before the closing
///   delimiter are dropped, and each line loses the indentation of the closing delimiter's line.
/// - A `b` prefix (`b"..."`, `b#"..."#`) is accepted.
public enum StringLiteral {
    public static func bytes(_ raw: String) -> [UInt8] {
        var text = Array(raw.utf8)
        if text.first == UInt8(ascii: "b") { text.removeFirst() }
        let hashes = text.prefix { $0 == UInt8(ascii: "#") }.count
        let afterHashes = text.dropFirst(hashes)
        let isTriple = afterHashes.starts(with: Array("\"\"\"".utf8))
        let quotes = isTriple ? 3 : 1
        let closing = quotes + hashes
        guard afterHashes.count >= quotes, text.count >= hashes + quotes + closing else {
            return decodeEscapes(Array(raw.utf8), hashes: 0)  // not a delimited literal: decode it as written
        }
        var body = Array(text[(hashes + quotes) ..< (text.count - closing)])
        if isTriple { body = dedentMultiline(body) }
        return decodeEscapes(body, hashes: hashes)
    }

    /// The literal's length in bytes (what a `Span<u8>` built from it holds).
    public static func byteCount(_ raw: String) -> Int { bytes(raw).count }

    private static func decodeEscapes(_ body: [UInt8], hashes: Int) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(body.count)
        var i = 0
        while i < body.count {
            let isEscape =
                body[i] == UInt8(ascii: "\\") && i + 1 + hashes < body.count
                && body[(i + 1) ..< (i + 1 + hashes)].allSatisfy { $0 == UInt8(ascii: "#") }
            guard isEscape else {
                out.append(body[i])
                i += 1
                continue
            }
            let code = body[i + 1 + hashes]
            switch code {
                case UInt8(ascii: "n"): out.append(0x0A)
                case UInt8(ascii: "r"): out.append(0x0D)
                case UInt8(ascii: "t"): out.append(0x09)
                case UInt8(ascii: "0"): out.append(0x00)
                case UInt8(ascii: "\\"), UInt8(ascii: "\""), UInt8(ascii: "'"): out.append(code)
                default: out.append(contentsOf: body[i ... (i + 1 + hashes)])  // unknown escape: kept as written
            }
            i += 2 + hashes
        }
        return out
    }

    /// Drops the line break after `"""` and before the closing `"""`, and strips the closing line's indentation
    /// (spaces and tabs before the closing delimiter) from the start of every line. A `\r\n` line break counts as
    /// one break. When the closing delimiter shares a line with text (`"""\nhello"""`), that text is kept and no
    /// indentation is stripped.
    private static func dedentMultiline(_ body: [UInt8]) -> [UInt8] {
        var lines = body.split(separator: 0x0A, omittingEmptySubsequences: false)
            .map { line -> [UInt8] in
                line.last == 0x0D ? Array(line.dropLast()) : Array(line)
            }
        guard lines.count >= 2 else { return body }
        let isBlank: ([UInt8]) -> Bool = { $0.allSatisfy { $0 == 0x20 || $0 == 0x09 } }
        var indent: [UInt8] = []
        if let last = lines.last, isBlank(last) {
            indent = last
            lines.removeLast()
        }
        if let first = lines.first, isBlank(first) { lines.removeFirst() }
        let dedented = lines.map { line in line.starts(with: indent) ? Array(line.dropFirst(indent.count)) : line }
        return Array(dedented.joined(separator: [0x0A]))
    }
}
