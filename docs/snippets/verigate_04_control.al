/// VeriGate Chapter 4: Control flow, switch guards, bounded loops, and defer cleanup.
mod verigate.control

// al:region conditionals
pub fun classifyLatency(_ ms: u32) -> u32 {
    if ms <= 10 {
        3
    } else if ms <= 50 {
        2
    } else {
        1
    }
}

pub fun maxPort(_ a: u32, _ b: u32) -> u32 {
    a >= b ? a : b
}
// al:endregion conditionals

// al:region guard_early
pub fun firstHeaderByte(_ frame: Span<u8>) -> u8 {
    guard frame.count > 0 else { return 0 }
    frame[0]
}
// al:endregion guard_early

// al:region switch_enum
pub enum FrameKind {
    case handshake
    case data(u32)
    case heartbeat
    case close
}

pub fun framePriority(_ kind: FrameKind) -> u32 {
    switch kind {
        case .close { 4 }
        case .handshake { 3 }
        case .data(let bytes) if bytes >= 1024 { 2 }
        case .data(_) { 1 }
        case .heartbeat { 0 }
    }
}
// al:endregion switch_enum

// al:region bounded_loop
pub fun findDelimiter(_ frame: Span<u8>, target: u8) -> usize {
    var idx: usize = 0
    while idx < frame.count limit 65_536 {
        if frame[idx] == target { return idx }
        idx += 1
    }
    frame.count
}
// al:endregion bounded_loop

// al:region endpoint_init
pub struct RouteWindow {
    pub let minBytes: u32
    pub let maxBytes: u32
    pub let burstLimit: u32

    pub init(minBytes: u32, maxBytes: u32, burstLimit: u32 = 64) {
        Self(minBytes: minBytes, maxBytes: maxBytes, burstLimit: burstLimit)
    }

    pub fun spanBytes() -> u32 {
        self.maxBytes >= self.minBytes ? (self.maxBytes -% self.minBytes) : 0
    }
}
// al:endregion endpoint_init

// al:region defer_buffer
pub fun scratchFrame(bytes: usize) spec { effects unsafe } {
    let raw: u64 = UnsafeRawBuffer.alloc(bytes: bytes)
    if raw == 0 { return }
    defer { UnsafeRawBuffer.free(raw) }
    // Use `raw` safely; freed automatically on every exit path.
}
// al:endregion defer_buffer

// al:region defer_on_error
pub enum ForwardError {
    case dropped
}

pub fun forwardFrame(_ shouldDrop: bool, log: inout Span<u32>) throws(ForwardError) {
    defer { log[0] = 1 }            // Runs on every exit
    defer(on_error) { log[1] = 1 }  // Runs ONLY when throwing
    if shouldDrop { throw .dropped }
}
// al:endregion defer_on_error

test "VeriGate control flow snippets execute accurately" {
    expect(classifyLatency(5) == 3 && classifyLatency(30) == 2 && classifyLatency(120) == 1)
    expect(maxPort(80, 443) == 443)
    expect(firstHeaderByte(b"VG") == 'V')
    let closeK: FrameKind = .close
    let bigData: FrameKind = .data(2048)
    let smallData: FrameKind = .data(64)
    expect(framePriority(closeK) == 4 && framePriority(bigData) == 2 && framePriority(smallData) == 1)
    expect(findDelimiter(b"HDR:OK", target: ':') == 3)
    let w = RouteWindow(minBytes: 64, maxBytes: 1500)
    expect(w.spanBytes() == 1436 && w.burstLimit == 64)
    var log = Span<u32>(stack: 2)
    let failed: bool = do {
        try forwardFrame(true, &log)
        false
    } catch _ {
        true
    }
    expect(failed && log[0] == 1 && log[1] == 1)
}
