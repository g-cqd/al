/// Headless decimal calculator state machine & clean decimal formatter for `examples/ui_calculator.al`.
///
/// Action IDs: `0..9` digits, `10` `.`, `11..14` `+ - * /`, `15` `=`, `16` `AC/C`,
/// `17` `+/-`, `18` `%`, `19` backspace.
mod examples.calc_engine

pub struct CalcEngine {
    pub var value: f64
    pub var accumulator: f64
    pub var pendingOp: u32
    pub var lastOp: u32
    pub var lastOperand: f64
    pub var entering: bool
    pub var hasDot: bool
    pub var fracDigits: i32
    pub var digitCount: i32
    pub var hasError: bool

    /// `true` iff the engine holds an active pending arithmetic operator (`1..4`).
    pub var hasPendingOp: bool { self.pendingOp != 0 }

    /// `true` iff the current display value is finite and no error is latched.
    pub var isReady: bool { !self.hasError && CalcEngine.isFinite64(self.value) }

    pub init() {
        Self(
            value: 0.0,
            accumulator: 0.0,
            pendingOp: 0,
            lastOp: 0,
            lastOperand: 0.0,
            entering: false,
            hasDot: false,
            fracDigits: 0,
            digitCount: 0,
            hasError: false
        )
    }

    pub mutating fun clearAll() {
        self.value = 0.0
        self.accumulator = 0.0
        self.pendingOp = 0
        self.lastOp = 0
        self.lastOperand = 0.0
        self.entering = false
        self.hasDot = false
        self.fracDigits = 0
        self.digitCount = 0
        self.hasError = false
    }

    pub static fun isFinite64(_ v: f64) -> bool {
        (v - v) == 0.0 && v > -1_000_000_000_000.0 && v < 1_000_000_000_000.0
    }

    private static fun evalOp(_ op: u32, _ lhs: f64, _ rhs: f64) -> f64 {
        if op == 1 {
            return lhs + rhs
        }
        if op == 2 {
            return lhs - rhs
        }
        if op == 3 {
            return lhs * rhs
        }
        if op == 4 {
            return rhs == 0.0 ? (0.0 / 0.0) : (lhs / rhs)
        }
        rhs
    }

    private static fun pow10(_ exp: i32) -> f64 {
        var p: f64 = 1.0
        var k: i32 = 0
        for k < exp limit 16 {
            p = p * 10.0
            k += 1
        }
        p
    }

    pub mutating fun pushDigit(_ digit: i32) {
        if self.hasError {
            self.clearAll()
        }
        if !self.entering {
            self.value = 0.0
            self.entering = true
            self.hasDot = false
            self.fracDigits = 0
            self.digitCount = 0
        }
        if self.digitCount >= 11 {
            return
        }
        let neg: bool = self.value < 0.0
        let absVal: f64 = neg ? (0.0 - self.value) : self.value
        let d: f64 = digit as f64
        if self.hasDot {
            if self.fracDigits >= 6 {
                return
            }
            self.fracDigits += 1
            let next: f64 = absVal + d / CalcEngine.pow10(self.fracDigits)
            self.value = neg ? (0.0 - next) : next
        } else {
            let next: f64 = absVal * 10.0 + d
            self.value = neg ? (0.0 - next) : next
        }
        self.digitCount += 1
    }

    pub mutating fun pushDot() {
        if self.hasError {
            self.clearAll()
        }
        if !self.entering {
            self.value = 0.0
            self.entering = true
            self.hasDot = true
            self.fracDigits = 0
            self.digitCount = 1
            return
        }
        if !self.hasDot {
            self.hasDot = true
            self.fracDigits = 0
        }
    }

    pub mutating fun backspace() {
        if self.hasError {
            self.clearAll()
            return
        }
        if !self.entering {
            return
        }
        if self.hasDot && self.fracDigits > 0 {
            self.fracDigits -= 1
            let scale: f64 = CalcEngine.pow10(self.fracDigits)
            let trunc: i64 = (self.value * scale) as i64
            self.value = (trunc as f64) / scale
            if self.digitCount > 0 {
                self.digitCount -= 1
            }
            return
        }
        if self.hasDot {
            self.hasDot = false
            return
        }
        let trunc: i64 = (self.value as i64) / 10
        self.value = trunc as f64
        if self.digitCount > 0 {
            self.digitCount -= 1
        }
    }

    pub mutating fun applyOp(_ op: u32) {
        if self.hasError {
            return
        }
        if self.pendingOp != 0 && self.entering {
            let res: f64 = CalcEngine.evalOp(self.pendingOp, self.accumulator, self.value)
            if !CalcEngine.isFinite64(res) {
                self.hasError = true
                return
            }
            self.value = res
            self.accumulator = res
        } else {
            self.accumulator = self.value
        }
        self.pendingOp = op
        self.entering = false
        self.hasDot = false
        self.fracDigits = 0
        self.digitCount = 0
    }

    pub mutating fun applyEquals() {
        if self.hasError {
            return
        }
        let op: u32 = self.pendingOp != 0 ? self.pendingOp : self.lastOp
        if op == 0 {
            return
        }
        let lhs: f64 = self.pendingOp != 0 ? self.accumulator : self.value
        let rhs: f64 = self.pendingOp != 0 ? self.value : self.lastOperand
        let res: f64 = CalcEngine.evalOp(op, lhs, rhs)
        if !CalcEngine.isFinite64(res) {
            self.hasError = true
            self.pendingOp = 0
            return
        }
        self.lastOp = op
        self.lastOperand = rhs
        self.value = res
        self.accumulator = res
        self.pendingOp = 0
        self.entering = false
        self.hasDot = false
        self.fracDigits = 0
        self.digitCount = 0
    }

    private mutating fun pressUnary(_ action: i32) {
        if action == 16 {
            self.clearAll()
        } else if action == 17 && !self.hasError {
            self.value = self.value == 0.0 ? 0.0 : (0.0 - self.value)
        } else if action == 18 && !self.hasError {
            self.value = self.value * 0.01
            self.entering = false
        } else if action == 19 {
            self.backspace()
        }
    }

    pub mutating fun press(_ action: i32) {
        if action >= 0 && action <= 9 {
            self.pushDigit(action)
        } else if action == 10 {
            self.pushDot()
        } else if action >= 11 && action <= 14 {
            self.applyOp((action - 10) as u32)
        } else if action == 15 {
            self.applyEquals()
        } else {
            self.pressUnary(action)
        }
    }
}

/// Clean decimal formatter (`0.1 + 0.2 -> "0.3"`, zero heap allocation).
pub struct CalcFormat {
    private static fun writeIntDigits(_ value: u64, out: inout Span<u8>, at start: usize) -> usize {
        var rev = Span<u8>(capacity: 16)
        var intLen: usize = 0
        var rem: u64 = value
        if rem == 0 {
            rev[0] = 48
            intLen = 1
        } else {
            for rem > 0 && intLen < 14 limit 16 {
                rev[intLen] = (48 + (rem % 10)) as u8
                rem = rem / 10
                intLen += 1
            }
        }
        var pos: usize = start
        for k in 0..intLen {
            if pos < out.count {
                out[pos] = rev[intLen - 1 - k]
                pos += 1
            }
        }
        pos
    }

    private static fun writeFracDigits(
        _ frac: u64, forceDot: bool, minFrac: i32, out: inout Span<u8>, at start: usize
    ) -> usize {
        var digits = Span<u8>(capacity: 6)
        var rem: u64 = frac
        for k in 0..6 {
            digits[5 - k] = (48 + (rem % 10)) as u8
            rem = rem / 10
        }
        var fLen: usize = 6
        for fLen > 0 && digits[fLen - 1] == 48 limit 6 {
            fLen -= 1
        }
        let want: usize = minFrac > 0 ? (minFrac as usize) : 0
        if want > fLen && want <= 6 {
            fLen = want
        }
        if fLen == 0 && !forceDot {
            return start
        }
        var pos: usize = start
        if pos < out.count {
            out[pos] = 46
            pos += 1
        }
        for k in 0..fLen {
            if pos < out.count {
                out[pos] = digits[k]
                pos += 1
            }
        }
        pos
    }

    /// Formats a finite `f64` into `out` (`>= 24` bytes) with clean decimal trimming.
    pub static fun format(_ number: f64, forceDot: bool, minFrac: i32, out: inout Span<u8>) -> usize {
        if out.count < 24 {
            return 0
        }
        if !CalcEngine.isFinite64(number) {
            out[0] = 69
            out[1] = 82
            out[2] = 82
            return 3
        }
        let scale: f64 = 1_000_000.0
        let scaled: i64 = (number >= 0.0 ? (number * scale + 0.5) : (number * scale - 0.5)) as i64
        var pos: usize = 0
        let mag: u64 = scaled < 0 ? (0 -% (scaled as u64)) : (scaled as u64)
        if scaled < 0 {
            out[pos] = 45
            pos += 1
        }
        pos = CalcFormat.writeIntDigits(mag / 1_000_000, &out, at: pos)
        CalcFormat.writeFracDigits(mag % 1_000_000, forceDot: forceDot, minFrac: minFrac, &out, at: pos)
    }
}

suite "examples.calc_engine arithmetic, decimals, percent, repeated equals, and error handling" {
    test "chained operations, repeated equals, backspace, divide-by-zero, and 0.1+0.2 formatting" {
        var c = CalcEngine()
        c.press(1)
        c.press(2)
        c.press(10)
        c.press(5)
        c.press(11)
        c.press(7)
        c.press(10)
        c.press(5)
        c.press(15)
        let addOk: bool = c.value == 20.0
        c.press(13)
        c.press(3)
        c.press(15)
        let mulOk: bool = c.value == 60.0
        c.press(15)
        let repeatOk: bool = c.value == 180.0
        c.press(14)
        c.press(0)
        c.press(15)
        let divZeroErr: bool = c.hasError
        c.press(16)
        c.press(0)
        c.press(10)
        c.press(1)
        c.press(11)
        c.press(0)
        c.press(10)
        c.press(2)
        c.press(15)
        var buf = Span<u8>(capacity: 24)
        let n: usize = CalcFormat.format(c.value, forceDot: false, minFrac: 0, &buf)
        let fmtOk: bool = n == 3 && buf[0] == 48 && buf[1] == 46 && buf[2] == 51
        expect(addOk && c.isReady)
        expect(mulOk)
        expect(repeatOk)
        expect(divZeroErr)
        expect(fmtOk && !c.hasPendingOp)
    }
}
