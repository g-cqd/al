/// Wave 79 (`t1044` / `W79-E`): Chained Method Calls on Overloaded Struct-Returning Calls
/// (`SHA256.hash(x).toHexString()`, overloaded static/instance/free chains) AND
/// `UITheme.withAccent` `A11Y-002` + `A11Y-003` Compliance across all 48 Accent × Theme Combos.
proven mod compiler.tests.t_w79_chained_call_and_accent_a11y

use al.std.crypto.sha256
use al.std.text.string
use al.std.ui.a11y.audit
use al.std.ui.core.theme

/// Same-file value struct A for testing overloaded factory chains.
struct AlphaBox: Equatable, Sendable {
    let val: u64
    fun doubled() -> u64 spec { effects no_alloc, no_recursion } { self.val *% 2 }
    fun next() -> AlphaBox spec { effects no_alloc, no_recursion } { AlphaBox(val: self.val +% 1) }
    fun next(_ delta: u64) -> AlphaBox spec { effects no_alloc, no_recursion } { AlphaBox(val: self.val +% delta) }
}

/// Same-file value struct B returned by a different overload of the same factory name.
struct BetaBox: Equatable, Sendable {
    let tag: u64
    fun tripled() -> u64 spec { effects no_alloc, no_recursion } { self.tag *% 3 }
}

/// Overloaded static factory returning `void` (2-arg) vs `AlphaBox` (1-arg) vs `BetaBox` (labeled 1-arg).
struct BoxFactory: Sendable {
    static fun make(_ v: u64, out: inout Span<u64>) spec { effects no_alloc, no_recursion; requires out.count >= 1 } {
        out[0] = v
    }
    static fun make(_ v: u64) -> AlphaBox spec { effects no_alloc, no_recursion } { AlphaBox(val: v) }
    static fun make(beta v: u64) -> BetaBox spec { effects no_alloc, no_recursion } { BetaBox(tag: v) }
}

private fun buildBox(_ v: u64) -> AlphaBox spec { effects no_alloc, no_recursion } { AlphaBox(val: v) }
private fun buildBox(beta v: u64) -> BetaBox spec { effects no_alloc, no_recursion } { BetaBox(tag: v) }

suite "W79-E: Chained Calls on Overloaded Struct Returns & 48x UITheme.withAccent A11Y-002/003" {
    test "1. UITheme.withAccent passes A11yAuditor.auditTheme (0 violations) across all 8 macOS+TE accents x 6 themes (48 combos)" {
        let themes: Span<UITheme> = [
            UITheme.glassDark(),
            UITheme.glassLight(),
            UITheme.materialDark(),
            UITheme.materialLight(),
            UITheme.highContrastDark(),
            UITheme.highContrastLight()
        ]
        // macOS Blue, Purple, Pink, Red, Orange/TE, Yellow, Green, Graphite
        let accents: Span<u32> = [
            0x007A_FFFF, 0xAF52_DEFF, 0xFF2D_55FF, 0xFF3B_30FF,
            0xFF6B_1AFF, 0xFFD6_0AFF, 0x34C7_59FF, 0x8E8E_93FF
        ]
        var checked: u32 = 0
        for ti in 0..themes.count {
            let base: UITheme = themes[ti]
            for ai in 0..accents.count {
                let tinted: UITheme = base.withAccent(accents[ai])
                let rep: A11yAuditReport = A11yAuditor.auditTheme(
                    tinted,
                    increaseContrast: base.isHighContrast,
                    differentiateWithoutColor: base.isHighContrast
                )
                expect(rep.passed && rep.violationCount == 0 && rep.ruleMask == 0)
                checked +%= 1
            }
        }
        expect(checked == 48)
        // Live .system themes also pass all 8 A11yAuditor rules with 0 violations
        let sysGlass: UITheme = UITheme.system(materialKind: ThemeMaterialKind.glass, highContrast: false)
        let sysMat: UITheme = UITheme.system(materialKind: ThemeMaterialKind.material, highContrast: false)
        expect(A11yAuditor.auditTheme(sysGlass, increaseContrast: false, differentiateWithoutColor: false).passed)
        expect(A11yAuditor.auditTheme(sysMat, increaseContrast: false, differentiateWithoutColor: false).passed)
    }

    test "2. Chained method calls on overloaded static/instance/free struct-returning calls (incl. SHA256.hash().toHexString(), 0 leaks)" {
        // Cross-module overloaded static method (`SHA256.hash` has 2-arg void primary + 1-arg Digest32 overload!)
        var hex: String = SHA256.hash(b"abc").toHexString()
        expect(hex.count == 64 && hex.asSpan()[0..8] == b"ba7816bf")
        // Type-inferred binding also gets RAII cleanup with 0 leaks
        let hex2 = SHA256.hash(b"").toHexString()
        expect(hex2.count == 64 && hex2 == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        // Chained constant-time digest comparison directly on temporary returns
        expect(SHA256.hash(b"abc").constantTimeEquals(SHA256.hash(b"abc")))
        expect(!SHA256.hash(b"abc").constantTimeEquals(SHA256.hash(b"abd")))
        expect(SHA256.hash(b"abc").byte(at: 0) == 0xBA)

        // Same-file overloaded static factories returning void vs AlphaBox vs BetaBox
        expect(BoxFactory.make(21).doubled() == 42)
        expect(BoxFactory.make(beta: 7).tripled() == 21)

        // Multi-hop instance method chaining (including overloaded instance methods!)
        let start = AlphaBox(val: 10)
        expect(start.next().next().doubled() == 24)
        expect(start.next(5).next(3).doubled() == 36)
        expect(BoxFactory.make(5).next().next(4).doubled() == 20)

        // Overloaded free functions returning distinct structs
        expect(buildBox(11).doubled() == 22)
        expect(buildBox(beta: 9).tripled() == 27)

        // Cross-module UITheme method chaining (default args + chained withAccent)
        let chained: UITheme = UITheme.glassDark().withAccent(0x007A_FFFF).withAccent(0xFF6B_1AFF)
        expect(A11yAuditor.auditTheme(chained, increaseContrast: false, differentiateWithoutColor: false).passed)
    }
}
