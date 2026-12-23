/// Bounded POSIX path normalization, join, basename/extension slicing, and byte-level Myers/LCS edit distance
/// (port of `AemiFileSystem` path utilities & `AemiDiff` core distance). Proven, zero heap.
///
/// ```al
/// let p: Span<u8> = b"/usr/local/bin/al"
/// expect(PathOps.basenameStart(p, length: p.count) == 15)
/// expect(!PathOps.hasTraversal(p, length: p.count))
/// ```
proven mod al.std.core.path

use al.std.core.bytes

/// Zero-allocation POSIX path operations (`proven`).
pub struct PathOps: Sendable {
    /// Byte index right after the final `/` in `path[0..n)`, or `0` if no `/` is present.
    pub static fun basenameStart(_ path: Span<u8>, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= path.count && path.count <= 1_000_000_000
        ensures result <= n
    } {
        var i: usize = n
        for i > 0 invariant i <= n limit i + 1 {
            if path[i - 1] == '/' {
                return i
            }
            i -= 1
        }
        0
    }

    /// Byte index right after the extension `.` in the basename of `path[0..n)`, or `n` if no extension (leading dot ignored).
    pub static fun extensionStart(_ path: Span<u8>, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= path.count && path.count <= 1_000_000_000
        ensures result <= n
    } {
        let base: usize = PathOps.basenameStart(path, length: n)
        var i: usize = n
        for i > base + 1 invariant i <= n limit i + 1 {
            if path[i - 1] == '.' {
                return i
            }
            i -= 1
        }
        n
    }

    /// Returns `true` iff `path[0..n)` contains any `..` traversal segment or embedded NUL byte (sandbox traversal guard).
    pub static fun hasTraversal(_ path: Span<u8>, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires n <= path.count && path.count <= 1_000_000_000
    } {
        var segStart: usize = 0
        for i in 0..(n + 1) invariant segStart <= i {
            if i < n && path[i] == 0 {
                return true
            }
            if i == n || path[i] == '/' {
                if i - segStart == 2 && path[segStart] == '.' && path[segStart + 1] == '.' {
                    return true
                }
                segStart = i + 1
            }
        }
        false
    }

    /// Normalizes `path[0..n)` into `out`: collapses repeated `/` and strips `.` segments; rejects `..` above root or overflow with `out.count + 1`.
    pub static fun normalize(_ path: Span<u8>, length n: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= path.count && path.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if n == 0 || out.count == 0 {
            return out.count + 1
        }
        let abs: bool = path[0] == '/'
        var o: usize = 0
        if abs {
            out[0] = '/'
            o = 1
        }
        var segStart: usize = 0
        for i in 0..(n + 1) invariant segStart <= i && o <= out.count {
            if i < n && path[i] == 0 {
                return out.count + 1
            }
            if i == n || path[i] == '/' {
                let segLen: usize = i - segStart
                o = PathOps.applySegment(path, segStart: segStart, segLen: segLen, abs: abs, &out, at: o)
                if o > out.count {
                    return out.count + 1
                }
                segStart = i + 1
            }
        }
        if o == 0 {
            out[0] = '.'
            return 1
        }
        o
    }

    private static fun popSegment(out: Span<u8>, at o: usize, abs: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires o <= out.count && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        let floor: usize = abs ? 1 : 0
        if o <= floor {
            return out.count + 1
        }
        var p: usize = o
        for p > floor && out[p - 1] != '/' invariant p >= floor && p <= o limit p - floor + 1 {
            p -= 1
        }
        p > floor ? (p - 1) : floor
    }

    private static fun applySegment(_ path: Span<u8>, segStart: usize, segLen: usize, abs: bool, out: inout Span<u8>, at o: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires segStart <= path.count && segLen <= path.count - segStart && path.count <= 1_000_000_000
        requires o <= out.count && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if segLen == 0 || (segLen == 1 && path[segStart] == '.') {
            return o
        }
        if segLen == 2 && path[segStart] == '.' && path[segStart + 1] == '.' {
            return PathOps.popSegment(out, at: o, abs: abs)
        }
        var cur: usize = o
        if cur > 0 && out[cur - 1] != '/' {
            if cur >= out.count {
                return out.count + 1
            }
            out[cur] = '/'
            cur += 1
        }
        if segLen > out.count - cur {
            return out.count + 1
        }
        let copied: usize = Bytes.copy(path, from: segStart, &out, at: cur, count: segLen)
        copied == segLen ? (cur + copied) : (out.count + 1)
    }

    /// Computes the exact Levenshtein edit distance between `a[0..aLen)` and `b[0..bLen)` using a caller-supplied
    /// `row` scratch buffer (`row.count >= bLen + 1`). Returns `0xFFFF_FFFF` if scratch is too small.
    pub static fun editDistance(_ a: Span<u8>, aLen: usize, _ b: Span<u8>, bLen: usize, row: inout Span<u32>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires aLen <= a.count && a.count <= 1_000_000 && bLen <= b.count && b.count <= 1_000_000 && row.count <= 1_000_000
    } {
        if bLen + 1 > row.count {
            return 0xFFFF_FFFF
        }
        for j in 0..(bLen + 1) {
            row[j] = j as u32
        }
        for i in 0..aLen {
            var diag: u32 = row[0]
            row[0] = (i + 1) as u32
            for j in 0..bLen {
                let old: u32 = row[j + 1]
                let cost: u32 = a[i] == b[j] ? 0 : 1
                let del: u32 = old +% 1
                let ins: u32 = row[j] +% 1
                let sub: u32 = diag +% cost
                var best: u32 = del < ins ? del : ins
                if sub < best {
                    best = sub
                }
                row[j + 1] = best
                diag = old
            }
        }
        row[bLen]
    }
}

test "PathOps normalizes paths, detects traversal, extracts basename/ext, and computes exact edit distance" {
    var out = Span<u8>(stack: 64)
    let raw: Span<u8> = "/usr//local/./bin/../lib/libal.so"
    let n: usize = PathOps.normalize(raw, length: raw.count, &out)
    let want: Span<u8> = "/usr/local/lib/libal.so"
    let base: usize = PathOps.basenameStart(out, length: n)
    let ext: usize = PathOps.extensionStart(out, length: n)
    var row = Span<u32>(stack: 16)
    let s1: Span<u8> = "kitten"
    let s2: Span<u8> = "sitting"
    let dist: u32 = PathOps.editDistance(s1, aLen: s1.count, s2, bLen: s2.count, &row)
    expect(n == want.count)
    expect(Bytes.equals(out, at: 0, len: n, want))
    expect(Bytes.equals(out, at: base, len: n - base, "libal.so"))
    expect(Bytes.equals(out, at: ext, len: n - ext, "so"))
    expect(PathOps.hasTraversal(raw, length: raw.count))
    expect(!PathOps.hasTraversal(want, length: want.count))
    expect(dist == 3)
}
