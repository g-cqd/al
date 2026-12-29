/// `al.std.encoding.front_matter` — Single-pass YAML (`---`) and TOML (`+++`) front-matter locator
/// and body splitter (`proven`, `no_alloc`, `no_recursion`), providing `AemiFrontMatter` parity.
///
/// Recognizes optional UTF-8 BOM, `\n` and `\r\n` line endings, `---` (YAML) and `+++` (TOML)
/// opening/closing fences with trailing horizontal whitespace, and fails closed on unclosed fences
/// or mismatched delimiters without allocating.
///
/// ```al
/// let doc: Span<u8> = "---\ntitle: Hi\n---\nBody"
/// let fm: FrontMatterSpan = FrontMatter.locate(doc, length: doc.count)
/// expect(fm.status == FrontMatterStatus.ok && fm.format == FrontMatterFormat.yaml)
/// ```
proven mod al.std.encoding.front_matter

use al.std.text.substring

/// Front-matter fence format detected at the head of a document.
pub struct FrontMatterFormat: Sendable {
    /// Document does not begin with a front-matter fence (`0`).
    pub static let none: u8 = 0
    /// YAML front matter delimited by `---` fences (`1`).
    pub static let yaml: u8 = 1
    /// TOML front matter delimited by `+++` fences (`2`).
    pub static let toml: u8 = 2
}

/// Outcome code returned by `FrontMatter.locate`.
pub struct FrontMatterStatus: Sendable {
    /// Front matter located cleanly (`0`).
    pub static let ok: u8 = 0
    /// Document has no opening front-matter fence; entire input is body (`1`).
    pub static let absent: u8 = 1
    /// Opening fence was present, but no matching closing fence was found before EOF (`2`).
    pub static let unclosed: u8 = 2
}

/// Zero-copy byte offsets of the front-matter payload and trailing document body.
pub struct FrontMatterSpan: Sendable {
    /// Extraction outcome (`FrontMatterStatus.*`).
    pub let status: u8
    /// Detected fence format (`FrontMatterFormat.*`).
    pub let format: u8
    /// Start byte offset of the raw front-matter content (after the opening fence line).
    pub let matterStart: usize
    /// Exclusive end byte offset of the raw front-matter content (before the closing fence line).
    pub let matterEnd: usize
    /// Start byte offset of the document body (immediately after the closing fence line).
    pub let bodyStart: usize
    /// Exclusive end byte offset of the document body (`length`).
    pub let bodyEnd: usize

    /// `true` iff a complete, well-formed front-matter block was found.
    pub var hasFrontMatter: bool { self.status == FrontMatterStatus.ok }

    /// Byte length of the front-matter payload.
    pub var matterLength: usize { self.matterEnd >= self.matterStart ? (self.matterEnd -% self.matterStart) : 0 }

    /// Byte length of the trailing document body.
    pub var bodyLength: usize { self.bodyEnd >= self.bodyStart ? (self.bodyEnd -% self.bodyStart) : 0 }

    /// Zero-copy `Substring` viewing the raw front-matter payload in `buf` (`no_alloc`).
    pub fun frontSlice(_ buf: Span<u8>) -> Substring
    spec { effects no_alloc, no_recursion } {
        let hi: usize = self.matterEnd <= buf.count ? self.matterEnd : buf.count
        let lo: usize = self.matterStart <= hi ? self.matterStart : hi
        Substring.fromRange(buf, from: lo, to: hi)
    }

    /// Zero-copy `Substring` viewing the trailing document body in `buf` (`no_alloc`).
    pub fun bodySlice(_ buf: Span<u8>) -> Substring
    spec { effects no_alloc, no_recursion } {
        let hi: usize = self.bodyEnd <= buf.count ? self.bodyEnd : buf.count
        let lo: usize = self.bodyStart <= hi ? self.bodyStart : hi
        Substring.fromRange(buf, from: lo, to: hi)
    }
}

/// Zero-allocation YAML/TOML front-matter parser (`proven`, `no_alloc`, `no_recursion`).
pub struct FrontMatter: Sendable {
    /// Checks whether `buf[pos..end)` ends the fence line (EOF, `\n`, or `\r\n`).
    private static fun finishLine(_ buf: Span<u8>, at p: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires p <= end && end <= buf.count && end <= 1_000_000_000
        ensures result >= p && result <= end +% 1
    } {
        if p == end {
            return end
        }
        if buf[p] == '\n' {
            return p +% 1
        }
        if buf[p] == '\r' && p +% 1 < end && buf[p +% 1] == '\n' {
            return p +% 2
        }
        end +% 1
    }

    /// Checks whether `buf[pos..end)` begins with three `fenceByte` characters followed only by
    /// optional spaces/tabs up to `\n`, `\r\n`, or EOF. Returns the offset immediately after the
    /// line terminator, or `end +% 1` when `pos` is not a valid fence line.
    private static fun matchFenceLine(_ buf: Span<u8>, at pos: usize, end: usize, fenceByte: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= buf.count && end <= 1_000_000_000
        ensures result >= pos && result <= end +% 1
    } {
        if end -% pos < 3 {
            return end +% 1
        }
        for k in 0..3 {
            if buf[pos +% k] != fenceByte {
                return end +% 1
            }
        }
        var p: usize = pos +% 3
        while p < end && (buf[p] == ' ' || buf[p] == '\t') invariant p >= pos +% 3 && p <= end limit (end -% p) +% 1 {
            p +%= 1
        }
        FrontMatter.finishLine(buf, at: p, end: end)
    }

    /// Advances `pos` to the first byte after the next `\n` (or `end` at EOF).
    private static fun nextLineStart(_ buf: Span<u8>, from pos: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= buf.count && end <= 1_000_000_000
        ensures result >= pos && result <= end
    } {
        var p: usize = pos
        while p < end && buf[p] != '\n' invariant p >= pos && p <= end limit (end -% p) +% 1 {
            p +%= 1
        }
        p < end ? p +% 1 : end
    }

    /// Scans forward line-by-line from `afterOpen` for a matching closing `fence` line.
    private static fun scanClosingFence(_ buf: Span<u8>, from afterOpen: usize, length: usize, fmt: u8, fence: u8) -> FrontMatterSpan
    spec {
        effects no_alloc, no_recursion
        requires afterOpen <= length && length <= buf.count && length <= 1_000_000_000
    } {
        var linePos: usize = afterOpen
        for _ in 0..(length -% afterOpen) +% 1 invariant linePos >= afterOpen && linePos <= length {
            if linePos >= length {
                break
            }
            let afterClose: usize = FrontMatter.matchFenceLine(buf, at: linePos, end: length, fenceByte: fence)
            if afterClose <= length {
                return FrontMatterSpan(
                    status: FrontMatterStatus.ok,
                    format: fmt,
                    matterStart: afterOpen,
                    matterEnd: linePos,
                    bodyStart: afterClose,
                    bodyEnd: length
                )
            }
            let nxt: usize = FrontMatter.nextLineStart(buf, from: linePos, end: length)
            if nxt <= linePos {
                break
            }
            linePos = nxt
        }
        FrontMatterSpan(
            status: FrontMatterStatus.unclosed,
            format: fmt,
            matterStart: afterOpen,
            matterEnd: length,
            bodyStart: length,
            bodyEnd: length
        )
    }

    /// Locates YAML (`---`) or TOML (`+++`) front matter at the start of `buf[0..length)`.
    /// Tolerates a leading UTF-8 BOM (`EF BB BF`) and both LF and CRLF line endings.
    pub static fun locate(_ buf: Span<u8>, length: usize) -> FrontMatterSpan
    spec {
        effects no_alloc, no_recursion
        requires length <= buf.count && length <= 1_000_000_000
    } {
        let start: usize = (length >= 3 && buf[0] == 0xEF && buf[1] == 0xBB && buf[2] == 0xBF) ? 3 : 0
        if start +% 3 <= length {
            if buf[start] == '-' {
                let afterOpen: usize = FrontMatter.matchFenceLine(buf, at: start, end: length, fenceByte: '-')
                if afterOpen <= length {
                    return FrontMatter.scanClosingFence(buf, from: afterOpen, length: length, fmt: FrontMatterFormat.yaml, fence: '-')
                }
            } else if buf[start] == '+' {
                let afterOpen: usize = FrontMatter.matchFenceLine(buf, at: start, end: length, fenceByte: '+')
                if afterOpen <= length {
                    return FrontMatter.scanClosingFence(buf, from: afterOpen, length: length, fmt: FrontMatterFormat.toml, fence: '+')
                }
            }
        }
        FrontMatterSpan(
            status: FrontMatterStatus.absent,
            format: FrontMatterFormat.none,
            matterStart: start,
            matterEnd: start,
            bodyStart: start,
            bodyEnd: length
        )
    }

    /// Convenience 1-argument overload locating YAML (`---`) or TOML (`+++`) front matter across all of `buf`.
    pub static fun locate(_ buf: Span<u8>) -> FrontMatterSpan
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 } {
        FrontMatter.locate(buf, length: buf.count)
    }
}

suite "al.std.encoding.front_matter — YAML & TOML Front Matter Locator" {
    test "locates YAML --- and TOML +++ front matter with LF, CRLF, BOM & empty blocks" {
        let yamlDoc: Span<u8> = "---\ntitle: Hello\ndraft: false\n---\n# Heading\n"
        let r1: FrontMatterSpan = FrontMatter.locate(yamlDoc, length: yamlDoc.count)
        expect(r1.hasFrontMatter && r1.format == FrontMatterFormat.yaml)
        expect(r1.matterLength == 26 && yamlDoc[r1.matterStart] == 't' && yamlDoc[r1.bodyStart] == '#')

        let tomlDoc: Span<u8> = "+++  \r\ntitle = \"al\"\r\n+++\r\nBody"
        let r2: FrontMatterSpan = FrontMatter.locate(tomlDoc, length: tomlDoc.count)
        expect(r2.hasFrontMatter && r2.format == FrontMatterFormat.toml)
        expect(r2.bodyLength == 4 && tomlDoc[r2.bodyStart] == 'B')

        let emptyFm: Span<u8> = "---\n---\nHi"
        let r3: FrontMatterSpan = FrontMatter.locate(emptyFm, length: emptyFm.count)
        expect(r3.hasFrontMatter && r3.matterLength == 0 && r3.bodyLength == 2)
    }

    test "distinguishes absent front matter from unclosed or mismatched fences fail-closed" {
        let plain: Span<u8> = "# Just Markdown\n---\n"
        let rPlain: FrontMatterSpan = FrontMatter.locate(plain, length: plain.count)
        expect(rPlain.status == FrontMatterStatus.absent && !rPlain.hasFrontMatter && rPlain.bodyLength == plain.count)

        let unclosed: Span<u8> = "---\ntitle: Oops\n"
        let rUnc: FrontMatterSpan = FrontMatter.locate(unclosed, length: unclosed.count)
        expect(rUnc.status == FrontMatterStatus.unclosed && rUnc.format == FrontMatterFormat.yaml)

        let mismatched: Span<u8> = "---\ntitle: Wrong\n+++\nBody"
        let rMis: FrontMatterSpan = FrontMatter.locate(mismatched, length: mismatched.count)
        expect(rMis.status == FrontMatterStatus.unclosed)
    }
}
