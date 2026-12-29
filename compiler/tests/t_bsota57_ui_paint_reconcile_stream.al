/// End-to-End Cross-Platform Regression Suite — `BSOTA-57 W99-C` (`t1142`):
/// `TextOutputStreamable` (`TextSpanSink` 0-alloc & owned `String` byte-for-byte parity) on
/// `std/ui/core/{paint,observation,reconcile}.al` (`0` leaks, macOS + Linux + Wasm).
proven mod compiler.tests.t_bsota57_ui_paint_reconcile_stream

use al.std.graphics.render.render
use al.std.math.geometry
use al.std.text.string
use al.std.text.text_stream
use al.std.ui.core.arena
use al.std.ui.core.observation
use al.std.ui.core.paint
use al.std.ui.core.reconcile

test "t1142 #1: PaintStats & UISceneEngine.paintWithStats TextOutputStreamable parity (0 leaks)" {
    let scene = UIScene(capacity: 16, textCapacity: 64)
    let dl = DisplayList(capacity: 64)
    defer { scene.release()
        dl.release() }
    let h: u64 = unsafe { scene.headerAddress() }
    let root: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.vStack) }
    unsafe {
        UISceneStore.storeF32(h, root, UIColumn.fixedWidth, 120.0)
        UISceneStore.storeF32(h, root, UIColumn.fixedHeight, 40.0)
        UISceneStore.storeU32(h, root, UIColumn.backgroundColor, 0x0A84_FFFF)
    }
    let sz = Size(width: 200.0, height: 100.0)
    _ = UISceneEngine.layout(scene, size: sz)
    let ps: PaintStats = UISceneEngine.paintWithStats(scene, dl, size: sz)
    expect(ps.nodeCount == 1 && ps.drawnSurfaces == 1 && ps.commandCount >= 1)

    var b1 = Span<u8>(stack: 80)
    var s1 = TextSpanSink(buffer: b1)
    expect(ps.write(to: &s1) && ps.toString().utf8 == s1.written)

    let known = PaintStats(nodeCount: 4, drawnSurfaces: 3, commandCount: 9)
    var b2 = Span<u8>(stack: 80)
    var s2 = TextSpanSink(buffer: b2)
    expect(known.write(to: &s2) && s2.written == b"PaintStats(nodes=4, drawn=3, commands=9)")
    expect(known.toString().utf8 == s2.written)
}

test "t1142 #2: ObservationRegistrar TextOutputStreamable parity across tracking & dirty mutations (0 leaks)" {
    var reg = ObservationRegistrar()
    reg.beginTracking()
    reg.access(fieldMask: 0x5)
    reg.didSet(fieldMask: 0x1)

    var b1 = Span<u8>(stack: 128)
    var s1 = TextSpanSink(buffer: b1)
    expect(reg.write(to: &s1))
    expect(s1.written == b"ObservationRegistrar(version=1, dirty=0x1, tracked=0x5, active=true)")
    expect(reg.toString().utf8 == s1.written)

    _ = reg.endTracking()
    _ = reg.consumeDirty()
    expect(reg.toString().utf8 == b"ObservationRegistrar(version=1, dirty=0x0, tracked=0x5, active=false)")
}

test "t1142 #3: ReconcileStats & ReconcileOp TextOutputStreamable parity across TextSpanSink & String (0 leaks)" {
    let oldKeys: Span<u64> = [10, 20, 30, 40, 50]
    let newKeys: Span<u64> = [20, 30, 40, 50, 10]
    var ops = Span<ReconcileOp>(stack: 16)
    var opCount = Span<usize>(stack: 1)
    let st: ReconcileStats = KeyedReconciler.diff(oldKeys, oldCount: 5, newKeys, newCount: 5, &ops, &opCount)

    var b1 = Span<u8>(stack: 128)
    var s1 = TextSpanSink(buffer: b1)
    expect(st.write(to: &s1))
    expect(s1.written == b"ReconcileStats(kept=4, moved=1, inserted=0, removed=0, lis=4, truncated=false)")
    expect(st.toString().utf8 == s1.written)

    expect(opCount[0] == 1)
    var b2 = Span<u8>(stack: 80)
    var s2 = TextSpanSink(buffer: b2)
    expect(ops[0].write(to: &s2))
    expect(s2.written == b"ReconcileOp(kind=move, key=10, new=4)" && ops[0].toString().utf8 == s2.written)
}
