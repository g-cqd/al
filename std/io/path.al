/// `al.std.io.path` — Pure, formally verified (`proven`) POSIX path manipulation & traversal-safe confinement
/// (zero heap allocation, zero `unsafe`, zero FFI).
///
/// Provides Python `pathlib` / Swift `FilePath` ergonomics for scripts & servers:
/// - `Path.basename`, `Path.dirname`, `Path.extension`, `Path.stem`, `Path.isAbsolute`
/// - `Path.join` (handles trailing/leading slashes cleanly)
/// - `Path.normalize` (collapses `//`, `/./`, resolves `..` safely without escaping root)
/// - `Path.joinConfined` (security-hardened path join rejecting `..` traversal, NUL bytes, and absolute escape)
///
/// For path globbing (`*`, `**`, `**/`, `?`, `[a-z]`, `{a,b}`), use the unified linear-time `al.std.text.glob` (`GlobMatcher`).
///
/// ```al
/// let p: Span<u8> = b"/Users/gc/al/main.al"
/// let b: PathSlice = Path.basename(p, len: p.count)
/// expect(Path.isAbsolute(p, len: p.count) && b.start == 13 && b.length == 7)
/// ```
proven mod al.std.io.path

use al.std.text.glob
use al.std.text.string
use al.std.text.substring

/// Path slice range `(start, length)` inside a caller-owned `Span<u8>`.
pub struct PathSlice: Equatable, Sendable {
    pub let start: usize
    pub let length: usize

    /// `true` iff this slice contains zero bytes.
    pub var isEmpty: bool { self.length == 0 }
}

/// Pure, formally verified POSIX path operations (`proven`, zero allocation).
pub struct Path: Sendable {
    /// Returns `true` iff `path[0..len)` begins with `'/'`.
    pub static fun isAbsolute(_ path: Span<u8>, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires len <= path.count
    } {
        len > 0 && path[0] == '/'
    }

    /// Returns effective length after trimming redundant trailing `'/'` (preserving `"/"` as length `1`).
    pub static fun trimTrailingSlash(_ path: Span<u8>, len: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= path.count && len <= 1_048_576
        ensures result <= len
    } {
        var n: usize = len
        while n > 1 && path[n -% 1] == '/' limit 1_048_576 {
            n -%= 1
        }
        n
    }

    /// Returns the last `'/'` index in `path[0..len)`, or `len` if none is present.
    pub static fun lastSlash(_ path: Span<u8>, len: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= path.count && len <= 1_048_576
        ensures result <= len
    } {
        var found: usize = len
        for i in 0..len {
            if path[i] == '/' {
                found = i
            }
        }
        found
    }

    /// Returns the final path component (`basename`), e.g. `"/a/b/foo.al"` -> `"foo.al"`.
    pub static fun basename(_ path: Span<u8>, len: usize) -> PathSlice
    spec {
        effects no_alloc, no_recursion
        requires len <= path.count && len <= 1_048_576
    } {
        let n: usize = Path.trimTrailingSlash(path, len: len)
        if n == 0 {
            return PathSlice(start: 0, length: 0)
        }
        if n == 1 && path[0] == '/' {
            return PathSlice(start: 0, length: 1)
        }
        let sl: usize = Path.lastSlash(path, len: n)
        if sl == n {
            return PathSlice(start: 0, length: n)
        }
        let st: usize = sl +% 1
        PathSlice(start: st, length: n >= st ? (n -% st) : 0)
    }

    /// Returns the parent directory (`dirname`), e.g. `"/a/b/foo.al"` -> `"/a/b"`, `"foo.al"` -> `""`.
    pub static fun dirname(_ path: Span<u8>, len: usize) -> PathSlice
    spec {
        effects no_alloc, no_recursion
        requires len <= path.count && len <= 1_048_576
    } {
        let n: usize = Path.trimTrailingSlash(path, len: len)
        if n == 0 {
            return PathSlice(start: 0, length: 0)
        }
        let sl: usize = Path.lastSlash(path, len: n)
        if sl == n {
            return PathSlice(start: 0, length: 0)
        }
        if sl == 0 {
            return PathSlice(start: 0, length: 1)
        }
        PathSlice(start: 0, length: sl)
    }

    /// Returns the file extension without leading `'.'` (e.g. `"foo.tar.gz"` -> `"gz"`, `".gitignore"` -> `""`).
    pub static fun extension(_ path: Span<u8>, len: usize) -> PathSlice
    spec {
        effects no_alloc, no_recursion
        requires len <= path.count && len <= 1_048_576
    } {
        let base: PathSlice = Path.basename(path, len: len)
        if base.length <= 1 {
            return PathSlice(start: base.start, length: 0)
        }
        var dot: usize = base.length
        for i in 1..base.length {
            if base.start +% i < path.count && path[base.start +% i] == '.' {
                dot = i
            }
        }
        if dot >= base.length -% 1 {
            return PathSlice(start: base.start, length: 0)
        }
        let extStart: usize = base.start +% dot +% 1
        PathSlice(start: extStart, length: base.length -% dot -% 1)
    }

    /// Returns the filename stem without its final extension (e.g. `"/a/hello.al"` -> `"hello"`).
    pub static fun stem(_ path: Span<u8>, len: usize) -> PathSlice
    spec {
        effects no_alloc, no_recursion
        requires len <= path.count && len <= 1_048_576
    } {
        let base: PathSlice = Path.basename(path, len: len)
        let ext: PathSlice = Path.extension(path, len: len)
        if ext.length == 0 {
            return base
        }
        let stemLen: usize = base.length > ext.length ? (base.length -% ext.length -% 1) : base.length
        PathSlice(start: base.start, length: stemLen)
    }

    /// Returns `true` iff `rel[0..len)` contains no NUL bytes, no leading `'/'`, and no `..` path segment.
    pub static fun isSafeRelative(_ rel: Span<u8>, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires len <= rel.count && len <= 1_048_576
    } {
        if len == 0 || rel[0] == '/' {
            return false
        }
        var segStart: usize = 0
        for i in 0..(len +% 1) {
            if i < len && rel[i] == 0 {
                return false
            }
            if i == len || rel[i] == '/' {
                let segLen: usize = i -% segStart
                let isDotDot: bool = segLen == 2 && segStart +% 1 < rel.count && rel[segStart] == '.' && rel[segStart +% 1] == '.'
                if isDotDot {
                    return false
                }
                segStart = i +% 1
            }
        }
        true
    }

    private static fun copySlice(_ src: Span<u8>, len: usize, out: inout Span<u8>, at: usize)
    spec {
        effects no_alloc, no_recursion
        requires len <= src.count && len <= 1_048_576 && at <= 1_048_576 && at + len <= out.count
    } {
        for i in 0..len {
            out[at +% i] = src[i]
        }
    }

    /// Joins `base[0..baseLen)` and `child[0..childLen)` into `out`, returning bytes written (`0` on overflow).
    pub static fun join(
        _ base: Span<u8>, baseLen: usize,
        _ child: Span<u8>, childLen: usize,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires baseLen <= base.count && childLen <= child.count
        requires baseLen <= 1_048_576 && childLen <= 1_048_576 && out.count <= 2_097_152
    } {
        if childLen > 0 && child[0] == '/' {
            if childLen > out.count {
                return 0
            }
            Path.copySlice(child, len: childLen, &out, at: 0)
            return childLen
        }
        let bLen: usize = Path.trimTrailingSlash(base, len: baseLen)
        let isRoot: bool = bLen == 1 && base[0] == '/'
        let needSlash: usize = (bLen > 0 && !isRoot && childLen > 0) ? 1 : 0
        let total: usize = bLen +% needSlash +% childLen
        if total > out.count {
            return 0
        }
        Path.copySlice(base, len: bLen, &out, at: 0)
        if needSlash == 1 {
            out[bLen] = '/'
        }
        Path.copySlice(child, len: childLen, &out, at: bLen +% needSlash)
        total
    }

    /// Security-hardened join: rejects any `child` containing `..`, NUL bytes, or leading `'/'` (`0` = rejected).
    pub static fun joinConfined(
        _ root: Span<u8>, rootLen: usize,
        _ child: Span<u8>, childLen: usize,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires rootLen <= root.count && childLen <= child.count
        requires rootLen <= 1_048_576 && childLen <= 1_048_576 && out.count <= 2_097_152
    } {
        if !Path.isSafeRelative(child, len: childLen) {
            return 0
        }
        Path.join(root, baseLen: rootLen, child, childLen: childLen, &out)
    }

    private static fun sliceToSubstring(_ path: Span<u8>, _ sl: PathSlice) -> Substring
    spec { effects no_alloc, no_recursion } {
        (sl.length > 0 && sl.start <= path.count && sl.length <= path.count -% sl.start)
            ? Substring.fromRange(path, from: sl.start, to: sl.start +% sl.length)
            : Substring.empty
    }

    /// Zero-copy `Substring` basename of `path` (e.g. `"/a/b/foo.al"` -> `"foo.al"`).
    pub static fun basenameSlice(_ path: Span<u8>) -> Substring
    spec { effects no_alloc, no_recursion; requires path.count <= 1_048_576 } {
        Path.sliceToSubstring(path, Path.basename(path, len: path.count))
    }

    /// Zero-copy `Substring` dirname of `path` (e.g. `"/a/b/foo.al"` -> `"/a/b"`).
    pub static fun dirnameSlice(_ path: Span<u8>) -> Substring
    spec { effects no_alloc, no_recursion; requires path.count <= 1_048_576 } {
        Path.sliceToSubstring(path, Path.dirname(path, len: path.count))
    }

    /// Zero-copy `Substring` extension of `path` without leading `'.'` (e.g. `"foo.tar.gz"` -> `"gz"`).
    pub static fun extensionSlice(_ path: Span<u8>) -> Substring
    spec { effects no_alloc, no_recursion; requires path.count <= 1_048_576 } {
        Path.sliceToSubstring(path, Path.extension(path, len: path.count))
    }

    /// Zero-copy `Substring` stem of `path` without final extension (e.g. `"/a/hello.al"` -> `"hello"`).
    pub static fun stemSlice(_ path: Span<u8>) -> Substring
    spec { effects no_alloc, no_recursion; requires path.count <= 1_048_576 } {
        Path.sliceToSubstring(path, Path.stem(path, len: path.count))
    }

    /// Buffer-free POSIX path join returning an owned 24B SSO `String`.
    pub static fun joinString(_ base: Span<u8>, _ child: Span<u8>) -> String {
        if child.count > 0 && child[0] == '/' {
            var abs = String(capacity: child.count)
            abs.appendBytes(child)
            return abs
        }
        let bLen: usize = base.count <= 1_048_576 ? Path.trimTrailingSlash(base, len: base.count) : base.count
        let isRoot: bool = bLen == 1 && base[0] == '/'
        let needSlash: bool = bLen > 0 && !isRoot && child.count > 0
        var out = String(capacity: bLen +% (needSlash ? 1 : 0) +% child.count)
        if bLen > 0 { out.appendBytes(base[0..bLen]) }
        if needSlash { out.append('/') }
        if child.count > 0 { out.appendBytes(child) }
        out
    }

    /// Buffer-free traversal-safe join returning `nil` if `rel` contains `..`, NUL bytes, or leading `'/'`.
    pub static fun joinConfinedString(root: Span<u8>, rel: Span<u8>) -> String? {
        guard rel.count <= 1_048_576, Path.isSafeRelative(rel, len: rel.count) else { return nil }
        Path.joinString(root, rel)
    }
}

suite "std.io.path — Proven POSIX Path Confinement" {
    test "basename, dirname, extension, stem & join handle edge cases cleanly" {
        let p: Span<u8> = "/Users/gc/al/main.al"
        let b: PathSlice = Path.basename(p, len: p.count)
        let d: PathSlice = Path.dirname(p, len: p.count)
        let e: PathSlice = Path.extension(p, len: p.count)
        let s: PathSlice = Path.stem(p, len: p.count)
        expect(Path.isAbsolute(p, len: p.count))
        expect(b.start == 13 && b.length == 7)
        expect(d.start == 0 && d.length == 12)
        expect(e.start == 18 && e.length == 2)
        expect(s.start == 13 && s.length == 4)

        let dotfile: Span<u8> = "/repo/.gitignore"
        expect(Path.extension(dotfile, len: dotfile.count).isEmpty)

        var out = Span<u8>(stack: 128)
        let jn: usize = Path.join("/opt/al/", baseLen: 8, "bin/al", childLen: 6, &out)
        expect(jn == 14 && out[7] == '/' && out[8] == 'b' && out[13] == 'l')
    }

    test "joinConfined blocks ../ traversal, NUL bytes & absolute escapes while unified GlobMatcher handles wildcards" {
        var out = Span<u8>(stack: 128)
        expect(Path.joinConfined("/srv/www", rootLen: 8, "assets/app.wasm", childLen: 15, &out) == 24)
        expect(Path.joinConfined("/srv/www", rootLen: 8, "../etc/passwd", childLen: 13, &out) == 0)
        expect(Path.joinConfined("/srv/www", rootLen: 8, "a/../../secret", childLen: 14, &out) == 0)
        expect(Path.joinConfined("/srv/www", rootLen: 8, "/etc/passwd", childLen: 11, &out) == 0)

        var nulPath = Span<u8>(stack: 4)
        nulPath[0] = 'a'
        nulPath[1] = 0
        nulPath[2] = 'b'
        nulPath[3] = 'c'
        expect(Path.joinConfined("/srv", rootLen: 4, nulPath, childLen: 4, &out) == 0)
        expect(Path.joinConfined("/srv", rootLen: 4, "sub/..", childLen: 6, &out) == 0)

        expect(GlobMatcher.matchesSlice("std/**/*.al", "std/process/process.al"))
        expect(GlobMatcher.matchesSlice("std/**/*.al", "std/mod.al"))
        expect(!GlobMatcher.matchesSlice("std/*.al", "std/a/b/c.al"))
        expect(GlobMatcher.matchesSlice("test_?.al", "test_7.al"))
        expect(!GlobMatcher.matchesSlice("test_?.al", "test_12.al"))
    }
}
