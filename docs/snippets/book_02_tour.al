proven mod docs.snippets.book_02_tour

// al:region values
pub fun computeTotal() -> i32 {
    let unitPrice: i32 = 15
    var quantity: i32 = 3
    quantity += 1

    let subtotal: i32 = unitPrice * quantity
    subtotal
}
// al:endregion values

// al:region functions
pub fun clamp(_ value: i32, min lower: i32, max upper: i32) -> i32 {
    if value < lower { return lower }
    if value > upper { return upper }
    value
}

test "clamp stays within bounds" {
    expect(clamp(-4, min: 0, max: 10) == 0)
    expect(clamp(7, min: 0, max: 10) == 7)
    expect(clamp(25, min: 0, max: 10) == 10)
}
// al:endregion functions

// al:region control
pub fun sumUpTo(_ n: usize) -> usize {
    var total: usize = 0
    for i in 0..n {
        total = total +% i
    }
    total
}

pub fun dayKind(_ day: i32) -> i32 {
    switch day {
        case 6 { 0 }
        case 7 { 0 }
        default { 1 }
    }
}
// al:endregion control

// al:region structs
pub struct Counter {
    pub static let maxValue: u32 = 100
    pub var value: u32

    pub init(start: u32 = 0) {
        Self(value: start)
    }

    pub mutating fun increment(by step: u32 = 1) {
        let next: u32 = self.value +% step
        self.value = next <= Counter.maxValue ? next : Counter.maxValue
    }
}

test "counter stops at maxValue" {
    var c: Counter = Counter(start: 95)
    c.increment(by: 10)
    expect(c.value == 100)
}
// al:endregion structs

// al:region enums
pub enum Status {
    case pending
    case ready(u32)
    case failed(i32)
}

pub fun statusCode(_ status: Status) -> i32 {
    switch status {
        case .pending { 0 }
        case .ready(items) { items as i32 }
        case .failed(err) { err }
    }
}
// al:endregion enums

// al:region errors
pub enum ParseError {
    case empty
    case tooLarge(u32)
}

pub fun checkLimit(_ value: u32, max: u32) throws(ParseError) -> u32 {
    if value == 0 { throw .empty }
    if value > max { throw .tooLarge(value) }
    value
}

pub fun checkedOrDefault(_ value: u32) -> u32 {
    do {
        try checkLimit(value, max: 100)
    } catch _ {
        0
    }
}
// al:endregion errors

// al:region verified
pub fun average(_ a: u32, _ b: u32) -> u32
spec {
    requires a <= b
    ensures  result >= a && result <= b
} {
    a + ((b - a) / 2)
}
// al:endregion verified

// al:region actors
pub actor VisitCounter {
    var count: u64

    pub mutating fun hit() -> u64 {
        self.count = self.count +% 1
        self.count
    }
}

pub async fun recordTwoVisits() -> u64 {
    var counter: VisitCounter = VisitCounter(count: 0)
    let _ = await counter.hit()
    await counter.hit()
}
// al:endregion actors

test "tour core functions execute accurately" {
    expect(computeTotal() == 60)
    expect(sumUpTo(5) == 10)
    expect(dayKind(6) == 0)
    expect(dayKind(3) == 1)
    expect(statusCode(.ready(7)) == 7)
    expect(checkedOrDefault(42) == 42)
    expect(checkedOrDefault(0) == 0)
    expect(average(10, 20) == 15)
}
