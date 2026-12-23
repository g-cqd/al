mod docs.snippets.book_04_control

// al:region conditionals
pub fun classify(_ score: u32) -> u32 {
    if score >= 90 {
        3
    } else if score >= 70 {
        2
    } else {
        1
    }
}

pub fun maxU32(_ a: u32, _ b: u32) -> u32 {
    a >= b ? a : b
}
// al:endregion conditionals

// al:region guard_early
pub fun firstNonZero(_ xs: Span<u32>) -> u32 {
    guard xs.count > 0 else { return 0 }
    xs[0]
}
// al:endregion guard_early

// al:region switch_enum
pub enum LogLevel {
    case debug
    case info
    case warn
    case error
}

pub fun severityCode(_ level: LogLevel) -> u32 {
    switch level {
        case .debug { 0 }
        case .info { 1 }
        case .warn { 2 }
        case .error { 3 }
    }
}
// al:endregion switch_enum

// al:region bounded_loop
pub fun findByte(_ data: Span<u8>, target: u8) -> usize {
    var idx: usize = 0
    while idx < data.count limit 65_536 {
        if data[idx] == target { return idx }
        idx += 1
    }
    data.count
}
// al:endregion bounded_loop

// al:region rect_init
pub struct Rect {
    pub let width: f32
    pub let height: f32
    pub let x: f32
    pub let y: f32

    pub init(width: f32, height: f32, x: f32 = 0.0, y: f32 = 0.0) {
        Self(width: width, height: height, x: x, y: y)
    }

    pub fun area() -> f32 {
        self.width * self.height
    }
}
// al:endregion rect_init

// al:region defer_buffer
pub fun processBuffer(bytes: usize) spec { effects unsafe } {
    let raw: u64 = UnsafeRawBuffer.alloc(bytes: bytes)
    if raw == 0 { return }
    defer { UnsafeRawBuffer.free(raw) }
    // Use `raw` safely; freed automatically on every exit path.
}
// al:endregion defer_buffer

// al:region defer_on_error
pub enum StepError {
    case aborted
}

pub fun commitStep(_ shouldFail: bool, log: inout Span<u32>) throws(StepError) {
    defer { log[0] = 1 }            // Runs on every exit
    defer(on_error) { log[1] = 1 }  // Runs ONLY when throwing
    if shouldFail { throw .aborted }
}
// al:endregion defer_on_error

test "control flow snippets execute accurately" {
    expect(classify(95) == 3 && classify(75) == 2 && classify(40) == 1)
    expect(maxU32(4, 9) == 9)
    let nums: Span<u32> = [7, 8]
    expect(firstNonZero(nums) == 7)
    expect(severityCode(.error) == 3)
    expect(findByte(b"hello", target: 'l') == 2)
    let r: Rect = Rect(width: 3.0, height: 4.0)
    expect(r.area() == 12.0)
    var log = Span<u32>(stack: 2)
    let failed: bool = do {
        try commitStep(true, &log)
        false
    } catch _ {
        true
    }
    expect(failed && log[0] == 1 && log[1] == 1)
}
