/// E2E Regression Suite — Canonical `lowerCamelCase` `@trustedBoundary(...)` & `BoundaryAudit` (`t699`/`t710`).
///
/// Verifies that:
/// 1. `@trustedBoundary` and `@trustedBoundary("posix")` parse, verify, and execute cleanly in `proven mod`
///    (including alongside `Equatable` / `@derive` triggers).
/// 2. `SynthCore.validateAttributes` accepts `@trustedBoundary(...)` while fail-closing on
///    unknown `@bogus_attr`, unclosed `@trustedBoundary(`, and legacy snake_case `@trusted_boundary`.
/// 3. `BoundaryAudit.verifyTrustedBoundaries` enforces `[security.trusted_boundaries]` allowlists on
///    `@trustedBoundary("posix")` functions (matching `std/io/mmap.al`'s `openReadOnlyShared`).
mod compiler.tests.t_trusted_boundary_attr

use compiler.emit.synth_core
use compiler.verify.boundary_audit
use al.std.io.mmap

/// Sample struct combining `Equatable` synthesis + `@trustedBoundary("posix")` method in one module.
pub struct BoundaryDemo: Equatable {
    pub let fd: i32

    @trustedBoundary("posix")
    pub static fun openSimulated(_ fd: i32) -> BoundaryDemo
    spec { effects no_alloc, no_recursion } {
        BoundaryDemo(fd: fd)
    }

    @trustedBoundary
    pub static fun closeSimulated(_ fd: i32) -> bool
    spec { effects no_alloc, no_recursion } {
        fd >= 0
    }
}

test "t710: @trustedBoundary(\"posix\") compiles, runs, rejects legacy @trusted_boundary, and enforces allowlist" {
    let a: BoundaryDemo = BoundaryDemo.openSimulated(7)
    let b: BoundaryDemo = BoundaryDemo.openSimulated(7)
    expect(a == b && BoundaryDemo.closeSimulated(a.fd))
    expect(MmapFlags.protRead == 1 && MmapFlags.mapShared == 1)

    // Attribute validator accepts bare & parameterized @trustedBoundary, even mixed with @derive(Observable),
    // and rejects @bogus_attr, unclosed @trustedBoundary(, and legacy snake_case @trusted_boundary.
    let mixedOk: Span<u8> = b"proven mod m\n@derive(Observable)\npub struct S { pub var v: i64 }\n@trustedBoundary(\"posix\")\npub fun openWrap() -> i32 { 0 }\n@trustedBoundary\npub fun closeWrap() -> i32 { 0 }\n"
    expect(SynthCore.validateAttributes(mixedOk) == 0)

    let badUnclosed: Span<u8> = b"mod m\n@trustedBoundary(\"posix\"\npub fun f() {}\n"
    expect(SynthCore.validateAttributes(badUnclosed) == 2)

    let badLegacySnake: Span<u8> = b"mod m\n@trusted_boundary(\"posix\")\npub fun f() {}\n"
    expect(SynthCore.validateAttributes(badLegacySnake) == 2)

    let badAfterTrusted: Span<u8> = b"mod m\n@trustedBoundary(\"posix\")\npub fun ok() {}\n@bogus_attr\npub fun nope() {}\n"
    expect(SynthCore.validateAttributes(badAfterTrusted) == 4)

    // BoundaryAudit enforces [security.trusted_boundaries] allowlist on std/io/mmap.al pattern
    let mmapLike: Span<u8> = b"proven mod al.std.io.mmap\n@trustedBoundary(\"posix\")\npub static fun openReadOnlyShared(_ p: Str) -> i32 { 0 }\n"
    let tomlAllow: Span<u8> = b"[security.trusted_boundaries]\nopenReadOnlyShared = \"allow\"\n"
    let tomlDeny: Span<u8> = b"[security.trusted_boundaries]\notherFn = \"allow\"\n"
    var counts = Span<u32>(stack: 3)
    expect(BoundaryAudit.verifyTrustedBoundaries(mmapLike, tomlAllow, strict: true, &counts))
    expect(counts[0] == 1 && counts[1] == 1 && counts[2] == 0)
    expect(!BoundaryAudit.verifyTrustedBoundaries(mmapLike, tomlDeny, strict: true, &counts))
    expect(counts[0] == 1 && counts[1] == 0 && counts[2] == 1)
}
