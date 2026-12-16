/// Pure-`al` self-host verification of Family 1 Slice P2: `static fun`, `mutating fun`, `consuming fun`,
/// implicit borrowing `self`, `inout` / `consuming` / `borrowing` parameters, `inout x` / `consume x`,
/// computed properties (`get` / `set` / `newValue`, `static var`), and `Self`.
mod bootstrap.tests.sh25_family1_syntax

pub struct Counter {
    pub var value: i64
    pub var steps: i64

    pub static fun make(start: i64) -> Counter { Counter(value: start, steps: 0) }

    pub static fun zero() -> Counter { Counter.make(start: 0) }

    pub mutating fun bump(by delta: i64) {
        self.value = self.value +% delta
        self.steps = self.steps +% 1
    }

    pub mutating fun reset() {
        self.value = 0
        self.steps = 0
    }

    pub fun doubled() -> i64 { self.value *% 2 }

    pub fun sum(plus other: Counter) -> i64 { self.value +% other.value }

    pub consuming fun finish() -> i64 { self.value +% self.steps *% 1000 }

    pub consuming fun discard() -> i64 { 7 }
}

pub enum Phase {
    case idle
    case running

    pub fun isActive() -> bool { self == Phase.running }

    pub static fun initial() -> Phase { Phase.idle }

    pub mutating fun start() { self = Self.running }

    pub var isIdle: bool { self == Phase.idle }
}

pub struct Temperature {
    pub var celsius: i64

    pub static var freezing: i64 { 32 }

    pub static var boilingFahrenheit: i64 {
        get { 212 }
    }

    pub static fun boiling() -> Self { Self(celsius: 100) }

    pub var fahrenheit: i64 {
        get { self.celsius *% 9 / 5 +% 32 }
        set { self.celsius = (newValue -% Self.freezing) *% 5 / 9 }
    }

    pub var kelvin: i64 { self.celsius +% 273 }

    pub var doubled: i64 {
        get { self.celsius *% 2 }
        set(value) { self.celsius = value / 2 }
    }

    pub mutating fun warm() { self.fahrenheit = self.fahrenheit +% 18 }

    pub consuming fun cooled(by delta: i64) -> i64 { self.celsius -% delta }
}

pub struct Thermostat {
    pub var mode: i64
    pub var room: Temperature

    pub mutating fun reset() { self.room.fahrenheit = 32 }
}

pub fun addInto(_ target: inout i64, _ delta: i64) { target = target +% delta }

pub fun takeCounter(_ c: consuming Counter) -> i64 { c.value }

pub fun incremented(_ x: consuming i64) -> i64 {
    x = x +% 1
    x
}

pub fun peekCounter(_ c: borrowing Counter) -> i64 { c.steps }

suite "Family 1 Slice P2: static, mutating/consuming, implicit self, inout & consume" {
    test "static fun factories and implicit borrowing self methods" {
        let c: Counter = Counter.make(start: 21)
        expect(c.doubled() == 42)
        expect(c.sum(plus: Counter.zero()) == 21)
        let start: Phase = Phase.initial()
        expect(start.isActive() == false)
        expect(Phase.running.isActive())
    }

    test "mutating fun writes back through the synthesized inout self" {
        var c: Counter = Counter.zero()
        c.bump(by: 5)
        c.bump(by: 6)
        expect(c.value == 11 && c.steps == 2)
        c.reset()
        expect(c.value == 0 && c.steps == 0)
    }

    test "consuming fun, consuming/borrowing params, inout args and consume operands" {
        var total: i64 = 1
        addInto(inout total, 41)
        expect(total == 42)
        var c: Counter = Counter.make(start: 3)
        c.bump(by: 4)
        expect(peekCounter(c) == 1)
        expect(takeCounter(consume c) == 7)
        let d: Counter = Counter.make(start: 9)
        expect(d.finish() == 9)
        expect(Counter.zero().discard() == 7)
        expect(incremented(41) == 42)
    }

    test "enum mutating fun writes 'self' back through the receiver and reads computed properties" {
        var p: Phase = Phase.initial()
        expect(p.isIdle)
        p.start()
        expect(p.isActive() && !p.isIdle)
    }

    test "computed get/set/newValue, static var, Self, compound assignment and consuming receivers" {
        var t: Temperature = Temperature.boiling()
        expect(t.fahrenheit == 212 && t.kelvin == 373 && Temperature.freezing == 32)
        t.fahrenheit = 32
        expect(t.celsius == 0)
        t.doubled = 40
        expect(t.celsius == 20 && t.doubled == 40)
        t.doubled += 10
        expect(t.celsius == 25)
        t.warm()
        expect(t.celsius == 35)
        expect(t.cooled(by: 5) == 30 && Temperature.boilingFahrenheit == 212)
    }

    test "setters write through nested places and nested stored fields write back" {
        var h: Thermostat = Thermostat(mode: 1, room: Temperature(celsius: 10))
        h.room.fahrenheit = 212
        expect(h.room.celsius == 100 && h.mode == 1)
        h.room.doubled += 20
        expect(h.room.celsius == 110)
        h.room.celsius -= 10
        expect(h.room.celsius == 100)
        h.reset()
        expect(h.room.celsius == 0 && h.mode == 1)
        var total: i64 = 0
        addInto(inout h.room.celsius, 7)
        addInto(inout h.mode, 1)
        addInto(inout total, h.mode)
        expect(h.room.celsius == 7 && h.mode == 2 && total == 2)
    }
}
