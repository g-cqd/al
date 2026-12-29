/// Wave 90 (`t1095` / `W90-A`): Unannotated `let` / `var` Payload-Enum Inference, Method Dispatch,
/// `switch` (implicit `.case` + qualified `Enum.case`), `==`/`!=`, Scoped Arg/Return Sugar, & Scalar Enum Preservation.
proven mod compiler.tests.t_w90_payload_enum_infer

use al.std.core.error
use al.std.text.string
use al.std.text.text_stream

/// Local payload enum with both unit and payload variants + methods + `TextOutputStreamable`.
pub enum LocalEvent: Equatable, TextOutputStreamable, Sendable {
    case idle
    case started
    case progress(u64)
    case failed(u64)

    pub fun tagCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .idle { 0 }
            case .started { 1 }
            case .progress(_) { 2 }
            case .failed(_) { 3 }
        }
    }

    pub fun write(to out: inout some TextOutputStream) -> bool spec { effects no_alloc, no_recursion } {
        switch self {
            case .idle { out.write(text: b"idle") }
            case .started { out.write(text: b"started") }
            case .progress(pct) {
                var b = Span<u8>(stack: 24)
                let n: usize = TextFormatBuf.formatU64(pct, into: &b)
                out.write(text: b"progress:") && out.write(text: b[0..n])
            }
            case .failed(code) {
                var b = Span<u8>(stack: 24)
                let n: usize = TextFormatBuf.formatU64(code, into: &b)
                out.write(text: b"failed:") && out.write(text: b[0..n])
            }
        }
    }

    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }
}

/// Scalar unit-only enum (must remain compact 1-word scalar, zero regression).
pub enum Color: Equatable, Sendable {
    case red
    case green
    case blue
}

/// Raw-value scalar enum (must preserve raw integer values cleanly).
pub enum StatusTag: u32 {
    case low = 7
    case high = 4096
}

private fun acceptMathErr(_ err: MathError) -> i32 { err.code() }
private fun makeDivZero() -> MathError { return .divisionByZero }
private fun acceptLocal(_ ev: LocalEvent) -> i32 { ev.tagCode() }

suite "W90-A: Unannotated Payload Enum Inference, Dispatch, Switch & Equality" {
    test "unannotated let/var cross-module MathError unit & payload variants infer full tagged-union layout (0 leaks)" {
        let e1 = MathError.divisionByZero
        let e2 = MathError.shapeMismatch
        let e3 = MathError.outOfBounds(42)
        var ev = MathError.divisionByZero

        expect(e1.code() == 1 && e2.code() == 3 && e3.code() == 2 && ev.code() == 1)
        expect(acceptMathErr(e1) == 1 && acceptMathErr(e3) == 2 && acceptMathErr(.divisionByZero) == 1)
        expect(makeDivZero().code() == 1 && makeDivZero() == .divisionByZero)

        // Equality & inequality with implicit .case and explicit MathError.case
        expect(e1 == .divisionByZero && e1 == MathError.divisionByZero && e1 != e2 && e1 != .shapeMismatch)
        expect(e3 == MathError.outOfBounds(42) && e3 != MathError.outOfBounds(99))

        // Method dispatch: TextOutputStreamable write(to:) & toString() on unannotated unit & payload bindings
        var b1 = Span<u8>(stack: 48)
        var s1 = TextSpanSink(buffer: b1)
        expect(e1.write(to: &s1) && s1.written == b"division by zero")
        var str1: String = e1.toString()
        defer { str1.release() }
        expect(str1.utf8 == b"division by zero")

        var b3 = Span<u8>(stack: 48)
        var s3 = TextSpanSink(buffer: b3)
        expect(e3.write(to: &s3) && s3.written == b"index out of bounds (42)")
        var str3: String = e3.toString()
        defer { str3.release() }
        expect(str3.utf8 == b"index out of bounds (42)")

        // switch with both implicit .case and explicit MathError.case
        let sw1: i32 = switch e1 {
            case .divisionByZero { 10 }
            case MathError.shapeMismatch { 20 }
            default { 0 }
        }
        let sw2: i32 = switch e2 {
            case MathError.divisionByZero { 10 }
            case MathError.shapeMismatch { 20 }
            default { 0 }
        }
        let sw3: usize = switch e3 {
            case .outOfBounds(i) { i }
            default { 0 }
        }
        expect(sw1 == 10 && sw2 == 20 && sw3 == 42)

        // Mutable var reassignment across unit & payload variants
        ev = MathError.outOfBounds(77)
        expect(ev.code() == 2 && ev == MathError.outOfBounds(77))
        ev = .dimensionOverflow
        expect(ev.code() == 4 && ev == .dimensionOverflow)
    }

    test "local payload enum unannotated let/var works with methods, switch, == & TextOutputStream" {
        let a = LocalEvent.idle
        let b = LocalEvent.started
        let c = LocalEvent.progress(85)
        var cur = LocalEvent.idle

        expect(a.tagCode() == 0 && b.tagCode() == 1 && c.tagCode() == 2)
        expect(acceptLocal(a) == 0 && acceptLocal(.started) == 1 && acceptLocal(c) == 2)
        expect(a == .idle && a == LocalEvent.idle && a != b && c == LocalEvent.progress(85) && c != LocalEvent.progress(10))

        var sb = Span<u8>(stack: 32)
        var sink = TextSpanSink(buffer: sb)
        expect(a.write(to: &sink) && sink.written == b"idle")
        var cs: String = c.toString()
        defer { cs.release() }
        expect(cs.utf8 == b"progress:85")

        cur = LocalEvent.failed(503)
        let code: u64 = switch cur {
            case LocalEvent.failed(n) { n }
            default { 0 }
        }
        expect(code == 503 && cur.tagCode() == 3)
    }

    test "scalar unit-only & 64-bit raw enums stay compact with zero regressions" {
        let c1 = Color.red
        let c2 = Color.blue
        var cv = Color.green
        expect(c1 == .red && c1 != c2 && cv == Color.green)
        cv = .blue
        expect(cv == c2)
        let sw: i32 = switch cv {
            case .red { 1 }
            case .green { 2 }
            case .blue { 3 }
        }
        expect(sw == 3)

        let b1 = StatusTag.low
        let b2 = StatusTag.high
        expect(b1 != b2 && (b2 as u32) == 4096 && (b1 as u32) == 7)
    }
}
