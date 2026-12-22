/// W5 Red-TDD (Study 31 Zero-Global Thread-Safe Register `throws(E)` ABI — `1.23x`):
/// Throwing functions SHOULD return `{ val, errTag }` in registers with ZERO `@__al_err_flag` globals.
proven mod fixtures.verify.pco.w5_register_throws_abi

/// Typed error enum for strict ASCII digit decoding.
pub enum DigitError: Equatable, Sendable {
    /// Byte is outside `'0'..'9'`.
    case notDigit
}

/// Parses one ASCII decimal digit or throws `DigitError.notDigit` (target: zero `@__al_err_flag`).
pub fun pcoParseDigit(_ b: u8) throws(DigitError) -> u64
spec {
    effects no_alloc, no_recursion
} {
    if b < '0' || b > '9' {
        throw DigitError.notDigit
    }
    (b -% '0') as u64
}

/// Caller exercising both normal and error paths of `pcoParseDigit`.
pub fun pcoParseOrDefault(_ b: u8, fallback: u64) -> u64 {
    do {
        try pcoParseDigit(b)
    } catch _ {
        fallback
    }
}

suite "W5 Red-TDD — Zero-Global Register throws(E) ABI" {
    test "parses valid digits and catches invalid bytes cleanly" {
        expect(pcoParseOrDefault('7', fallback: 99) == 7)
        expect(pcoParseOrDefault('x', fallback: 99) == 99)
    }
}
