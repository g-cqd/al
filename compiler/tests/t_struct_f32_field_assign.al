/// Wave 68 (`t990`) P0 Regression Suite: Mutating `f32` Struct Fields (Plain, Compound, `mutating fun`, Nested, Indexed & `SmoothScrollAxis`).
///
/// Guards against storing un-narrowed `f64` (`double`) bit patterns into 64-bit struct slots for `f32` fields
/// (whose low 32 bits for exact integers like `120.0` = `0x405E_0000_0000_0000` silently read back as `0.0f`!).
proven mod compiler.tests.t_struct_f32_field_assign

use al.std.ui.motion.scroll_physics

pub struct InnerF32 {
    pub var z: f32
    pub var w: f64
}

pub struct SmallF32 {
    pub var a: u32
    pub var y: f32
    pub var d: f64
    pub var inner: InnerF32

    pub mutating fun setLiteral() {
        self.y = 120.0
        self.d = 120.0
    }

    pub mutating fun setParam(_ v: f32) {
        self.y = v
    }

    pub mutating fun compoundOps() {
        self.y += 12.5
        self.y -= 2.5
        self.y *= 2.0
    }
}

test "t990: plain and compound f32 struct field assignment preserves exact IEEE-754 float values" {
    var s = SmallF32(a: 1, y: 0.0, d: 0.0, inner: InnerF32(z: 0.0, w: 0.0))
    s.y = 120.0
    expect(s.a == 1 && s.y == 120.0 && s.y > 100.0)

    let v32: f32 = 42.25
    s.y = v32
    expect(s.y == 42.25)

    s.y += 12.5
    expect(s.y == 54.75)
    s.y -= 4.75
    expect(s.y == 50.0)
    s.y *= 2.0
    expect(s.y == 100.0)

    // f64 parity
    s.d = 120.0
    s.d += 5.5
    expect(s.d == 125.5)
}

test "t990: mutating fun self.y, nested outer.inner.z, and indexed Span<Struct> f32 mutations work cleanly" {
    var s = SmallF32(a: 7, y: 0.0, d: 0.0, inner: InnerF32(z: 0.0, w: 0.0))
    s.setLiteral()
    expect(s.y == 120.0 && s.d == 120.0)

    s.compoundOps()
    // (120.0 + 12.5 - 2.5) * 2.0 = 260.0
    expect(s.y == 260.0)

    s.setParam(19.75)
    expect(s.y == 19.75)

    // Nested f32 plain + compound mutation
    s.inner.z = 33.25
    expect(s.inner.z == 33.25)
    s.inner.z += 6.75
    expect(s.inner.z == 40.0)
    s.inner.z *= 0.5
    expect(s.inner.z == 20.0)

    // Span<Struct> indexed f32 plain + compound mutation
    var items = Span<InnerF32>(stack: 2)
    items[0] = InnerF32(z: 1.0, w: 2.0)
    items[1] = InnerF32(z: 0.0, w: 0.0)
    items[1].z = 120.0
    items[1].z += 5.5
    expect(items[1].z == 125.5 && items[0].z == 1.0)
}

test "t990: SmoothScrollAxis scrolling mutates f32 position & velocity cleanly" {
    var axis = SmoothScrollAxis.initial(0.0)
    axis.jumpImmediate(to: 120.0, maxScroll: 800.0)
    expect(axis.position == 120.0)
    axis.dragBy(delta: 30.0, dt: 0.016, maxScroll: 800.0, viewportExtent: 500.0)
    expect(axis.position > 120.0)
}
