/// Pure-`al` self-host verification of Slice 5n: nested `mut self` field method write-back,
/// trailing empty `{}` / `{ return }` callbacks, underscore float literals, and scoped enum `.case` resolution.
mod bootstrap.tests.sh23_nested_mut_and_noop

pub struct InnerCounter {
    pub var value: i64
    pub var scale: f64

    pub fun bump(mut self, delta: i64 = 1) -> i64 {
        self.value = self.value + delta
        self.value
    }
}

pub struct OuterHolder {
    pub var counter: InnerCounter
    pub var tag: u32

    pub fun advance(mut self, delta: i64) -> i64 {
        let a: i64 = self.counter.bump(delta: delta)
        let b: i64 = self.counter.bump(delta: 1)
        a + b
    }
}

pub struct TopWrapper {
    pub var holder: OuterHolder
    pub var id: u32

    pub fun deepBump(mut self, delta: i64) -> i64 {
        self.holder.counter.bump(delta: delta)
    }
}

pub enum ColorMode {
    case auto
    case vivid
    case mono
}

pub struct ColorConst {
    pub static let vivid: u32 = 99
}

pub fun modeScore(_ mode: ColorMode) -> u32 {
    switch mode {
        case .auto { 1 }
        case .vivid { ColorConst.vivid }
        case .mono { 3 }
    }
}

pub fun invokeCallback(_ x: i64, _ cb: () -> void) -> i64 {
    cb()
    x + 1
}

suite "Slice 5n: Nested mut self, Noop Closures, Scoped Enum & Float Underscores" {
    test "nested mut self field method mutates parent struct with and without default args" {
        var holder: OuterHolder = OuterHolder(
            counter: InnerCounter(value: 10, scale: 0.000_001),
            tag: 7
        )
        let sum: i64 = holder.advance(delta: 5)
        expect(sum == 31)
        expect(holder.counter.value == 16)
        expect(holder.tag == 7)
        expect(holder.counter.scale > 0.0 && holder.counter.scale < 0.000_01)
    }

    test "2-level nested mut self field call writes back through parent chain" {
        var top: TopWrapper = TopWrapper(
            holder: OuterHolder(counter: InnerCounter(value: 100, scale: 1.0), tag: 2),
            id: 9
        )
        let r: i64 = top.deepBump(delta: 3)
        expect(r == 103)
        expect(top.holder.counter.value == 103)
        expect(top.holder.tag == 2)
        expect(top.id == 9)
    }

    test "trailing empty {} and { return } callbacks invoke safely as real fn pointers" {
        let a: i64 = invokeCallback(41) {}
        let b: i64 = invokeCallback(99) { return }
        expect(a == 42)
        expect(b == 100)
    }

    test "scoped enum case disambiguates from same-name static let constant" {
        expect(modeScore(.auto) == 1)
        expect(modeScore(.vivid) == 99)
        expect(modeScore(.mono) == 3)
    }
}
