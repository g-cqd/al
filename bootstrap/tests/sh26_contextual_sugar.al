/// Pure-`al` verification of contextual leading-dot sugar (`.(...)`, `.prop`, `.method(...)`),
/// static computed properties, ternary/comparison contextual resolution, and `expect` assertions (Phase 2C).
mod bootstrap.tests.sh26_contextual_sugar

pub enum SignalMode: u32 {
    case idle = 0
    case active = 1
    case fault = 2

    pub static var fallback: SignalMode { SignalMode.idle }

    pub static fun fromCode(_ code: u32) -> SignalMode {
        code == 1 ? .active : .idle
    }

    pub var isHealthy: bool { self != SignalMode.fault }
}

pub struct GridPoint {
    pub let x: i64
    pub let y: i64

    pub init(x: i64, y: i64) { GridPoint(x: x, y: y) }

    pub static var origin: GridPoint { GridPoint(x: 0, y: 0) }

    pub static fun unit(_ axis: i64) -> GridPoint { GridPoint(x: axis, y: axis) }

    pub var manhattan: i64 {
        let ax: i64 = self.x < 0 ? (0 -% self.x) : self.x
        let ay: i64 = self.y < 0 ? (0 -% self.y) : self.y
        ax +% ay
    }
}

pub fun selectPoint(_ pickFirst: bool) -> GridPoint {
    pickFirst ? .(x: 3, y: 4) : .origin
}

suite "Contextual Sugar & Computed Properties (sh26)" {
    test "contextual static var, factory, and ternary .(...) work end-to-end" {
        let mode: SignalMode = .active
        expect(mode == .active)
        expect(.active == mode)
        expect(mode != .fallback)
        expect(mode == .fromCode(1))
        expect(mode.isHealthy)

        let p0: GridPoint = .origin
        let p1: GridPoint = .unit(5)
        let p2: GridPoint = selectPoint(true)
        let p3: GridPoint = selectPoint(false)
        expect(p0.manhattan == 0)
        expect(p1.manhattan == 10)
        expect(p2.x == 3 && p2.y == 4 && p2.manhattan == 7)
        expect(p3.manhattan == 0)
    }
}
