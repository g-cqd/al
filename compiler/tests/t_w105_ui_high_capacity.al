/// End-to-End Cross-Platform Regression Suite — Wave 105 Milestone (`v0.105.0`, `t1172`):
/// Enterprise-Scale UI Capacities & Zero-Alloc `TextOutputStream` Summaries (`0` leaks):
/// 1. `4,096`-node `UIScene` (up to `262,144` ceiling!) + `ScrollStateTable` slot > 64 + `writeSummary`/`summaryString`.
/// 2. `2,048`-node `A11yTree` (up to `65,536` ceiling & `512` diffs!) + `writeSummary`/`summaryString`.
/// 3. `200`-command `CommandRegistry` (up to `512` commands!) + `CommandEntry`/`KeyboardShortcut`/`KeyModifiers`
///    `TextOutputStreamable` (`TextSpanSink` 0-alloc & `String` parity).
proven mod compiler.tests.t_w105_ui_high_capacity

use al.std.math.geometry
use al.std.text.string
use al.std.text.text_stream
use al.std.ui.a11y.a11y_tree
use al.std.ui.core.arena
use al.std.ui.core.input
use al.std.ui.dsl.commands

test "t1172 #1: 4,096-node UIScene, ScrollStateTable slot #100 (>64 old cap) & writeSummary parity (0 leaks)" {
    let scene = UIScene(capacity: 4096, textCapacity: 65_536)
    defer { scene.release() }
    let h: u64 = unsafe { scene.headerAddress() }
    let root: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.vStack) }
    expect(root == 0)
    for _ in 1..4096 {
        let idx: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.text) }
        expect(idx != 0xFFFF_FFFF)
    }
    expect(scene.nodeCount() == 4096 && scene.capacity == 4096)

    // Exercise ScrollStateTable past old 64-slot cap (100 distinct scroll containers!)
    for k in 1..101 {
        let off: f32 = unsafe { ScrollStateTable.update(h, key: k as u32, contentH: 1000.0, viewportH: 200.0, deltaY: 50.0) }
        expect(off == 50.0)
    }
    expect(scene.scrollState(key: 100).offset == 50.0)

    var b1 = Span<u8>(stack: 96)
    var s1 = TextSpanSink(buffer: b1)
    expect(scene.writeSummary(to: &s1))
    expect(s1.written == b"UIScene(nodes=4096/4096, textCap=65536, gen=1)")
    expect(scene.summaryString().utf8 == s1.written)
}

test "t1172 #2: 2,048-node A11yTree, >128 diffs (512 cap) & writeSummary parity (0 leaks)" {
    let tree = A11yTree(capacity: 2048, stringCapacity: 65_536)
    defer { tree.release() }
    tree.beginFrame()
    let win: u32 = tree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 1200.0, height: 800.0), label: "Enterprise")
    expect(win == 0)
    for i in 1..2048 {
        let st: A11yState = i == 2047 ? A11yState.focused : A11yState.none
        let slot: u32 = tree.pushNode(nodeId: (i +% 1) as u64, parentIdx: win, role: .button, state: st, actionTag: i as u32, bounds: Rect(x: 8.0, y: 8.0, width: 80.0, height: 28.0), label: "Item")
        expect(slot == (i as u32))
    }
    let diffs: u32 = tree.commitFrame()
    // 2048 added nodes capped at new 512 diff ceiling (4x old 128 cap!)
    expect(tree.nodeCount == 2048 && diffs == 512 && tree.focusedNodeId == 2048)

    var b1 = Span<u8>(stack: 96)
    var s1 = TextSpanSink(buffer: b1)
    expect(tree.writeSummary(to: &s1))
    expect(s1.written == b"A11yTree(nodes=2048/2048, diffs=512, focus=2048)")
    expect(tree.summaryString().utf8 == s1.written)
}

test "t1172 #3: 200-command CommandRegistry & KeyboardShortcut/CommandEntry TextOutputStreamable parity (0 leaks)" {
    let reg = CommandRegistry(capacity: 256)
    defer { reg.release() }
    for i in 0..200 {
        let sc = KeyboardShortcut(keyCode: (100 +% i) as u32, modifiers: KeyModifiers.command)
        expect(reg.register(actionID: (1000 +% i) as u32, shortcut: sc) == (i as u32))
    }
    expect(reg.count == 200 && reg.matchAppKit(keyCode: 299, flags: 0x10_0000) == 1199)

    var b1 = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: b1)
    expect(reg.writeSummary(to: &s1))
    expect(s1.written == b"CommandRegistry(count=200/256)" && reg.summaryString().utf8 == s1.written)

    let e: CommandEntry = reg.entryAt(199)
    var b2 = Span<u8>(stack: 96)
    var s2 = TextSpanSink(buffer: b2)
    expect(e.write(to: &s2))
    expect(s2.written == b"CommandEntry(id=1199, key=299, mods=0x8, enabled=true)" && e.toString().utf8 == s2.written)

    var b3 = Span<u8>(stack: 64)
    var s3 = TextSpanSink(buffer: b3)
    expect(KeyboardShortcut.redo.write(to: &s3))
    expect(s3.written == b"KeyboardShortcut(key=6, mods=0x9)" && KeyboardShortcut.redo.toString().utf8 == s3.written)
    expect(KeyModifiers.command.toString().utf8 == b"KeyModifiers(0x8)")
}
