/// E2E Regression Suite — `@trusted_boundary(...)` Attribute Recognition & `BoundaryAudit` Enforcement (`t699`).
///
/// Verifies that:
/// 1. `@trusted_boundary` and `@trusted_boundary("posix")` parse, verify, and execute cleanly in `proven mod`
///    (including alongside `Equatable` / `@derive` triggers).
/// 2. `DriverDerive.validateAttributesAllowTrusted` accepts `@trusted_boundary(...)` while STILL rejecting
///    unknown `@bogus_attr` and unclosed `@trusted_boundary(` with exact 1-based line numbers.
/// 3. `BoundaryAudit.verifyTrustedBoundaries` enforces `[security.trusted_boundaries]` allowlists on
///    `@trusted_boundary("posix")` functions (matching `std/io/mmap.al`'s `openReadOnlyShared`).
mod compiler.tests.t_trusted_boundary_attr

use compiler.driver.al_derive
use compiler.verify.boundary_audit
use al.std.io.mmap

/// Sample struct combining `Equatable` synthesis + `@trusted_boundary("posix")` method in one module.
pub struct BoundaryDemo: Equatable {
    pub let fd: i32

    @trusted_boundary("posix")
    pub static fun openSimulated(_ fd: i32) -> BoundaryDemo
    spec { effects no_alloc, no_recursion } {
        BoundaryDemo(fd: fd)
    }

    @trusted_boundary
    pub static fun closeSimulated(_ fd: i32) -> bool
    spec { effects no_alloc, no_recursion } {
        fd >= 0
    }
}

test "t699: @trusted_boundary(\"posix\") compiles, runs, allows std.io.mmap, and fails closed on @bogus_attr" {
    let a: BoundaryDemo = BoundaryDemo.openSimulated(7)
    let b: BoundaryDemo = BoundaryDemo.openSimulated(7)
    expect(a == b && BoundaryDemo.closeSimulated(a.fd))
    expect(MmapFlags.protRead == 1 && MmapFlags.mapShared == 1)

    // Attribute validator accepts bare & parameterized @trusted_boundary, even mixed with @derive(Observable),
    // and rejects @bogus_attr and unclosed @trusted_boundary( with exact 1-based line numbers.
    let mixedOk: Span<u8> = b"proven mod m\n@derive(Observable)\npub struct S { pub var v: i64 }\n@trusted_boundary(\"posix\")\npub fun openWrap() -> i32 { 0 }\n@trusted_boundary\npub fun closeWrap() -> i32 { 0 }\n"
    expect(DriverDerive.validateAttributesAllowTrusted(mixedOk) == 0)

    let badUnclosed: Span<u8> = b"mod m\n@trusted_boundary(\"posix\"\npub fun f() {}\n"
    expect(DriverDerive.validateAttributesAllowTrusted(badUnclosed) == 2)

    let badAfterTrusted: Span<u8> = b"mod m\n@trusted_boundary(\"posix\")\npub fun ok() {}\n@bogus_attr\npub fun nope() {}\n"
    expect(DriverDerive.validateAttributesAllowTrusted(badAfterTrusted) == 4)

    // BoundaryAudit enforces [security.trusted_boundaries] allowlist on std/io/mmap.al pattern
    let mmapLike: Span<u8> = b"proven mod al.std.io.mmap\n@trusted_boundary(\"posix\")\npub static fun openReadOnlyShared(_ p: Str) -> i32 { 0 }\n"
    let tomlAllow: Span<u8> = b"[security.trusted_boundaries]\nopenReadOnlyShared = \"allow\"\n"
    let tomlDeny: Span<u8> = b"[security.trusted_boundaries]\notherFn = \"allow\"\n"
    var counts = Span<u32>(stack: 3)
    expect(BoundaryAudit.verifyTrustedBoundaries(mmapLike, tomlAllow, strict: true, &counts))
    expect(counts[0] == 1 && counts[1] == 1 && counts[2] == 0)
    expect(!BoundaryAudit.verifyTrustedBoundaries(mmapLike, tomlDeny, strict: true, &counts))
    expect(counts[0] == 1 && counts[1] == 0 && counts[2] == 1)
}
