import AlCheck
import AlLink
import AlParse
import AlVerify
import Testing

@Suite("SwiftUI-Grade DSL Foundations: Overloads, Default Params/Fields, Contextual Shorthand & Observable Struct")
struct OverloadsAndObservableTests {
    @Test(
        "Overloaded labeled methods, default params/fields, contextual .member shorthand & observable equality cutoff"
    )
    func verifiesOverloadsDefaultsContextualShorthandAndObservableStruct() throws {
        let src = """
            proven mod test.swiftui_dsl_foundations

            pub enum Edge {
                case all
                case horizontal
                case vertical
            }

            pub struct Align {
                pub let mode: u32
                pub fun fill() -> Align
                spec { ensures result.mode == 3 } {
                    Align(mode: 3)
                }
            }

            pub struct BoxStyle {
                pub let pad_h: u32 = 0
                pub let pad_v: u32 = 0
                pub let width: u32 = 100
                pub let height: u32 = 40
                pub let align_mode: u32 = 0

                pub fun padding(self, _ all: u32) -> BoxStyle
                spec { ensures result.pad_h == all && result.pad_v == all } {
                    BoxStyle(pad_h: all, pad_v: all, width: self.width, height: self.height, align_mode: self.align_mode)
                }

                pub fun padding(self, _ edges: Edge, _ length: u32) -> BoxStyle
                spec { effects no_alloc, no_recursion } {
                    let h: u32 = switch edges {
                        case .vertical { self.pad_h }
                        default { length }
                    }
                    let v: u32 = switch edges {
                        case .horizontal { self.pad_v }
                        default { length }
                    }
                    BoxStyle(pad_h: h, pad_v: v, width: self.width, height: self.height, align_mode: self.align_mode)
                }

                pub fun padding(self, h: u32 = 0, v: u32 = 0) -> BoxStyle
                spec { ensures result.pad_h == h && result.pad_v == v } {
                    BoxStyle(pad_h: h, pad_v: v, width: self.width, height: self.height, align_mode: self.align_mode)
                }

                pub fun frame(self, width: u32 = 100, height: u32 = 40) -> BoxStyle
                spec { ensures result.width == width && result.height == height } {
                    BoxStyle(pad_h: self.pad_h, pad_v: self.pad_v, width: width, height: height, align_mode: self.align_mode)
                }

                pub fun align(self, _ a: Align) -> BoxStyle
                spec { ensures result.align_mode == a.mode } {
                    BoxStyle(pad_h: self.pad_h, pad_v: self.pad_v, width: self.width, height: self.height, align_mode: a.mode)
                }
            }

            observable pub struct CounterModel {
                pub var count: u64 = 0
                pub var step: u64 = 1

                pub var doubled: u64
                spec {
                    requires self.count <= 1_000_000
                    ensures  result == self.count * 2
                } {
                    self.count * 2
                }
            }

            /// FormalSAT proves equality cutoff: writing same value leaves obs_revision=0 & obs_dirty=0!
            pub fun prove_equality_cutoff() -> u64
            spec { ensures result == 0 } {
                var m: CounterModel = CounterModel()
                m.count = 0
                m.obs_revision + m.obs_dirty
            }

            /// FormalSAT proves real mutation bumps obs_revision=1 & sets bit 0 (count) without setting bit 1 (step)!
            pub fun prove_dirty_tracking() -> u64
            spec { ensures result == 10 } {
                var m: CounterModel = CounterModel()
                m.count = 5
                let rev_ok: bool = m.obs_revision == 1 && (m.obs_dirty & 1) == 1 && (m.obs_dirty & 2) == 0
                rev_ok ? m.doubled : 0
            }

            suite "SwiftUI-grade DSL overloads, defaults, contextual shorthand & observable struct" {
                test "overloaded .padding + default .frame + .horizontal/.fill shorthand + observable dirty mask execute natively" {
                    let s1: BoxStyle = BoxStyle().padding(16).frame(height: 60).align(.fill)
                    let s2: BoxStyle = BoxStyle().padding(.horizontal, 12).frame(width: 390)
                    let s3: BoxStyle = BoxStyle().padding(h: 8, v: 4)

                    var m: CounterModel = CounterModel()
                    m.count = 0
                    let noop_rev: u64 = m.obs_revision
                    let noop_dirty: u64 = m.obs_dirty
                    m.count += 5
                    let after_count_rev: u64 = m.obs_revision
                    let count_changed: bool = m.__obs_field_changed(0)
                    let step_untouched: bool = !m.__obs_field_changed(1)
                    let dbl: u64 = m.doubled
                    m.__obs_clear_dirty()
                    let cleared: u64 = m.obs_dirty
                    m.step = 3
                    let after_step_rev: u64 = m.obs_revision
                    let step_only_mask: u64 = m.obs_dirty

                    s1.pad_h == 16 && s1.pad_v == 16 && s1.width == 100 && s1.height == 60 && s1.align_mode == 3
                        && s2.pad_h == 12 && s2.pad_v == 0 && s2.width == 390 && s2.height == 40
                        && s3.pad_h == 8 && s3.pad_v == 4
                        && noop_rev == 0 && noop_dirty == 0
                        && after_count_rev == 1 && count_changed && step_untouched && dbl == 10
                        && cleared == 0 && after_step_rev == 2 && step_only_mask == 2
                        && prove_equality_cutoff() == 0 && prove_dirty_tracking() == 10
                }
            }
            """
        let parsed = try Parser.parse(src)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "receipts: \(report.receipts)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes.allSatisfy(\.passed))
    }

    @Test("Nested zero-arg trailing closures capture & mutate outer observable struct via zero-heap stack env")
    func verifiesNestedTrailingClosureCaptureOnObservableStruct() throws {
        let src = """
            safe mod test.swiftui_nested_dsl

            observable pub struct AppState {
                pub var count: u64 = 0
                pub var doubled: u64 { self.count * 2 }
            }

            pub struct ViewNode {
                pub let tag: u32
                pub let pad: u32 = 0

                pub fun padding(self, _ all: u32) -> ViewNode {
                    ViewNode(tag: self.tag, pad: all)
                }
            }

            pub fun VStack(spacing: u32 = 8, _ content: () -> void) -> ViewNode {
                content()
                ViewNode(tag: 1, pad: spacing)
            }

            pub fun HStack(spacing: u32 = 4, _ content: () -> void) -> ViewNode {
                content()
                ViewNode(tag: 2, pad: spacing)
            }

            pub fun Button(_ title: Str, action: () -> void) -> ViewNode {
                action()
                ViewNode(tag: 3, pad: 0)
            }

            suite "SwiftUI-style nested zero-prefix DSL with capturing closures" {
                test "VStack { HStack { Button { model.count += 1 } } } mutates outer observable struct cleanly" {
                    var model: AppState = AppState()
                    let root: ViewNode = VStack(spacing: 12) {
                        let _row: ViewNode = HStack {
                            let _btn: ViewNode = Button("Plus") {
                                model.count += 21
                            }
                        }
                    }.padding(16)
                    root.tag == 1 && root.pad == 16 && model.count == 21 && model.doubled == 42 && model.obs_revision == 1
                }
            }
            """
        let parsed = try Parser.parse(src)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes.allSatisfy(\.passed))
    }
}
