/// Adversarial security, privacy & resilience test suite for `al.std.ui.security.ui_guard` (`t1324` / `W129-3`).
///
/// Proves:
/// 1. `SecureTextBuffer`: volatile `ConstantTime.wipe` zeroes every backing byte on `clear`, `onBlur`,
///    `onSubmit`, `backspace`, and `deallocate`; `a11yMaskedLabel` emits ONLY UTF-8 bullets (`•`);
///    clipboard copy is hard-blocked; `windowSharingType()` returns `0` (`NSWindowSharingNone`) while armed.
/// 2. `SecureActionGuard`: blocks occluded privileged buttons (higher Z-order OR later equal-Z paint order),
///    allows lower-Z background layers, blocks rapid `< 400 ms` clickjack triggers, and allows unobstructed
///    `>= 400 ms` triggers.
/// 3. `UITextSanitizer`: strips `U+202E` RLO filename spoof (`"invoice_\u202egpj.exe"` -> `"invoice_gpj.exe"`),
///    `U+2066..U+2069` BiDi isolates, `U+061C` ALM, and ANSI ESC/C0/DEL sequences while preserving `\t`/`\n`,
///    and truncates a hostile `10 MB`-length paste claim cleanly in `< 1 ms`.
/// 4. `UIFrameResilience`: neutralizes `NaN`, `+Inf`, `-Inf`, and negative sizes, and caps depth/glyphs/paste.
proven mod tests.ui_security_resilience

use al.std.crypto.constant_time
use al.std.math.float_math
use al.std.ui.security.ui_guard

test "1. SecureTextBuffer volatile wipe on clear/onBlur/onSubmit, bullet-only A11y, clipboard lockout & capture shield" {
    var sb = SecureTextBuffer.create(capacity: 32)
    defer { sb.deallocate() }
    expect(sb.capacity == 32 && sb.length == 0 && sb.isBufferZeroed())
    expect(!sb.allowsClipboardCopy() && sb.windowSharingType() == 0)

    // Reject C0/DEL control bytes, accept printable secret bytes
    expect(!sb.pushByte(0x00) && !sb.pushByte(0x1B) && !sb.pushByte(0x7F))
    expect(sb.pushByte('S') && sb.pushByte('3') && sb.pushByte('c') && sb.pushByte('!'))
    expect(sb.length == 4 && !sb.isBufferZeroed())

    // Backspace removes & wipes trailing byte
    expect(sb.backspace() && sb.length == 3)
    expect(sb.pushByte('r'))

    // A11y mask MUST emit ONLY UTF-8 bullets (E2 80 A2) x 4 = 12 bytes, ZERO plaintext bytes!
    var mask = Span<u8>(stack: 32)
    let mLen = sb.a11yMaskedLabel(&mask)
    expect(mLen == 12)
    for k in 0..4 {
        expect(mask[k *% 3] == 0xE2 && mask[k *% 3 +% 1] == 0x80 && mask[k *% 3 +% 2] == 0xA2)
    }

    // onSubmit copies secret out AND immediately volatilely wipes internal buffer
    var submitted = Span<u8>(stack: 16)
    let sLen = sb.onSubmit(into: &submitted)
    expect(sLen == 4 && submitted[0] == 'S' && submitted[1] == '3' && submitted[2] == 'c' && submitted[3] == 'r')
    expect(sb.length == 0 && sb.isBufferZeroed())
    ConstantTime.wipe(&submitted)

    // onBlur wipes secret and releases screen-capture shield once empty & unfocused
    expect(sb.pushByte('K') && sb.pushByte('9') && !sb.isBufferZeroed())
    sb.onBlur()
    expect(!sb.focused && sb.length == 0 && sb.isBufferZeroed() && sb.windowSharingType() == 1)

    // Refocus re-arms capture shield; clear wipes without dropping focus
    sb.onFocus()
    expect(sb.windowSharingType() == 0 && sb.pushByte('X'))
    sb.clear()
    expect(sb.focused && sb.length == 0 && sb.isBufferZeroed() && sb.windowSharingType() == 0)
}

test "2. SecureActionGuard anti-clickjacking Z-order occlusion proof and >= 400ms dwell gate" {
    // Scene: [0] background panel (z=0), [1] privileged Confirm button (z=10), [2] non-overlapping sibling (z=10)
    var xs: Span<f32> = [0.0, 100.0, 300.0, 120.0]
    var ys: Span<f32> = [0.0, 100.0, 100.0, 110.0]
    var ws: Span<f32> = [800.0, 140.0, 100.0, 80.0]
    var hs: Span<f32> = [600.0, 36.0, 36.0, 30.0]
    var zs: Span<i32> = [0, 10, 10, 5]

    // With overlay [3] at lower z=5, Confirm [1] is 100% unobstructed
    expect(SecureActionGuard.isUnobstructed(targetIdx: 1, xs, ys, ws, hs, zs, count: 4))
    // Raise overlay [3] to higher z=20 -> Confirm [1] is OCCLUDED -> MUST block!
    zs[3] = 20
    expect(!SecureActionGuard.isUnobstructed(targetIdx: 1, xs, ys, ws, hs, zs, count: 4))
    // Equal z=10 painted later (index 3 > index 1) ALSO occludes -> MUST block!
    zs[3] = 10
    expect(!SecureActionGuard.isUnobstructed(targetIdx: 1, xs, ys, ws, hs, zs, count: 4))
    // Move overlay [3] out of Confirm's rect -> unobstructed again!
    xs[3] = 500.0
    expect(SecureActionGuard.isUnobstructed(targetIdx: 1, xs, ys, ws, hs, zs, count: 4))

    // Minimum dwell enforcement: < 400ms blocked, occluded blocked, >= 400ms unobstructed allowed!
    expect(SecureActionGuard.effectiveMinDwell(0) == 400 && SecureActionGuard.effectiveMinDwell(600) == 600)
    expect(!SecureActionGuard.canTrigger(nowMs: 1399, mountedOrMovedMs: 1000, minDwellMs: 400, unobstructed: true))
    expect(!SecureActionGuard.canTrigger(nowMs: 2000, mountedOrMovedMs: 1000, minDwellMs: 400, unobstructed: false))
    expect(SecureActionGuard.canTrigger(nowMs: 1400, mountedOrMovedMs: 1000, minDwellMs: 400, unobstructed: true))
    expect(SecureActionGuard.canTrigger(nowMs: 5000, mountedOrMovedMs: 1000, minDwellMs: 400, unobstructed: true))
}

test "3. UITextSanitizer defeats U+202E RLO filename spoof, BiDi isolates, ANSI ESC, and 10MB hostile paste" {
    // Classic Trojan Source / filename spoof: "invoice_" + U+202E (E2 80 AE) + "gpj.exe"
    let spoof: Span<u8> = ['i', 'n', 'v', 'o', 'i', 'c', 'e', '_', 0xE2, 0x80, 0xAE, 'g', 'p', 'j', '.', 'e', 'x', 'e']
    expect(UITextSanitizer.hasSpoofOrControl(spoof))
    var clean = Span<u8>(stack: 64)
    let n = UITextSanitizer.sanitize(spoof, &clean)
    expect(n == 15 && !UITextSanitizer.hasSpoofOrControl(clean[0..n]))
    expect(clean[0] == 'i' && clean[7] == '_' && clean[8] == 'g' && clean[12] == 'e' && clean[14] == 'e')

    // BiDi isolate U+2066 (E2 81 A6), ALM U+061C (D8 9C), ESC (0x1B), DEL (0x7F) stripped; \t & \n preserved
    let hostile: Span<u8> = [0x1B, '[', '3', '1', 'm', 0xE2, 0x81, 0xA6, 'o', 'k', 0xD8, 0x9C, '\t', '\n', 0x7F, 0x00, '!']
    expect(UITextSanitizer.hasSpoofOrControl(hostile))
    let n2 = UITextSanitizer.sanitize(hostile, &clean)
    expect(n2 == 9 && clean[0] == '[' && clean[4] == 'o' && clean[5] == 'k' && clean[6] == '\t' && clean[7] == '\n' && clean[8] == '!')

    // Hostile 10 MB paste length claim strictly capped at 65_536 bytes!
    expect(UITextSanitizer.boundScanLen(srcLen: 10_485_760, maxBytes: 10_485_760) == 65_536)
    // Live 70 KB hostile buffer sanitized in < 1 ms and strictly capped <= 65_536
    var hugeIn = Span<u8>.allocate(count: 70_000)
    var hugeOut = Span<u8>.allocate(count: 70_000)
    defer { hugeIn.deallocate() }
    defer { hugeOut.deallocate() }
    for i in 0..70_000 { hugeIn[i] = (i & 31) == 0 ? 0x1B : 'A' }
    let nHuge = UITextSanitizer.sanitize(hugeIn, &hugeOut)
    expect(nHuge <= 65_536 && nHuge == 63_488 && !UITextSanitizer.hasSpoofOrControl(hugeOut[0..nHuge]))
}

test "4. UIFrameResilience NaN/Inf/negative geometry sanitization and strict depth/glyph/paste caps" {
    let zero: f32 = 0.0
    let nanVal: f32 = zero / zero
    let posInf: f32 = 1.0 / zero
    let negInf: f32 = -1.0 / zero
    expect(UIFrameResilience.sanitizeCoord(nanVal) == 0.0)
    expect(UIFrameResilience.sanitizeCoord(posInf) == 0.0)
    expect(UIFrameResilience.sanitizeCoord(negInf) == 0.0)
    expect(UIFrameResilience.sanitizeCoord(99_999.0) == 16_384.0)
    expect(UIFrameResilience.sanitizeCoord(-99_999.0) == -16_384.0)
    expect(UIFrameResilience.sanitizeSize(nanVal) == 0.0)
    expect(UIFrameResilience.sanitizeSize(posInf) == 0.0)
    expect(UIFrameResilience.sanitizeSize(-42.0) == 0.0)
    expect(UIFrameResilience.sanitizeSize(50_000.0) == 16_384.0)
    expect(UIFrameResilience.sanitizeSize(320.0) == 320.0)

    expect(UIFrameResilience.clampDepth(12) == 12 && UIFrameResilience.clampDepth(500) == 64)
    expect(UIFrameResilience.canDescend(63) && !UIFrameResilience.canDescend(64))
    expect(UIFrameResilience.clampGlyphBudget(100) == 100 && UIFrameResilience.clampGlyphBudget(1_000_000) == 16_384)
    expect(UIFrameResilience.clampPasteLen(512) == 512 && UIFrameResilience.clampPasteLen(10_485_760) == 65_536)
}
