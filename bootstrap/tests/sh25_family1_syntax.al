/// Pure-`al` self-host verification of Family 1 Slice P2: `static fun`, `mutating fun`, `consuming fun`,
/// implicit borrowing `self`, `inout` / `consuming` / `borrowing` parameters, and `inout x` / `consume x`.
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
}

pub fun addInto(_ target: inout i64, _ delta: i64) { target = target +% delta }

pub fun takeCounter(_ c: consuming Counter) -> i64 { c.value }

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
    }
}
