/// Automated 8-Rule Accessibility CI & Test-Time Auditor (`al.std.ui.a11y.audit`).
///
/// Certifies any `A11yTree` + `UITheme` + `UIEnvironment` against 8 deterministic rules:
/// - `A11Y-001` (bit 0): Missing accessible label on visible interactive control (WCAG 4.1.2 / VoiceOver)
/// - `A11Y-002` (bit 1): Text contrast fails WCAG 2.2 AA (`4.5:1`) / AAA (`7.0:1` under `increaseContrast`) OR APCA `|Lc|`
/// - `A11Y-003` (bit 2): Non-text interactive border/accent contrast `< 3.0:1` (WCAG 1.4.11)
/// - `A11Y-004` (bit 3): Interactive target smaller than `24×24 pt` desktop or `44×44 pt` touch (WCAG 2.5.8)
/// - `A11Y-005` (bit 4): Duplicate or zero `nodeId` on visible accessible nodes (WCAG 4.1.2)
/// - `A11Y-006` (bit 5): Active modal (`Sheet`/`Alert`) lacks a focusable dismiss/action control (WCAG 2.1.2)
/// - `A11Y-007` (bit 6): Status colors fail Machado CVD distinguishability without explicit non-color cue (WCAG 1.4.1)
/// - `A11Y-008` (bit 7): Heading hierarchy skips levels (e.g., `H1 -> H3` without `H2`) or missing heading text
///
/// ```al
/// let rep: A11yAuditReport = A11yAuditor.auditTheme(SystemA11yPrefs.highContrastDark(), increaseContrast: true, differentiateWithoutColor: true)
/// rep.passed
/// ```
proven mod al.std.ui.a11y.audit

use al.std.graphics.render.apca
use al.std.graphics.render.color_science
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.a11y.a11y_tree
use al.std.ui.a11y.sys_prefs
use al.std.ui.core.theme

/// Structured report emitted by `A11yAuditor`.
pub struct A11yAuditReport: Equatable, Sendable {
    /// Total violations counted across all 8 rules.
    pub let violationCount: u32
    /// Bitmask of tripped rules (`bit 0 = A11Y-001` .. `bit 7 = A11Y-008`).
    pub let ruleMask: u32
    /// First offending `nodeId` (`0` if theme-level or passed).
    pub let firstBadNodeId: u64

    /// `true` when zero accessibility violations were found.
    pub var passed: bool { self.violationCount == 0 && self.ruleMask == 0 }

    /// `true` when rule number `rule` (`1..8`) tripped.
    pub fun hasRule(_ rule: u32) -> bool {
        rule >= 1 && rule <= 8 && ((self.ruleMask & (1 << (rule - 1))) != 0)
    }
}

/// Deterministic 8-rule WCAG 2.2 AA/AAA + APCA + CVD + VoiceOver automated CI auditor.
pub struct A11yAuditor: Sendable {
    private static fun absF(_ v: f32) -> f32 { v < 0.0 ? (0.0 - v) : v }

    /// Checks a foreground/background color pair against both WCAG 2.2 and APCA thresholds.
    pub static fun meetsTextContrast(fgRGBA: u32, bgRGBA: u32, increaseContrast: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        let ratio: f32 = ColorContrast.wcagRatio(ColorRGB.fromRGBA8(fgRGBA), ColorRGB.fromRGBA8(bgRGBA))
        let minRatio: f32 = increaseContrast ? 7.0 : 4.5
        if ratio < minRatio { return false }
        let lc: f32 = A11yAuditor.absF(APCAContrast.contrast(text: SRGBColor.fromRGBA(fgRGBA), background: SRGBColor.fromRGBA(bgRGBA)))
        lc >= 45.0
    }

    private static fun cvdPairDistinct(_ aRGBA: u32, _ bRGBA: u32, _ cvd: ColorVisionDeficiency) -> bool {
        let sa: SRGBColor = ColorVisionSimulator.simulate(SRGBColor.fromRGBA(aRGBA), cvd)
        let sb: SRGBColor = ColorVisionSimulator.simulate(SRGBColor.fromRGBA(bRGBA), cvd)
        let ya: f32 = APCAContrast.screenLuminance(sa)
        let yb: f32 = APCAContrast.screenLuminance(sb)
        let dr: f32 = A11yAuditor.absF(sa.red - sb.red)
        let dg: f32 = A11yAuditor.absF(sa.green - sb.green)
        let db: f32 = A11yAuditor.absF(sa.blue - sb.blue)
        A11yAuditor.absF(ya - yb) >= 0.05 || (dr + dg + db) >= 0.25
    }

    /// Composites a translucent `fgRGBA` surface over opaque `backdropRGBA` (`Porter-Duff source-over`).
    pub static fun compositeOver(_ fgRGBA: u32, backdrop backdropRGBA: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let a: u32 = fgRGBA & 0xFF
        if a >= 255 { return fgRGBA }
        if a == 0 { return backdropRGBA }
        let inv: u32 = 255 - a
        let r: u32 = (((fgRGBA >> 24) & 0xFF) * a + ((backdropRGBA >> 24) & 0xFF) * inv + 127) / 255
        let g: u32 = (((fgRGBA >> 16) & 0xFF) * a + ((backdropRGBA >> 16) & 0xFF) * inv + 127) / 255
        let b: u32 = (((fgRGBA >> 8) & 0xFF) * a + ((backdropRGBA >> 8) & 0xFF) * inv + 127) / 255
        (r << 24) | (g << 16) | (b << 8) | 0xFF
    }

    /// Audits `UITheme` contrast (A11Y-002), non-text control contrast (A11Y-003), and CVD distinguishability (A11Y-007).
    pub static fun auditTheme(
        _ theme: UITheme,
        increaseContrast: bool = false,
        differentiateWithoutColor: bool = false
    ) -> A11yAuditReport {
        var count: u32 = 0
        var mask: u32 = 0
        let effSurface: u32 = A11yAuditor.compositeOver(theme.surface, backdrop: theme.backdropRef)
        let effElevated: u32 = A11yAuditor.compositeOver(theme.elevated, backdrop: theme.backdropRef)
        // A11Y-002: primaryText/surface, secondaryText/surface, mutedText/elevated, accentText/accent, accentText/destructive
        if !A11yAuditor.meetsTextContrast(fgRGBA: theme.primaryText, bgRGBA: effSurface, increaseContrast: increaseContrast)
            || !A11yAuditor.meetsTextContrast(fgRGBA: theme.secondaryText, bgRGBA: effSurface, increaseContrast: increaseContrast)
            || !A11yAuditor.meetsTextContrast(fgRGBA: theme.mutedText, bgRGBA: effElevated, increaseContrast: increaseContrast)
            || !A11yAuditor.meetsTextContrast(fgRGBA: theme.accentText, bgRGBA: theme.accent, increaseContrast: increaseContrast)
            || !A11yAuditor.meetsTextContrast(fgRGBA: theme.destructiveText, bgRGBA: theme.destructive, increaseContrast: increaseContrast) {
            count += 1
            mask |= (1 << 1)
        }
        // A11Y-003: non-text interactive accent fill vs surface >= 3.0:1
        if ColorContrast.wcagRatio(ColorRGB.fromRGBA8(theme.accent), ColorRGB.fromRGBA8(effSurface)) < 3.0 {
            count += 1
            mask |= (1 << 2)
        }
        // A11Y-007: status colors distinguishable under protanopia/deuteranopia unless explicit non-color glyphs enabled
        if !differentiateWithoutColor {
            let okProt: bool = A11yAuditor.cvdPairDistinct(theme.success, theme.destructive, .protanopia)
            let okDeut: bool = A11yAuditor.cvdPairDistinct(theme.success, theme.destructive, .deuteranopia)
            if !okProt || !okDeut {
                count += 1
                mask |= (1 << 6)
            }
        }
        A11yAuditReport(violationCount: count, ruleMask: mask, firstBadNodeId: 0)
    }

    private static fun modalHasFocusableChild(_ tree: A11yTree, modalIdx: u32) -> bool {
        let count: u32 = tree.nodeCount
        for i in 0..count {
            let n: A11yNode = tree.nodeAt(i as u32)
            if !n.isFocusable { continue }
            var cur = i as u32
            var steps: u32 = 0
            while cur != A11yTree.noNode && steps < 64 limit 65 {
                if cur == modalIdx { return true }
                cur = tree.nodeAt(cur).parentIdx
                steps += 1
            }
        }
        false
    }

    private static fun hasDuplicateId(_ tree: A11yTree, upto: u32, targetId: u64) -> bool {
        for j in 0..(upto as usize) {
            let prev: A11yNode = tree.nodeAt(j as u32)
            if prev.isAccessible && prev.nodeId == targetId { return true }
        }
        false
    }

    private static fun checkHeading(node: A11yNode, prevHeading: inout u32) -> u32 {
        if node.role != .heading { return 0 }
        let lvl: u32 = node.state.headingLevel
        let bad: bool = node.labelLen == 0 || (prevHeading != 0 && lvl > prevHeading + 1)
        if lvl != 0 { prevHeading = lvl }
        bad ? (1 << 7) : 0
    }

    private static fun nodeTargetFailed(node: A11yNode, touchTargets: bool, minTarget: f32) -> bool {
        if !node.role.isInteractive || node.isDisabled || node.state.contains(A11yState.livePolite) { return false }
        touchTargets ? !node.meetsTouchTarget : (node.bounds.width < minTarget || node.bounds.height < minTarget)
    }

    private static fun checkNode(_ tree: A11yTree, idx: u32, node: A11yNode, touchTargets: bool, minTarget: f32, prevHeading: inout u32) -> u32 {
        var mask: u32 = A11yAuditor.checkHeading(node: node, prevHeading: &prevHeading)
        if node.nodeId == 0 || A11yAuditor.hasDuplicateId(tree, upto: idx, targetId: node.nodeId) { mask |= (1 << 4) }
        if node.role.isInteractive && node.labelLen == 0 { mask |= (1 << 0) }
        if A11yAuditor.nodeTargetFailed(node: node, touchTargets: touchTargets, minTarget: minTarget) { mask |= (1 << 3) }
        if (node.state.contains(A11yState.modal) || node.role == .sheet) && !A11yAuditor.modalHasFocusableChild(tree, modalIdx: idx) { mask |= (1 << 5) }
        mask
    }

    private static fun popcountMask(_ m: u32) -> u32 {
        var c: u32 = 0
        for b in 0..8 { if (m & (1 << b)) != 0 { c += 1 } }
        c
    }

    /// Runs all 8 automated A11y CI rules (`A11Y-001`..`A11Y-008`) over `(tree, theme)`.
    /// Honors compact desktop `minTarget` (default `24.0 pt` per WCAG 2.5.8; pass `18.0` for `.mini` / `22.0` for `.small`)
    /// and Loom `.busy(true)` (`A11yState.livePolite`, non-disabled contrast preserved).
    pub static fun audit(
        _ tree: A11yTree, _ theme: UITheme, increaseContrast: bool = false,
        differentiateWithoutColor: bool = false, touchTargets: bool = false,
        minTarget: f32 = 24.0
    ) -> A11yAuditReport {
        let tRep: A11yAuditReport = A11yAuditor.auditTheme(theme, increaseContrast: increaseContrast, differentiateWithoutColor: differentiateWithoutColor)
        var count: u32 = tRep.violationCount
        var mask: u32 = tRep.ruleMask
        var firstBad: u64 = 0
        var prevHeading: u32 = 0
        let effMinTarget: f32 = FloatMath.clamp(FloatMath.sanitize(minTarget, fallback: 24.0), lower: 16.0, upper: 44.0)
        let nCount: u32 = tree.nodeCount
        for i in 0..(nCount as usize) {
            let idx = i as u32
            let node: A11yNode = tree.nodeAt(idx)
            if !node.isAccessible { continue }
            let nm: u32 = A11yAuditor.checkNode(tree, idx: idx, node: node, touchTargets: touchTargets, minTarget: effMinTarget, prevHeading: &prevHeading)
            if nm != 0 {
                count += A11yAuditor.popcountMask(nm)
                mask |= nm
                if firstBad == 0 { firstBad = node.nodeId }
            }
        }
        A11yAuditReport(violationCount: count, ruleMask: mask, firstBadNodeId: firstBad)
    }
}

suite "A11yAuditor 8-rule WCAG/APCA/CVD/VoiceOver CI gate" {
    test "certifies WCAG AAA high-contrast palettes and flags unlabeled/tiny/broken-heading trees" {
        expect(A11yAuditor.auditTheme(SystemA11yPrefs.highContrastDark(), increaseContrast: true, differentiateWithoutColor: true).passed)
        expect(A11yAuditor.auditTheme(SystemA11yPrefs.highContrastLight(), increaseContrast: true, differentiateWithoutColor: true).passed)

        let badTree = A11yTree(capacity: 16)
        badTree.beginFrame()
        let w: u32 = badTree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 400.0, height: 300.0))
        let _b: u32 = badTree.pushNode(nodeId: 2, parentIdx: w, role: .button, state: A11yState.none, actionTag: 1, bounds: Rect(x: 0.0, y: 0.0, width: 12.0, height: 12.0), label: "")
        let _d: u32 = badTree.commitFrame()
        let rep: A11yAuditReport = A11yAuditor.audit(badTree, SystemA11yPrefs.highContrastDark(), increaseContrast: true, differentiateWithoutColor: true)
        expect(!rep.passed && rep.hasRule(1) && rep.hasRule(4))
        badTree.release()
    }
}
