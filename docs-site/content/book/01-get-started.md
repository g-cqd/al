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

```al
test "larger picks the greater value" {
    expect(larger(3, 9) == 9)
    expect(larger(42, 12) == 42)
}
```

Run it with `al test`:

```sh
al test hello.al
# ok: larger picks the greater value
```

## 4. Try Your First Compile-Time Proof

One thing that makes `al` special is that the compiler can **mathematically prove** functions safe before you ever run them.

Take division: dividing by zero crashes in most languages. In `al`, write a tiny `spec` block stating that the divisor must be positive:

```al
mod app.math

/// Divides `a` by `b`; proven free of division-by-zero at compile time.
pub fun safeDivide(_ a: u64, by b: u64) -> u64
spec {
    requires b > 0
} {
    a / b
}

test "safeDivide computes exact integer quotient" {
    expect(safeDivide(42, by: 6) == 7)
}
```

Now run `al verify`:

```sh
al verify math.al
# proven: safeDivide (1 obligation, FormalSAT)
```

If you remove `requires b > 0`, `al verify` catches the bug immediately and prints a concrete counterexample (`b = 0`) instead of waiting for a crash at runtime.

## 5. Build for Production

When you are ready to ship, `al build` emits native LLVM IR, WebAssembly, or portable C11 from the exact same source:

```sh
al build hello.al --target llvm -o hello.ll
al build hello.al --target wasm -o hello.wasm
al build hello.al --target c -o hello.c
```

Ready to see the rest of the language? Continue to **A Tour of al** below, or browse the [Standard Library](/api/) and [CLI Reference](/reference/01-cli-reference/).
