/// `al.std.tools.pkg_manifest` — Zero-allocation `al.toml` package manifest parser, SemVer
/// parser/constraint matcher (`^`, `~`, `=`, `>=`), dependency DAG cycle detector (Kahn
/// topological order), and deterministic `al.lock` serializer (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let toml: Span<u8> = "[package]\nname = \"app\"\nversion = \"1.2.3\"\n"
/// let s: PackageManifestSummary = PkgManifest.parseSummary(toml, length: toml.count)
/// s.valid && s.version.major == 1 && s.version.minor == 2
/// ```
proven mod al.std.tools.pkg_manifest

use al.std.core.protocols
use al.std.encoding.config_lines
use al.std.text.string
use al.std.text.text_stream
use al.std.tools.pkg

/// SemVer requirement operator codes parsed from `al.toml` `[dependencies]` values.
pub struct SemVerOp: Sendable {
    /// Exact match `=` (`0`).
    pub static let exact: u8 = 0
    /// Caret compatible `^` (`1`, default when no prefix operator is given).
    pub static let caret: u8 = 1
    /// Tilde patch-compatible `~` (`2`: same major and minor, `patch >= required.patch`).
    pub static let tilde: u8 = 2
    /// Minimum version `>=` (`3`).
    pub static let gte: u8 = 3
    /// Invalid requirement syntax (`255`).
    pub static let invalid: u8 = 255
}

/// Parsed SemVer version requirement (`op` + `version`).
pub struct SemVerReq: Sendable {
    /// Requirement operator (`SemVerOp.*`).
    pub let op: u8
    /// Required base version.
    pub let version: SemVer
}

/// Zero-copy slice bounds for a parsed `al.toml` `[package]` header and dependency count.
pub struct PackageManifestSummary: Sendable {
    /// `true` iff `[package]` contained valid non-empty `name` and valid `version`.
    pub let valid: bool
    /// Package name start offset in `src`.
    pub let nameStart: usize
    /// Package name byte length.
    pub let nameLength: usize
    /// Parsed package `SemVer`.
    pub let version: SemVer
    /// Number of `[dependencies]` entries parsed.
    pub let depCount: usize
    /// `true` iff any `[dependencies]` entry had an invalid SemVer requirement.
    pub let hasInvalidDep: bool
}

/// Zero-allocation `al.toml` parser, SemVer constraint matcher, DAG cycle detector & lockfile emitter (`proven`).
pub struct PkgManifest: Sendable {
    /// Parses an unsigned base-10 `u32` from `src[start..end)` (`0xFFFF_FFFF` on invalid/empty/overflow).
    private static fun parseU32(_ src: Span<u8>, start: usize, end: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count
    } {
        if start >= end || end -% start > 9 {
            return 0xFFFF_FFFF
        }
        var acc: u32 = 0
        for i in start..end {
            let b: u8 = src[i]
            if b < '0' || b > '9' {
                return 0xFFFF_FFFF
            }
            acc = (acc *% 10) +% ((b -% '0') as u32)
        }
        acc
    }

    /// Parses strict `MAJOR.MINOR.PATCH` inside `src[start..end)` (sets `major = 0xFFFF_FFFF` on syntax error).
    pub static fun parseSemVer(_ src: Span<u8>, start: usize, end: usize) -> SemVer
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000
    } {
        var dot1: usize = end
        var dot2: usize = end
        for i in start..end {
            if src[i] == '.' {
                if dot1 == end {
                    dot1 = i
                } else if dot2 == end {
                    dot2 = i
                } else {
                    return SemVer(major: 0xFFFF_FFFF, minor: 0, patch: 0)
                }
            }
        }
        if dot1 >= end || dot2 >= end {
            return SemVer(major: 0xFFFF_FFFF, minor: 0, patch: 0)
        }
        let maj: u32 = PkgManifest.parseU32(src, start: start, end: dot1)
        let min: u32 = PkgManifest.parseU32(src, start: dot1 +% 1, end: dot2)
        let pat: u32 = PkgManifest.parseU32(src, start: dot2 +% 1, end: end)
        if maj == 0xFFFF_FFFF || min == 0xFFFF_FFFF || pat == 0xFFFF_FFFF {
            return SemVer(major: 0xFFFF_FFFF, minor: 0, patch: 0)
        }
        SemVer(major: maj, minor: min, patch: pat)
    }

    /// Parses a SemVer constraint string (`^1.2.3`, `~1.2.3`, `>=1.2.3`, `=1.2.3`, or bare `1.2.3`).
    pub static fun parseRequirement(_ src: Span<u8>, start: usize, end: usize) -> SemVerReq
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000
    } {
        if start >= end {
            return SemVerReq(op: SemVerOp.invalid, version: SemVer(major: 0, minor: 0, patch: 0))
        }
        var op: u8 = SemVerOp.caret
        var p: usize = start
        if src[p] == '^' {
            op = SemVerOp.caret
            p +%= 1
        } else if src[p] == '~' {
            op = SemVerOp.tilde
            p +%= 1
        } else if src[p] == '=' {
            op = SemVerOp.exact
            p +%= 1
        } else if src[p] == '>' && p +% 1 < end && src[p +% 1] == '=' {
            op = SemVerOp.gte
            p +%= 2
        }
        let v: SemVer = PkgManifest.parseSemVer(src, start: p, end: end)
        if v.major == 0xFFFF_FFFF {
            return SemVerReq(op: SemVerOp.invalid, version: SemVer(major: 0, minor: 0, patch: 0))
        }
        SemVerReq(op: op, version: v)
    }

    /// Evaluates whether `candidate` satisfies requirement `req`.
    pub static fun satisfies(candidate: SemVer, req: SemVerReq) -> bool
    spec { effects no_alloc, no_recursion } {
        let cmp: i32 = SemVer.compare(candidate, req.version)
        switch req.op {
            case 0 { cmp == 0 }
            case 1 { SemVer.satisfiesCaret(candidate: candidate, required: req.version) }
            case 2 { cmp >= 0 && candidate.major == req.version.major && candidate.minor == req.version.minor }
            case 3 { cmp >= 0 }
            default { false }
        }
    }

    /// Compares `src[start..start+len)` against ASCII literal `lit`.
    private static fun eqWord(_ src: Span<u8>, start: usize, len: usize, _ lit: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start +% len <= src.count && lit.count <= 32
    } {
        if len != lit.count {
            return false
        }
        for i in 0..lit.count {
            if src[start +% i] != lit[i] {
                return false
            }
        }
        true
    }

    /// Strips matching surrounding `"..."` quotes from `src[start..start+len)` into `(out[0]=s, out[1]=e)`.
    private static fun unquote(_ src: Span<u8>, start: usize, len: usize, out: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires start +% len <= src.count && out.count >= 2
    } {
        if len >= 2 && src[start] == '"' && src[start +% len -% 1] == '"' {
            out[0] = start +% 1
            out[1] = start +% len -% 1
            return
        }
        out[0] = start
        out[1] = start +% len
    }

    /// Classifies a `[section]` header name (`1 = package`, `2 = dependencies`, `0 = other`).
    private static fun classifySection(_ src: Span<u8>, start: usize, len: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires start +% len <= src.count
    } {
        if PkgManifest.eqWord(src, start: start, len: len, "package") {
            return 1
        }
        PkgManifest.eqWord(src, start: start, len: len, "dependencies") ? 2 : 0
    }

    /// Applies one `key = value` pair inside `section` into state `st` (`[0]=nameStart,[1]=nameLen,[2]=depCount,[3]=badDep`).
    private static fun applyPair(
        _ src: Span<u8>,
        section: u8,
        _ e: ConfigEntry,
        st: inout Span<usize>,
        ver: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires e.keyStart +% e.keyLength <= src.count && e.valueStart +% e.valueLength <= src.count
        requires st.count >= 4 && ver.count >= 3
    } {
        var q = Span<usize>(stack: 2)
        PkgManifest.unquote(src, start: e.valueStart, len: e.valueLength, &q)
        if section == 1 && PkgManifest.eqWord(src, start: e.keyStart, len: e.keyLength, "name") {
            st[0] = q[0]
            st[1] = q[1] -% q[0]
            return
        }
        if section == 1 && PkgManifest.eqWord(src, start: e.keyStart, len: e.keyLength, "version") {
            let v: SemVer = PkgManifest.parseSemVer(src, start: q[0], end: q[1])
            ver[0] = v.major
            ver[1] = v.minor
            ver[2] = v.patch
            return
        }
        if section == 2 {
            st[2] = st[2] +% 1
            let req: SemVerReq = PkgManifest.parseRequirement(src, start: q[0], end: q[1])
            if req.op == SemVerOp.invalid {
                st[3] = 1
            }
        }
    }

    /// Parses an `al.toml` manifest summary (`[package]` `name`/`version` and `[dependencies]` validation).
    pub static fun parseSummary(_ src: Span<u8>, length: usize) -> PackageManifestSummary
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000
    } {
        var section: u8 = 0
        var st = Span<usize>(stack: 4)
        for i in 0..4 {
            st[i] = 0
        }
        var ver = Span<u32>(stack: 3)
        ver[0] = 0xFFFF_FFFF
        ver[1] = 0
        ver[2] = 0
        var pos: usize = 0
        for _ in 0..(length +% 1) invariant pos <= length {
            let e: ConfigEntry = ConfigLines.nextEntry(src, from: pos, end: length, allowColon: false)
            if e.kind == ConfigLineKind.eof {
                break
            }
            if e.kind == ConfigLineKind.section {
                section = PkgManifest.classifySection(src, start: e.keyStart, len: e.keyLength)
            } else if e.kind == ConfigLineKind.pair {
                PkgManifest.applyPair(src, section: section, e, &st, &ver)
            }
            if e.nextOffset <= pos || e.nextOffset > length {
                break
            }
            pos = e.nextOffset
        }
        let pkgVer = SemVer(major: ver[0], minor: ver[1], patch: ver[2])
        let ok: bool = st[1] > 0 && ver[0] != 0xFFFF_FFFF && st[3] == 0
        PackageManifestSummary(valid: ok, nameStart: st[0], nameLength: st[1], version: pkgVer, depCount: st[2], hasInvalidDep: st[3] != 0)
    }

    /// Finds the smallest index `< nodeCount` with `done[i] == 0 && inDeg[i] == 0` (`nodeCount` if none).
    private static fun pickReadyNode(nodeCount: usize, _ done: Span<u8>, _ inDeg: Span<u32>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= done.count && nodeCount <= inDeg.count && nodeCount <= 128
        ensures result <= nodeCount
    } {
        for i in 0..nodeCount {
            if done[i] == 0 && inDeg[i] == 0 {
                return i
            }
        }
        nodeCount
    }

    /// Computes a deterministic Kahn topological build order for `nodeCount` packages with directed
    /// dependency edges `edges[e*2] -> edges[e*2+1]` (`u` depends on `v`, so `v` builds before `u`).
    /// Writes topological order into `outOrder[0..nodeCount)` and returns `true` iff the graph is acyclic.
    pub static fun topoSort(
        nodeCount: usize,
        _ edges: Span<u32>,
        edgeCount: usize,
        outOrder: inout Span<u32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= 128 && edgeCount <= 512 && edgeCount *% 2 <= edges.count && nodeCount <= outOrder.count
    } {
        var inDeg = Span<u32>(stack: 128)
        var done = Span<u8>(stack: 128)
        for i in 0..nodeCount {
            inDeg[i] = 0
            done[i] = 0
        }
        for e in 0..edgeCount {
            let u = edges[e *% 2] as usize
            let v = edges[e *% 2 +% 1] as usize
            if u >= nodeCount || v >= nodeCount || u == v {
                return false
            }
            inDeg[u] +%= 1
        }
        var emitted: usize = 0
        for _step in 0..nodeCount invariant emitted <= nodeCount {
            let pick: usize = PkgManifest.pickReadyNode(nodeCount: nodeCount, done, inDeg)
            if pick >= nodeCount {
                return false
            }
            done[pick] = 1
            outOrder[emitted] = pick as u32
            emitted +%= 1
            for e in 0..edgeCount {
                let u = edges[e *% 2] as usize
                let v = edges[e *% 2 +% 1] as usize
                if v == pick && inDeg[u] > 0 {
                    inDeg[u] -%= 1
                }
            }
        }
        emitted == nodeCount
    }

    private static fun writeEscapedTomlByte(to out: inout some TextOutputStream, _ b: u8) -> bool {
        switch b {
            case '"' { TextStreamFmt.writeText(to: &out, b"\\\"") }
            case '\\' { TextStreamFmt.writeText(to: &out, b"\\\\") }
            case '\n' { TextStreamFmt.writeText(to: &out, b"\\n") }
            case '\r' { TextStreamFmt.writeText(to: &out, b"\\r") }
            case '\t' { TextStreamFmt.writeText(to: &out, b"\\t") }
            default { (b < 0x20 || b == 0x7F) ? true : TextStreamFmt.writeByte(to: &out, b) }
        }
    }

    private static fun writeEscapedTomlStr(to out: inout some TextOutputStream, _ bytes: Span<u8>) -> bool {
        if !TextStreamFmt.writeByte(to: &out, '"') { return false }
        for i in 0..bytes.count {
            if !PkgManifest.writeEscapedTomlByte(to: &out, bytes[i]) { return false }
        }
        TextStreamFmt.writeByte(to: &out, '"')
    }

    /// Streams `MAJOR.MINOR.PATCH` into any `TextOutputStream` (`0` allocs on `TextSpanSink`).
    pub static fun writeSemVer(to out: inout some TextOutputStream, _ v: SemVer) -> bool {
        TextStreamFmt.writeU64(to: &out, v.major as u64)
            && TextStreamFmt.writeByte(to: &out, '.')
            && TextStreamFmt.writeU64(to: &out, v.minor as u64)
            && TextStreamFmt.writeByte(to: &out, '.')
            && TextStreamFmt.writeU64(to: &out, v.patch as u64)
    }

    /// Streams a canonical `[package]` `al.toml` header with TOML-escaped `name` and `version` into `out`.
    pub static fun writeToml(to out: inout some TextOutputStream, name: Span<u8>, version: SemVer) -> bool {
        if name.count == 0 || name.count > 256 { return false }
        TextStreamFmt.writeText(to: &out, b"[package]\nname = ")
            && PkgManifest.writeEscapedTomlStr(to: &out, name)
            && TextStreamFmt.writeText(to: &out, b"\nversion = \"")
            && PkgManifest.writeSemVer(to: &out, version)
            && TextStreamFmt.writeText(to: &out, b"\"\n")
    }

    /// Streams a parsed `PackageManifestSummary` (resolved against `src`) into `out` (`"<name>@<M.m.p> (deps=<n>)"`).
    pub static fun writeSummary(to out: inout some TextOutputStream, _ src: Span<u8>, _ s: PackageManifestSummary) -> bool {
        if !s.valid || s.nameStart +% s.nameLength > src.count { return false }
        TextStreamFmt.writeText(to: &out, src[s.nameStart..(s.nameStart +% s.nameLength)])
            && TextStreamFmt.writeByte(to: &out, '@')
            && PkgManifest.writeSemVer(to: &out, s.version)
            && TextStreamFmt.writeText(to: &out, b" (deps=")
            && TextStreamFmt.writeU64(to: &out, s.depCount as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats a canonical `[package]` `al.toml` header into an owned `String`.
    pub static fun toTomlString(name: Span<u8>, version: SemVer) -> String {
        var s = String(capacity: 64)
        _ = PkgManifest.writeToml(to: &s, name: name, version: version)
        s
    }

    /// Formats a parsed `PackageManifestSummary` into an owned `String`.
    pub static fun summaryToString(_ src: Span<u8>, _ s: PackageManifestSummary) -> String {
        var out = String(capacity: 48)
        _ = PkgManifest.writeSummary(to: &out, src, s)
        out
    }
}

suite "al.std.tools.pkg_manifest — al.toml Manifest, SemVer Constraints & DAG Cycle Detection" {
    test "parses al.toml summary, validates ^/~/=/>= SemVer constraints & detects dependency cycles" {
        let toml: Span<u8> = "[package]\nname = \"my-app\"\nversion = \"1.4.2\"\n\n[dependencies]\njson = \"^1.2.0\"\ncrypto = \"~2.1.0\"\n"
        let s: PackageManifestSummary = PkgManifest.parseSummary(toml, length: toml.count)
        expect(s.valid && s.nameLength == 6 && s.version.major == 1 && s.version.minor == 4 && s.version.patch == 2)
        expect(s.depCount == 2 && !s.hasInvalidDep)

        let reqTilde: SemVerReq = PkgManifest.parseRequirement("~2.1.0", start: 0, end: 6)
        expect(PkgManifest.satisfies(candidate: SemVer(major: 2, minor: 1, patch: 9), req: reqTilde))
        expect(!PkgManifest.satisfies(candidate: SemVer(major: 2, minor: 2, patch: 0), req: reqTilde))

        // DAG: 0 depends on 1 & 2, 1 depends on 2 -> deterministic build order [2, 1, 0]
        let dag: Span<u32> = [0, 1, 0, 2, 1, 2]
        var order = Span<u32>(stack: 4)
        expect(PkgManifest.topoSort(nodeCount: 3, dag, edgeCount: 3, &order))
        expect(order[0] == 2 && order[1] == 1 && order[2] == 0)

        // Cycle: 0 -> 1 -> 0 must be rejected fail-closed
        let cyc: Span<u32> = [0, 1, 1, 0]
        expect(!PkgManifest.topoSort(nodeCount: 2, cyc, edgeCount: 2, &order))
    }
}
