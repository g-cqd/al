mod docs.snippets.book_05_structs

// al:region spring_state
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
// al:endregion spring_state

// al:region owned_buffer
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
// al:endregion owned_buffer

// al:region byte_cursor
pub local struct ByteCursor {
    pub let data: Span<u8>
    pub var offset: usize

    pub fun remaining() -> usize {
        self.offset <= self.data.count ? (self.data.count - self.offset) : 0
    }
}
// al:endregion byte_cursor

// al:region token_enum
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
// al:endregion token_enum

// al:region protocols_generics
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
// al:endregion protocols_generics

test "structs, linear, local, enums, and generics work cleanly" {
    var s: SpringState = SpringState(position: 0.0, velocity: 1.0)
    s.integrate(acceleration: 2.0, dt: 0.5)
    expect(s.velocity == 2.0 && s.position == 1.0)
    let buf: OwnedBuffer = OwnedBuffer(capacity: 32)
    expect(buf.capacity == 32)
    buf.release()
    let rawData: Span<u8> = b"abcd"
    let cursor: ByteCursor = ByteCursor(data: rawData, offset: 1)
    expect(cursor.remaining() == 3 && cursor.data[1] == 'b')
    let eofTok: Token = .eof
    let intTok: Token = .integer(9)
    expect(eofTok.isEOF() && !intTok.isEOF())
    let p: Pair<u32, u32> = Pair<u32, u32>(10, 20)
    expect(p.first == 10 && p.second == 20)
}
