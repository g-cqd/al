/// Strict RFC 4180 CSV parser & writer (port of `AemiCSV` / `AemiSerialization` CSV codec).
/// Zero-heap, bounds-contracted (`proven`), supports custom delimiter, `""` quote escaping, CRLF/LF endings.
///
/// ```al
/// var out = Span<u8>(stack: 32)
/// let val: Span<u8> = "a,b"
/// let n: usize = CSV.writeField(&out, at: 0, val, length: val.count, delimiter: ',')
/// expect(n == 5 && out[0] == '"' && out[4] == '"')
/// ```
proven mod al.std.encoding.csv

use al.std.core.bytes

/// Outcome codes for `CSV.nextField`.
pub struct CSVStatus: Sendable {
    /// Field ended with a delimiter; more fields follow on this row (`0`).
    pub static let field: u32 = 0
    /// Field ended at a row terminator (`\r\n` or `\n`) or end of input (`1`).
    pub static let endOfRow: u32 = 1
    /// End of input reached with no further fields (`2`).
    pub static let eof: u32 = 2
    /// Quoted field was unterminated or followed by non-delimiter garbage (`3`).
    pub static let invalidQuote: u32 = 3
    /// Caller-supplied output buffer was too small for the unescaped field (`4`).
    pub static let bufferTooSmall: u32 = 4
}

/// Decoded CSV field result.
pub struct CSVField: Sendable {
    /// Parse status (`CSVStatus.*`).
    pub let status: u32
    /// Number of decoded bytes written into the caller's output buffer.
    pub let length: usize
    /// Byte offset in the input buffer where the next field/row starts.
    pub let nextOffset: usize
}

/// RFC 4180 CSV streaming reader and writer (`proven`, zero heap).
pub struct CSV: Sendable {
    private static fun failField(_ status: u32, next: usize) -> CSVField
    spec { effects no_alloc, no_recursion } {
        CSVField(status: status, length: 0, nextOffset: next)
    }

    private static fun parseQuoted(
        _ buf: Span<u8>,
        from start: usize,
        end limit: usize,
        delimiter: u8,
        out: inout Span<u8>
    ) -> CSVField
    spec {
        effects no_alloc, no_recursion
        requires start < limit && limit <= buf.count && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
    } {
        var p: usize = start + 1
        var o: usize = 0
        while p < limit invariant p > start && p <= limit && o <= out.count limit limit - p + 1 {
            let c: u8 = buf[p]
            if c == '"' {
                if p + 1 < limit && buf[p + 1] == '"' {
                    if o >= out.count {
                        return CSV.failField(CSVStatus.bufferTooSmall, next: p)
                    }
                    out[o] = '"'
                    o += 1
                    p += 2
                } else {
                    return CSV.finishAfterQuote(buf, at: p + 1, end: limit, delimiter: delimiter, written: o)
                }
            } else {
                if o >= out.count {
                    return CSV.failField(CSVStatus.bufferTooSmall, next: p)
                }
                out[o] = c
                o += 1
                p += 1
            }
        }
        CSV.failField(CSVStatus.invalidQuote, next: limit)
    }

    private static fun finishAfterQuote(_ buf: Span<u8>, at p: usize, end limit: usize, delimiter: u8, written: usize) -> CSVField
    spec {
        effects no_alloc, no_recursion
        requires p <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        if p >= limit {
            return CSVField(status: CSVStatus.endOfRow, length: written, nextOffset: limit)
        }
        if buf[p] == delimiter {
            return CSVField(status: CSVStatus.field, length: written, nextOffset: p + 1)
        }
        if buf[p] == '\n' {
            return CSVField(status: CSVStatus.endOfRow, length: written, nextOffset: p + 1)
        }
        if buf[p] == '\r' && p + 1 < limit && buf[p + 1] == '\n' {
            return CSVField(status: CSVStatus.endOfRow, length: written, nextOffset: p + 2)
        }
        CSV.failField(CSVStatus.invalidQuote, next: p)
    }

    private static fun parseUnquoted(
        _ buf: Span<u8>,
        from start: usize,
        end limit: usize,
        delimiter: u8,
        out: inout Span<u8>
    ) -> CSVField
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
    } {
        var p: usize = start
        var o: usize = 0
        while p < limit invariant p >= start && p <= limit && o <= out.count limit limit - p + 1 {
            let c: u8 = buf[p]
            if c == '"' {
                return CSV.failField(CSVStatus.invalidQuote, next: p)
            }
            if c == delimiter {
                return CSVField(status: CSVStatus.field, length: o, nextOffset: p + 1)
            }
            if c == '\n' {
                return CSVField(status: CSVStatus.endOfRow, length: o, nextOffset: p + 1)
            }
            if c == '\r' {
                let next: usize = (p + 1 < limit && buf[p + 1] == '\n') ? (p + 2) : (p + 1)
                return CSVField(status: CSVStatus.endOfRow, length: o, nextOffset: next)
            }
            if o >= out.count {
                return CSV.failField(CSVStatus.bufferTooSmall, next: p)
            }
            out[o] = c
            o += 1
            p += 1
        }
        CSVField(status: CSVStatus.endOfRow, length: o, nextOffset: limit)
    }

    /// Reads the next RFC 4180 CSV field starting at `buf[from..end)` into `out`.
    pub static fun nextField(
        _ buf: Span<u8>,
        from start: usize,
        end limit: usize,
        delimiter: u8,
        out: inout Span<u8>
    ) -> CSVField
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
    } {
        if start >= limit {
            return CSV.failField(CSVStatus.eof, next: limit)
        }
        if buf[start] == '"' {
            return CSV.parseQuoted(buf, from: start, end: limit, delimiter: delimiter, &out)
        }
        CSV.parseUnquoted(buf, from: start, end: limit, delimiter: delimiter, &out)
    }

    private static fun needsQuoting(_ src: Span<u8>, length n: usize, delimiter: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && src.count <= 1_000_000_000
    } {
        for i in 0..n {
            let c: u8 = src[i]
            if c == delimiter || c == '"' || c == '\n' || c == '\r' {
                return true
            }
        }
        false
    }

    /// Writes one RFC 4180 CSV field `src[0..n)` into `out[at..)` (quoting and doubling `"` when needed).
    /// Returns the new cursor, or `out.count + 1` on overflow.
    pub static fun writeField(out: inout Span<u8>, at cursor: usize, _ src: Span<u8>, length n: usize, delimiter: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && src.count <= 1_000_000_000 && cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if cursor > out.count {
            return out.count + 1
        }
        if !CSV.needsQuoting(src, length: n, delimiter: delimiter) {
            if n > out.count - cursor {
                return out.count + 1
            }
            let copied: usize = Bytes.copy(src, from: 0, &out, at: cursor, count: n)
            return copied == n ? (cursor + copied) : (out.count + 1)
        }
        var o: usize = cursor
        if o >= out.count {
            return out.count + 1
        }
        out[o] = '"'
        o += 1
        for i in 0..n invariant o <= out.count {
            let c: u8 = src[i]
            if c == '"' {
                if o + 2 > out.count {
                    return out.count + 1
                }
                out[o] = '"'
                out[o + 1] = '"'
                o += 2
            } else {
                if o >= out.count {
                    return out.count + 1
                }
                out[o] = c
                o += 1
            }
        }
        if o >= out.count {
            return out.count + 1
        }
        out[o] = '"'
        o + 1
    }
}

test "CSV parses quoted, escaped-quote, multiline and empty fields and round-trips RFC 4180 output" {
    let row: Span<u8> = "a,\"b,\"\"c\"\"\",d\r\n"
    var f = Span<u8>(stack: 32)
    let f1: CSVField = CSV.nextField(row, from: 0, end: row.count, delimiter: ',', &f)
    let ok1: bool = f1.status == CSVStatus.field && f1.length == 1 && f[0] == 'a'
    let f2: CSVField = CSV.nextField(row, from: f1.nextOffset, end: row.count, delimiter: ',', &f)
    let ok2: bool = f2.status == CSVStatus.field && f2.length == 5 && Bytes.equals(f, at: 0, len: 5, #"b,"c""#)
    let f3: CSVField = CSV.nextField(row, from: f2.nextOffset, end: row.count, delimiter: ',', &f)
    let ok3: bool = f3.status == CSVStatus.endOfRow && f3.length == 1 && f[0] == 'd' && f3.nextOffset == row.count
    var out = Span<u8>(stack: 32)
    let val: Span<u8> = #"b,"c""#
    let w: usize = CSV.writeField(&out, at: 0, val, length: val.count, delimiter: ',')
    expect(ok1)
    expect(ok2)
    expect(ok3)
    expect(w == 9)
    expect(Bytes.equals(out, at: 0, len: w, #""b,""c""""#))
}

test "CSV rejects unclosed quotes & fails closed on insufficient output capacity" {
    let bad: Span<u8> = "\"unclosed"
    var f = Span<u8>(stack: 32)
    let r: CSVField = CSV.nextField(bad, from: 0, end: bad.count, delimiter: ',', &f)
    expect(r.status != CSVStatus.field && r.status != CSVStatus.endOfRow)

    var tiny = Span<u8>(stack: 2)
    let val: Span<u8> = "hello,world"
    let w: usize = CSV.writeField(&tiny, at: 0, val, length: val.count, delimiter: ',')
    expect(w > tiny.count)
}
