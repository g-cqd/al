/// Self-Hosted Stage-2 Direct-LLVM Integration Test (SH17):
/// Exercises general user value structs (`%al_obj`), `self` instance methods, enums,
/// typed `throws` / `try` / `throw` / `do-catch`, zero-copy `Span<u8> = "Hello"`, and `[...]` array literals
/// directly under zero-Swift, zero-C11, zero-text `al3 jit-bin` (`LLVMVerifyModule` + ORC LLJIT).
mod compiler.tests.sh17_structs_enums_throws

/// Typed error domain for arithmetic operations.
pub enum MathErr {
    case divideZero
    case overflow
}

/// 2D integer vector value struct exercising multi-field construction, `self` methods, and field reads.
pub struct Vec2 {
    let x: i64
    let y: i64

    /// Computes the dot product of `self` and `other`.
    pub fun dot(_ other: Vec2) -> i64 {
        (self.x *% other.x) +% (self.y *% other.y)
    }

    /// Returns the component-wise sum of `self` and `other`.
    pub fun addVector(_ other: Vec2) -> Vec2 {
        Vec2(x: self.x +% other.x, y: self.y +% other.y)
    }
}

/// Checked division throwing `MathErr.div_zero` or `MathErr.overflow`.
pub fun safeDivide(_ a: u64, _ b: u64) throws(MathErr) -> u64 {
    if b == 0 {
        throw MathErr.divideZero
    }
    if a > 1_000_000 {
        throw MathErr.overflow
    }
    a / b
}

/// Propagates `MathErr` across function boundaries via `try`.
pub fun compute(_ a: u64, _ b: u64) throws(MathErr) -> u64 {
    let q: u64 = try safeDivide(a, b)
    q *% 10
}

test "SH17 zero-Swift al3 jit-bin: structs, self methods, enums, throws/try/do-catch, Span=Str, array-lit" {
    let a: Vec2 = Vec2(x: 3, y: 4)
    let b: Vec2 = Vec2(x: 5, y: 6)
    let c: Vec2 = a.addVector(b)
    let d: i64 = a.dot(b)

    var caughtDivide: u64 = 99
    do {
        let _x: u64 = try compute(10, 0)
    } catch e {
        caughtDivide = e
    }

    var caughtOvf: u64 = 99
    do {
        let _y: u64 = try compute(2_000_000, 2)
    } catch e {
        caughtOvf = e
    }

    var validValue: u64 = 0
    do {
        validValue = try compute(42, 6)
    } catch e {
        validValue = 999
    }

    let raw: Span<u8> = "Hello"
    var nums: Span<u32> = [10, 20, 30]

    expect(c.x == 8)
    expect(c.y == 10)
    expect(d == 39)
    expect(caughtDivide == 0)
    expect(caughtOvf == 1)
    expect(validValue == 70)
    expect(raw.count == 5)
    expect(raw[0] == 72)
    expect(raw[4] == 111)
    expect(nums.count == 3)
    expect(nums[0] == 10)
    expect(nums[2] == 30)
}
