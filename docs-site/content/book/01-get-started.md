---
title: "Get Started"
summary: "Install al, write your first function and test, run a simple compile-time proof, and build a native binary in five minutes."
order: 1
part: "Welcome to al"
---

`al` is a compiled language designed to feel as clear as Swift while giving you predictable performance and compile-time safety checks. You only need a single `.al` file and the `al` CLI to write, test, verify, and run programs.

## 1. Install the `al` CLI

`al` is 100% self-hosted (zero Swift, zero C compiler source). Bootstrap `build/al` directly from the verified Wheeler DDC seed on macOS or Linux:

```sh
git clone https://github.com/g-cqd/al.git
cd al
bash seed/bootstrap.sh build/al
./build/al --help
```

Copy or symlink `build/al` to `~/.local/bin/al` so you can run `al` from any directory.

## 2. Write Your First File

Every `.al` file starts with a `mod` declaration naming the module. Create `hello.al`:

<!-- al:snippet docs/snippets/book_01_get_started.al#hello -->
```al
mod app.hello

/// Returns the larger of two integers.
pub fun larger(_ a: i32, _ b: i32) -> i32 {
    a >= b ? a : b
}

pub fun main() -> i32 {
    let answer: i32 = larger(12, 42)
    answer == 42 ? 0 : 1
}
```

Run it directly with `al run`:

```sh
al run hello.al
```

Notice two small details already:
- Statements end at a newline — no semicolons required.
- The last expression of a function (`a >= b ? a : b`) is automatically its return value.

## 3. Add a Built-In Test

Tests live right inside your `.al` files using `test` blocks — no extra dependencies or test framework setup needed. Add a test to `hello.al`:

<!-- al:snippet docs/snippets/book_01_get_started.al#hello_test -->
```al
/// Returns the larger of two integers.
pub fun pickLarger(_ a: i32, _ b: i32) -> i32 {
    a >= b ? a : b
}

test "pickLarger picks the greater value" {
    expect(pickLarger(3, 9) == 9)
    expect(pickLarger(42, 12) == 42)
}
```

Run it with `al test`:

```sh
al test hello.al
# ok: larger picks the greater value
```

## 4. Try Your First Compile-Time Proof

One thing that makes `al` special is that the compiler can **mathematically verify** `spec` contracts before you ever run your program.

Write a `spec` block stating your function's precondition (`requires`) and postcondition (`ensures`):

<!-- al:snippet docs/snippets/book_01_math.al#clamp_non_neg -->
```al
proven mod app.math

/// Clamps `value` to `0...max`; verified against its `spec` contract at compile time.
pub fun clampNonNeg(_ value: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if value < 0 {
        0
    } else if value > max {
        max
    } else {
        value
    }
}

test "clampNonNeg enforces bounds" {
    expect(clampNonNeg(-5, max: 100) == 0)
    expect(clampNonNeg(42, max: 100) == 42)
    expect(clampNonNeg(150, max: 100) == 100)
}
```

Now run `al verify`:

```sh
al verify --certify-rup math.al
# al-pure-verify: 1 files | ... RUP-certified proofs, 0 errors
```

If your implementation violates `ensures result >= 0 && result <= max`, `al verify` rejects the file at compile time instead of waiting for a failure at runtime.

## 5. Build for Production

When you are ready to ship, `al` compiles native binaries, cross-target objects, textual LLVM IR, or portable C11 from the exact same source:

```sh
al build -O3 hello.al -o hello
al build-obj -O3 --target wasm32 hello.al -o hello.wasm.o
al emit-llvm hello.al -o hello.ll
al emit-c hello.al -o hello.c
```

Ready to see the rest of the language? Continue to **A Tour of al** below, or browse the [Standard Library](/api/) and [CLI Reference](/reference/01-cli-reference/).
