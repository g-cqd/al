/// Pure-`al` verification of contextual leading-dot sugar (`.(...)`, `.prop`, `.method(...)`),
/// static computed properties, ternary/comparison contextual resolution, and `expect` assertions (Phase 2C).
proven mod compiler.tests.sh26_contextual_sugar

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

pub fun pointManhattan(_ p: GridPoint) -> i64 {
    p.manhattan
}

pub fun makeHeapSpan(_ n: usize) -> Span<u64> {
    return .(heap: n)
}

pub fun spanCountU64(_ s: Span<u64>) -> usize {
    s.count
}

suite "Contextual Sugar & Computed Properties (sh26)" {
    test "contextual static var, factory, reassignment, call-arg, return, and Span .(...) work end-to-end" {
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

        // Call-argument contextual dot sugar (`.unit(6)`, `.origin`, `.(x: 4, y: 5)`)
        expect(pointManhattan(.unit(6)) == 12)
        expect(pointManhattan(.origin) == 0)
        expect(pointManhattan(.(x: 4, y: 5)) == 9)

        // Reassignment contextual dot sugar
        var cur: GridPoint = .origin
        cur = .(x: 2, y: 8)
        expect(cur.manhattan == 10)
        cur = .unit(3)
        expect(cur.manhattan == 6)
        cur = .origin
        expect(cur.manhattan == 0)

        // Contextual Span<T> .(...) in let/var, return, and call-arg positions
        var spStack: Span<u64> = .(stack: 128)
        spStack[0] = 42
        spStack[127] = 99
        var spHeap: Span<u32> = .(heap: 16)
        spHeap[15] = 777
        let n: usize = 8
        var spCap: Span<u8> = .(capacity: n)
        spCap[7] = 55
        var spRet: Span<u64> = makeHeapSpan(6)
        expect(spStack.count == 128 && spStack[0] == 42 && spStack[127] == 99)
        expect(spHeap.count == 16 && spHeap[15] == 777)
        expect(spCap.count == 8 && spCap[7] == 55)
        expect(spRet.count == 6)
        expect(spanCountU64(.(stack: 12)) == 12)
        spHeap.deallocate()
        spCap.deallocate()
        spRet.deallocate()
    }
}
