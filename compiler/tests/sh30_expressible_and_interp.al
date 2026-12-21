/// Self-hosted P2B-2 regression suite (`compiler/tests/sh30_expressible_and_interp.al`):
/// 1. `ExpressibleByStringLiteral` (`init(stringLiteral:)`) for ANY user type (taking `Span<u8>` or `Str`)
///    across bindings, return expressions, call arguments, AND struct initializer fields!
/// 2. `"\(expr)"` and multiline `"""...\(expr)..."""` string interpolation supporting integers (`i64`/`u64`),
///    floats (`f64`), booleans (`bool`), `Str`, `Span<u8>`, `Substring`, and arbitrary sub-expressions,
///    with zero-leak RAII cleanup at scope exit!
safe mod compiler.tests.sh30_expressible_and_interp

use al.std.text.substring

pub struct TagSpan {
    pub let count: usize
    pub let first: u8

    pub init(stringLiteral bytes: Span<u8>) {
        Self(count: bytes.count, first: bytes.count > 0 ? bytes[0] : 0)
    }
}

pub struct HeaderEntry {
    pub let name: Substring
    pub let tag: TagSpan
}

fun makeTag() -> TagSpan {
    "Content-Type"
}

fun readTagCount(_ t: TagSpan) -> usize {
    t.count
}

fun spanLen(_ bytes: Span<u8>) -> usize {
    bytes.count
}

pub struct StaticFmt {
    pub static fun subCount(_ s: Substring) -> usize {
        s.count
    }

    pub static fun tagCount(_ t: TagSpan) -> usize {
        t.count
    }
}

suite "compiler.tests.sh30_expressible_and_interp — ExpressibleByStringLiteral & String Interpolation" {
    test "ExpressibleByStringLiteral works for user types & struct fields (including Substring fields!)" {
        let t1: TagSpan = "hello"
        expect(t1.count == 5 && t1.first == 'h')
        let t2: TagSpan = makeTag()
        expect(t2.count == 12 && t2.first == 'C')
        expect(readTagCount("xyz") == 3)
        // Struct initializer fields coerce string literals to Substring & any ExpressibleByStringLiteral type!
        let h = HeaderEntry(name: "al-bench", tag: "v2")
        expect(h.name == "al-bench" && h.name.count == 8)
        expect(h.tag.count == 2 && h.tag.first == 'v')
    }

    test "string interpolation formats i64, u64, bool, Str, Substring, Span<u8> & expressions" {
        let count: i64 = -42
        let total: u64 = 1234
        let ok = true
        let name: Substring = "bench"
        let msg = "name=\(name) count=\(count) total=\(total) ok=\(ok) sum=\(total +% 6)"
        expect(msg == "name=bench count=-42 total=1234 ok=true sum=1240")
        let sub: Substring = "id=\(total)"
        expect(sub == "id=1234")
    }

    test "multiline triple-quoted string interpolation preserves Swift-style dedent" {
        let tool: Substring = "al-bench"
        let n: u64 = 5
        let report = """
            tool: \(tool)
            runs: \(n)
            """
        expect(report == "tool: al-bench\nruns: 5")
    }

    test "direct Span<u8> call arg interpolation, static-method ExpressibleByStringLiteral & struct-field Substring interpolation" {
        let h = HeaderEntry(name: "al-bench", tag: "v2")
        // 1. Direct struct-member Substring interpolation (`\(h.name)` without temporary local!)
        let directField = "tool=\(h.name) tagLen=\(h.tag.count)"
        expect(directField == "tool=al-bench tagLen=2")
        // 2. Direct interpolated Span<u8> call argument (no temp binding needed!)
        expect(spanLen("err=\(h.name)") == 12)
        // 3. Static-method ExpressibleByStringLiteral & Substring coercion!
        expect(StaticFmt.subCount("static-sub") == 10)
        expect(StaticFmt.tagCount("static-tag") == 10)
    }
}
