---
title: "Structs, Enums, and Protocols"
summary: "Value semantics, mutating and consuming methods, linear and local structs, payload enums, protocols, generics, and type aliases."
order: 5
part: "Language Guide"
---

Data modeling in `al` centers on value-typed `struct`s, deterministic `linear struct` resource owners, exhaustive payload `enum`s, and zero-overhead `protocol` abstractions.

## Value Structs and `mutating fun`

Regular `struct` values are copied on assignment and passed immutably. A method receives `self` implicitly and borrows it; write `mutating fun` for a method that changes `self`, or an `inout` parameter (`_ x: inout T`, called as `&x`) for a value the caller lends for writing:

<!-- al:snippet docs/snippets/book_05_structs.al#spring_state -->
```al
pub struct SpringState {
    pub var position: f32
    pub var velocity: f32

    pub init(position: f32 = 0.0, velocity: f32 = 0.0) {
        Self(position: position, velocity: velocity)
    }

    pub mutating fun integrate(acceleration: f32, dt: f32) {
        self.velocity = self.velocity + acceleration * dt
        self.position = self.position + self.velocity * dt
    }
}
```

Nested `mutating` calls write back through field chains automatically (`outer.inner.integrate(...)`).

## Linear Structs (`linear struct`) & Single-Owner Semantics

Mark resource-owning types as `linear struct` so the compiler statically enforces **exact single consumption** on every control-flow path:

- A linear value cannot be silently dropped, duplicated, overwritten in a `var`, or consumed by a closure that does not own it.
- Only another `linear struct` may hold a `linear` field.
- `consuming fun` methods take ownership of `self` (and may modify their own copy).
- If a `linear struct` declares `pub consuming fun release()` (or `pub async consuming fun release()`), `al` automatically releases unconsumed bindings in reverse LIFO order on every exit path.

<!-- al:snippet docs/snippets/book_05_structs.al#owned_buffer -->
```al
pub linear struct OwnedBuffer {
    let address: u64
    pub let capacity: usize

    pub init(capacity: usize) {
        let cap: usize = capacity == 0 ? 64 : capacity
        let raw: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: cap as u64) }
        Self(address: raw, capacity: cap)
    }

    pub consuming fun release() {
        if self.address != 0 {
            unsafe { UnsafeRawBuffer.free(self.address) }
        }
    }
}
```

## Scoped Views (`local struct`)

Use `local struct` for non-escaping stack-bound handles and views (such as arena cursors or borrowed parsers) that must never escape the lexical scope that created them. The ownership checker statically rejects returning a `local struct` from a function or storing one inside a non-`local` struct. Construct them inline via memberwise initialization (`ByteCursor(data: buf, offset: 0)`):

<!-- al:snippet docs/snippets/book_05_structs.al#byte_cursor -->
```al
pub local struct ByteCursor {
    pub let data: Span<u8>
    pub var offset: usize

    pub fun remaining() -> usize {
        self.offset <= self.data.count ? (self.data.count - self.offset) : 0
    }
}
```

## Payload Enums & Exhaustive Pattern Matching

`enum` cases can carry typed payloads and methods. `switch` requires every case to be handled (or an explicit `default`):

<!-- al:snippet docs/snippets/book_05_structs.al#token_enum -->
```al
pub enum Token {
    case eof
    case integer(i64)
    case slice(usize, usize)

    pub fun isEOF() -> bool {
        switch self {
            case .eof { true }
            default { false }
        }
    }
}
```

Leading-dot syntax (`.eof`, `.integer(42)`) works wherever the expected enum type is known from context.

## Protocols & Generics

Define shared behavioral contracts with `protocol` (including `associatedtype`, primary associated types, and protocol extension defaults via `extend`), attach conformances to structs, enums, or primitives (`extend i64: FixedWidthInteger`), and parameterize algorithms or containers with generics (`<T>`):

<!-- al:snippet docs/snippets/book_05_structs.al#protocols_generics -->
```al
pub protocol Describable {
    fun label() -> Str
}

extend Describable {
    pub fun isNonEmpty() -> bool { true }
}

pub struct Pair<A, B> {
    pub let first: A
    pub let second: B

    pub init(_ first: A, _ second: B) {
        Self(first: first, second: second)
    }
}
```

Generics, protocol extensions, and opaque return types (`-> some Protocol`) are monomorphized at compile time — zero boxing, zero virtual dispatch overhead, and full visibility for compile-time verification.
