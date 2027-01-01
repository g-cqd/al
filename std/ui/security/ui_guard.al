/// `al.std.ui.security.ui_guard` — Beyond-SOTA UI Security, Privacy & Frame-Resilience Guardrails
/// (`proven`, `no_recursion`, zero-alloc hot paths, `al verify --strict-specs` RUP-certified).
///
/// Delivers four defenses absent from mainstream UI toolkits:
/// 1. `SecureTextBuffer` (`CWE-200` / `CWE-226`): volatile `ConstantTime.wipe` on `clear`, `onBlur`,
///    `onSubmit`, and `deallocate`; bullet-only `a11yMaskedLabel`; clipboard-copy lockout; and
///    macOS `NSWindowSharingNone (0)` screen-capture shield while armed.
/// 2. `SecureActionGuard`: Z-order occlusion proof (`isUnobstructed`) + RUP-verified `>= 400 ms`
///    minimum dwell gate (`canTrigger`) defeating clickjacking and timing-swap attacks.
/// 3. `UITextSanitizer`: strips Unicode BiDi spoofing controls (`U+202A..U+202E` RLO,
///    `U+2066..U+2069`, `U+061C`) and C0/ESC/DEL bytes with a `64 KiB` bounded paste cap.
/// 4. `UIFrameResilience`: `NaN`/`±Inf`/negative geometry sanitization + RUP-proved depth (`<= 64`),
///    glyph (`<= 16_384`), and paste (`<= 65_536`) caps for zero-crash `120 Hz` isolation.
///
/// ```al
/// var sb = SecureTextBuffer.create(capacity: 32)
/// defer { sb.deallocate() }
/// let ok1 = sb.pushByte('p') && sb.pushByte('w') && !sb.allowsClipboardCopy() && sb.windowSharingType() == 0
/// sb.onBlur()
/// expect(ok1 && sb.length == 0 && sb.isBufferZeroed())
/// ```
proven mod al.std.ui.security.ui_guard

use al.std.crypto.constant_time
use al.std.math.float_math

/// Secret-bearing text buffer with volatile `ConstantTime.wipe`, A11y bullet masking,
/// clipboard lockout, and `NSWindowSharingNone (0)` capture shielding (`0` leaks).
pub linear struct SecureTextBuffer: Releasable {
    var buf: Span<u8>
    /// Current secret byte length (`<= capacity`).
    pub var length: u32
    /// Allocated buffer capacity (`16..256` bytes).
    pub let capacity: u32
    /// Whether the secure field currently holds input focus.
    pub var focused: bool

    /// Clamps requested capacity strictly to `[16, 256]`.
    pub static fun clampCapacity(_ requested: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 16 && result <= 256
    } {
        if requested < 16 { return 16 }
        if requested > 256 { return 256 }
        requested
    }

    /// Pure RUP-certified macOS `NSWindowSharingType` policy: `0` (`NSWindowSharingNone`) when armed, else `1`.
    pub static fun sharingTypeForState(focused: bool, length: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 0 || result == 1
        ensures focused ==> result == 0
        ensures length > 0 ==> result == 0
    } {
        if focused { return 0 }
        if length > 0 { return 0 }
        1
    }

    /// Allocates a zeroed `SecureTextBuffer` (`capacity` clamped to `[16, 256]`).
    pub static fun create(capacity: u32 = 128) -> SecureTextBuffer {
        let cap: u32 = SecureTextBuffer.clampCapacity(capacity)
        var raw = Span<u8>.allocate(count: cap as usize)
        ConstantTime.wipe(&raw)
        SecureTextBuffer(buf: raw, length: 0, capacity: cap, focused: true)
    }

    /// Appends one printable non-control byte to the secret buffer (`false` if full or C0/DEL).
    pub mutating fun pushByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if b < 0x20 || b == 0x7F || self.length >= self.capacity || (self.length as usize) >= self.buf.count {
            return false
        }
        self.buf[self.length as usize] = b
        self.length +%= 1
        true
    }

    /// Deletes the trailing byte and immediately wipes its slot via `ConstantTime.wipe`.
    pub mutating fun backspace() -> bool
    spec { effects no_alloc, no_recursion } {
        if self.length == 0 || (self.length as usize) > self.buf.count { return false }
        let idx = (self.length -% 1) as usize
        var tail = self.buf[idx..(idx +% 1)]
        ConstantTime.wipe(&tail)
        self.length -%= 1
        true
    }

    /// Volatilely wipes every byte of backing storage (`ConstantTime.wipe`) and resets `length = 0`.
    pub mutating fun clear()
    spec { effects no_alloc, no_recursion } {
        ConstantTime.wipe(&self.buf)
        self.length = 0
    }

    /// Focus-loss handler: drops focus and volatilely wipes all secret bytes.
    pub mutating fun onBlur()
    spec { effects no_alloc, no_recursion } {
        self.focused = false
        self.clear()
    }

    /// Focus-gain handler: arms capture shielding (`windowSharingType() == 0`).
    pub mutating fun onFocus()
    spec { effects no_alloc, no_recursion } {
        self.focused = true
    }

    /// Copies the secret into `dest`, immediately volatilely wipes internal storage, and returns copied length.
    pub mutating fun onSubmit(into dest: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        let len = (self.length as usize) <= self.buf.count ? (self.length as usize) : self.buf.count
        let n = len < dest.count ? len : dest.count
        for i in 0..n { dest[i] = self.buf[i] }
        self.clear()
        n
    }

    /// Writes ONLY masked UTF-8 bullets (`•` = `E2 80 A2`) into `out` — NEVER leaks plaintext to `A11yTree` or logs.
    pub fun a11yMaskedLabel(out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        let chars = self.length as usize
        var dst: usize = 0
        for _ in 0..chars {
            if dst +% 3 > out.count { break }
            out[dst] = 0xE2
            out[dst +% 1] = 0x80
            out[dst +% 2] = 0xA2
            dst +%= 3
        }
        dst
    }

    /// Hard-blocks `⌘C`/`⌘X` clipboard export on secure text fields (always `false`).
    pub fun allowsClipboardCopy() -> bool
    spec {
        effects no_alloc, no_recursion
        ensures !result
    } { false }

    /// Returns macOS `NSWindowSharingType`: `0` (`NSWindowSharingNone`) while focused or non-empty, else `1` (`ReadOnly`).
    pub fun windowSharingType() -> u32
    spec { effects no_alloc, no_recursion } {
        SecureTextBuffer.sharingTypeForState(focused: self.focused, length: self.length)
    }

    /// Audits that every byte of backing storage is currently `0x00`.
    pub fun isBufferZeroed() -> bool
    spec { effects no_alloc, no_recursion } {
        var acc: u8 = 0
        for i in 0..self.buf.count { acc |= self.buf[i] }
        acc == 0
    }

    /// Volatilely wipes secret bytes before releasing heap storage (`0` leaks).
    pub consuming fun deallocate() {
        var b = self.buf
        ConstantTime.wipe(&b)
        b.deallocate()
    }
    /// `Releasable` conformance forwarding to `deallocate()`.
    pub consuming fun release() { self.deallocate() }
}

/// Anti-clickjacking Z-order occlusion proof and RUP-certified minimum-dwell trigger gate (`no_alloc`).
pub struct SecureActionGuard: Sendable {
    /// Minimum visible dwell duration before a privileged action may fire (`400 ms`).
    pub static let defaultMinDwellMs: u64 = 400

    /// Returns `true` iff a rectangle has finite coordinates and strictly positive width and height.
    pub static fun isValidRect(x: f32, y: f32, w: f32, h: f32) -> bool
    spec { effects no_alloc, no_recursion } {
        FloatMath.isFinite(x) && FloatMath.isFinite(y) && FloatMath.isFinite(w) && FloatMath.isFinite(h) && w > 0.0 && h > 0.0
    }

    /// Returns `true` iff two valid positive-extent rectangles `[x, x+w) x [y, y+h)` overlap.
    pub static fun rectsOverlap(
        ax: f32, ay: f32, aw: f32, ah: f32,
        bx: f32, by: f32, bw: f32, bh: f32
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !SecureActionGuard.isValidRect(x: ax, y: ay, w: aw, h: ah) { return false }
        if !SecureActionGuard.isValidRect(x: bx, y: by, w: bw, h: bh) { return false }
        ax < (bx + bw) && (ax + aw) > bx && ay < (by + bh) && (ay + ah) > by
    }

    /// Proves that `targetIdx` has finite positive bounds and ZERO higher-Z-order (or later equal-Z) overlapping rects.
    pub static fun isUnobstructed(
        targetIdx: u32,
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>,
        _ zOrders: Span<i32>, count: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires count <= xs.count && count <= ys.count && count <= ws.count && count <= hs.count && count <= zOrders.count
    } {
        let ti = targetIdx as usize
        if ti >= count { return false }
        let tx = xs[ti]
        let ty = ys[ti]
        let tw = ws[ti]
        let th = hs[ti]
        if !SecureActionGuard.isValidRect(x: tx, y: ty, w: tw, h: th) { return false }
        let tz = zOrders[ti]
        for j in 0..count {
            if j == ti { continue }
            let above = zOrders[j] > tz || (zOrders[j] == tz && j > ti)
            if above && SecureActionGuard.rectsOverlap(ax: tx, ay: ty, aw: tw, ah: th, bx: xs[j], by: ys[j], bw: ws[j], bh: hs[j]) {
                return false
            }
        }
        true
    }

    /// Enforces a hard `>= 400 ms` minimum dwell floor.
    pub static fun effectiveMinDwell(_ requestedMs: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result >= 400
    } {
        if requestedMs < 400 { return 400 }
        requestedMs
    }

    /// RUP-certified privileged-action trigger gate: refuses occluded or under-dwelled clicks.
    pub static fun canTrigger(
        nowMs: u64,
        mountedOrMovedMs: u64,
        minDwellMs: u64,
        unobstructed: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires minDwellMs >= 400 && mountedOrMovedMs <= 0x7FFF_FFFF_FFFF_FFFF && minDwellMs <= 0x0FFF_FFFF_FFFF_FFFF
        ensures !unobstructed ==> !result
        ensures nowMs < mountedOrMovedMs + minDwellMs ==> !result
    } {
        if !unobstructed { return false }
        if nowMs < mountedOrMovedMs + minDwellMs { return false }
        true
    }
}

/// Hostile-text defense stripping Unicode BiDi spoofing controls (`U+202A..U+202E`, `U+2066..U+2069`, `U+061C`)
/// and forbidden C0/ESC/DEL control bytes with a bounded `64 KiB` paste cap (`no_alloc`, `no_recursion`).
pub struct UITextSanitizer: Sendable {
    /// Hard maximum bytes scanned or accepted in a single paste (`65_536`).
    pub static let maxPasteBytes: usize = 65_536

    /// Returns `true` for forbidden C0/ESC/DEL control bytes (`< 0x20` except `\t`/`\n`, plus `0x7F`).
    pub static fun isForbiddenControl(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b < 0x20 && b != '\t' && b != '\n') || b == 0x7F
    }

    /// Returns `true` for `U+061C` Arabic Letter Mark (`D8 9C`).
    pub static fun isBidiAlm(_ b0: u8, _ b1: u8) -> bool
    spec { effects no_alloc, no_recursion } { b0 == 0xD8 && b1 == 0x9C }

    /// Returns `true` for `U+202A..U+202E` (`E2 80 AA..AE`, incl. RLO) or `U+2066..U+2069` (`E2 81 A6..A9`).
    pub static fun isBidiOverrideOrIsolate(_ b0: u8, _ b1: u8, _ b2: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b0 == 0xE2 && ((b1 == 0x80 && b2 >= 0xAA && b2 <= 0xAE) || (b1 == 0x81 && b2 >= 0xA6 && b2 <= 0xA9))
    }

    /// Clamps `maxBytes` strictly to `<= 65_536`.
    pub static fun boundScanLen(srcLen: usize, maxBytes: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= srcLen && result <= 65_536
    } {
        let cap: usize = maxBytes <= 65_536 ? maxBytes : 65_536
        if srcLen <= cap { return srcLen }
        cap
    }

    /// Strips BiDi spoofing sequences & forbidden C0/ESC/DEL controls from `src` into `out` (`0` allocs).
    pub static fun sanitize(_ src: Span<u8>, out: inout Span<u8>, maxBytes: usize = 65_536) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 65_536
    } {
        let lim = UITextSanitizer.boundScanLen(srcLen: src.count, maxBytes: maxBytes)
        var i: usize = 0
        var dst: usize = 0
        while i < lim && dst < out.count && dst < 65_536 invariant dst <= 65_536 limit 65_537 {
            let b = src[i]
            if i +% 2 < lim && UITextSanitizer.isBidiOverrideOrIsolate(b, src[i +% 1], src[i +% 2]) {
                i +%= 3
                continue
            }
            if i +% 1 < lim && UITextSanitizer.isBidiAlm(b, src[i +% 1]) {
                i +%= 2
                continue
            }
            if UITextSanitizer.isForbiddenControl(b) {
                i +%= 1
                continue
            }
            out[dst] = b
            dst +%= 1
            i +%= 1
        }
        dst
    }

    /// Fast read-only predicate returning `true` if `src[0..min(count, 65_536))` contains any BiDi spoof or forbidden control byte.
    pub static fun hasSpoofOrControl(_ src: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let lim = UITextSanitizer.boundScanLen(srcLen: src.count, maxBytes: 65_536)
        var i: usize = 0
        while i < lim limit 65_537 {
            let b = src[i]
            if i +% 2 < lim && UITextSanitizer.isBidiOverrideOrIsolate(b, src[i +% 1], src[i +% 2]) { return true }
            if i +% 1 < lim && UITextSanitizer.isBidiAlm(b, src[i +% 1]) { return true }
            if UITextSanitizer.isForbiddenControl(b) { return true }
            i +%= 1
        }
        false
    }
}

/// `120 Hz` zero-crash / zero-hang geometry sanitization & formally proved budget caps (`no_alloc`, `no_recursion`).
pub struct UIFrameResilience: Sendable {
    pub static let maxExtentPt: f32 = 16_384.0
    pub static let maxTreeDepth: u32 = 64
    pub static let maxGlyphsPerFrame: usize = 16_384
    pub static let maxPasteBytes: usize = 65_536

    /// Sanitizes a coordinate (`NaN`/`±Inf` -> `0.0`, clamped to `[-16384.0, 16384.0]`).
    pub static fun sanitizeCoord(_ v: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        FloatMath.clamp(FloatMath.sanitize(v, fallback: 0.0), lower: -16_384.0, upper: 16_384.0)
    }

    /// Sanitizes a width/height extent (`NaN`/`±Inf`/`< 0` -> `0.0`, clamped to `[0.0, 16384.0]`).
    pub static fun sanitizeSize(_ v: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        FloatMath.clamp(FloatMath.sanitize(v, fallback: 0.0), lower: 0.0, upper: 16_384.0)
    }

    /// Clamps UI tree recursion/nesting depth strictly to `<= 64`.
    pub static fun clampDepth(_ depth: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 64
    } {
        if depth > 64 { return 64 }
        depth
    }

    /// Returns `true` iff descending another level stays strictly within `maxTreeDepth (64)`.
    pub static fun canDescend(_ depth: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures depth >= 64 ==> !result
    } {
        if depth >= 64 { return false }
        true
    }

    /// Clamps per-frame text-shaping glyph count strictly to `<= 16_384`.
    pub static fun clampGlyphBudget(_ n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 16_384
    } {
        if n > 16_384 { return 16_384 }
        n
    }

    /// Clamps incoming paste length strictly to `<= 65_536` bytes.
    pub static fun clampPasteLen(_ n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 65_536
    } {
        if n > 65_536 { return 65_536 }
        n
    }
}
