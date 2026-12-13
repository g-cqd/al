mod al.bootstrap.emit.wasm_obj

/// Self-hosted WebAssembly 1.0 binary encoder & SoA SSA-IR -> WASM compiler in pure `al`.
///
/// Replaces Swift's LEB128 binary encoders in `Sources/AlEmitWasm/WasmEmitter+Encoding.swift`
/// and compiles `SsaIR` streams directly into standalone executable `.wasm` modules.
pub struct SelfHostWasm {
    /// WebAssembly binary header size (`\0asm\x01\x00\x00\x00`) is 8 bytes.
    pub fun header_size() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 8
    } { 8 }

    /// Encodes unsigned 32-bit `value` as ULEB128 into `out[0..5)`; returns bytes written (`1..5`).
    pub fun encode_uleb32(_ value: u32, mut out: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count >= 5
        ensures  result >= 1 && result <= 5
    } {
        var v: u32 = value
        var n: usize = 0
        for n < 5 limit 5 invariant n <= 5 {
            var b: u8 = (v & 0x7F) as u8
            v = v >> 7
            if v != 0 { b = b | 0x80 }
            out[n] = b
            n += 1
            if v == 0 { return n }
        }
        n >= 1 && n <= 5 ? n : 5
    }

    /// Encodes signed 64-bit `value` as SLEB128 into `out[0..10)`; returns bytes written (`1..10`).
    pub fun encode_sleb64(_ value: i64, mut out: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count >= 10
        ensures  result >= 1 && result <= 10
    } {
        var v: i64 = value
        var n: usize = 0
        for n < 10 limit 10 invariant n <= 10 {
            let b_raw: u8 = (v & 0x7F) as u8
            v = v >> 7
            let sign_bit: bool = (b_raw & 0x40) != 0
            let done: bool = (v == 0 && !sign_bit) || (v == -1 && sign_bit)
            out[n] = done ? b_raw : (b_raw | 0x80)
            n += 1
            if done { return n }
        }
        n >= 1 && n <= 10 ? n : 10
    }

    private fun pushByte(mut out: Span<u8>, at pos: usize, _ b: u8) -> usize {
        if pos < out.count { out[pos] = b }
        pos + 1
    }

    private fun push_uleb(mut out: Span<u8>, at pos: usize, _ value: u32) -> usize {
        var v: u32 = value
        var p: usize = pos
        for p < pos + 5 limit 5 {
            var b: u8 = (v & 0x7F) as u8
            v = v >> 7
            if v != 0 { b = b | 0x80 }
            if p < out.count { out[p] = b }
            p += 1
            if v == 0 { return p }
        }
        p
    }

    private fun push_sleb(mut out: Span<u8>, at pos: usize, _ value: i64) -> usize {
        var v: i64 = value
        var p: usize = pos
        for p < pos + 10 limit 10 {
            let b_raw: u8 = (v & 0x7F) as u8
            v = v >> 7
            let sign_bit: bool = (b_raw & 0x40) != 0
            let done: bool = (v == 0 && !sign_bit) || (v == -1 && sign_bit)
            if p < out.count { out[p] = done ? b_raw : (b_raw | 0x80) }
            p += 1
            if done { return p }
        }
        p
    }

    private fun emit_ir_inst(_ w: u64, mut body: Span<u8>, at pos: usize) -> usize {
        let op: u8 = SsaIR.op(w)
        let d: u32 = SsaIR.dst(w) & 15
        let l: u32 = SsaIR.lhs(w) & 15
        let r: u32 = SsaIR.rhs(w) & 15
        var p: usize = pos
        if op == 1 {
            p = SelfHostWasm.pushByte(mut body, at: p, 0x41)
            p = SelfHostWasm.push_sleb(mut body, at: p, SsaIR.imm20(w) as i64)
            p = SelfHostWasm.pushByte(mut body, at: p, 0x21)
            return SelfHostWasm.push_uleb(mut body, at: p, d)
        }
        if op >= 2 && op <= 7 {
            p = SelfHostWasm.pushByte(mut body, at: p, 0x20)
            p = SelfHostWasm.push_uleb(mut body, at: p, l)
            p = SelfHostWasm.pushByte(mut body, at: p, 0x20)
            p = SelfHostWasm.push_uleb(mut body, at: p, r)
            let wop: u8 = op == 2 ? 0x6A : (op == 3 ? 0x6B : (op == 4 ? 0x6C : (op == 5 ? 0x73 : (op == 6 ? 0x71 : 0x72))))
            p = SelfHostWasm.pushByte(mut body, at: p, wop)
            p = SelfHostWasm.pushByte(mut body, at: p, 0x21)
            return SelfHostWasm.push_uleb(mut body, at: p, d)
        }
        if op == 8 {
            p = SelfHostWasm.pushByte(mut body, at: p, 0x20)
            p = SelfHostWasm.push_uleb(mut body, at: p, l)
            p = SelfHostWasm.pushByte(mut body, at: p, 0x21)
            return SelfHostWasm.push_uleb(mut body, at: p, d)
        }
        if op == 9 {
            p = SelfHostWasm.pushByte(mut body, at: p, 0x20)
            return SelfHostWasm.push_uleb(mut body, at: p, l)
        }
        p
    }

    private fun emit_ir_body(_ insts: Span<u64>, count: usize, mut body: Span<u8>) -> usize {
        var p: usize = 0
        p = SelfHostWasm.pushByte(mut body, at: p, 1)
        p = SelfHostWasm.pushByte(mut body, at: p, 16)
        p = SelfHostWasm.pushByte(mut body, at: p, 0x7F)
        let hi: usize = count <= insts.count ? count : insts.count
        for i in 0..hi {
            p = SelfHostWasm.emit_ir_inst(insts[i], mut body, at: p)
        }
        SelfHostWasm.pushByte(mut body, at: p, 0x0B)
    }

    /// Compiles an `SsaIR` instruction stream into a standalone WebAssembly 1.0 binary exporting `main() -> i32`.
    pub fun emit_ir_module(_ insts: Span<u64>, count: usize, mut scratch: Span<u8>, mut out: Span<u8>) -> usize {
        if out.count < 64 { return 0 }
        out[0] = 0x00; out[1] = 0x61; out[2] = 0x73; out[3] = 0x6D
        out[4] = 0x01; out[5] = 0x00; out[6] = 0x00; out[7] = 0x00
        var p: usize = 8
        out[p] = 1; out[p + 1] = 5; out[p + 2] = 1; out[p + 3] = 0x60; out[p + 4] = 0; out[p + 5] = 1; out[p + 6] = 0x7F
        p += 7
        out[p] = 3; out[p + 1] = 2; out[p + 2] = 1; out[p + 3] = 0
        p += 4
        out[p] = 7; out[p + 1] = 8; out[p + 2] = 1; out[p + 3] = 4
        out[p + 4] = 109; out[p + 5] = 97; out[p + 6] = 105; out[p + 7] = 110
        out[p + 8] = 0; out[p + 9] = 0
        p += 10
        let blen: usize = SelfHostWasm.emit_ir_body(insts, count: count, mut scratch)
        let body_hdr_len: usize = blen < 128 ? 1 : (blen < 16384 ? 2 : 3)
        let sec_size: u32 = (1 + body_hdr_len + blen) as u32
        p = SelfHostWasm.pushByte(mut out, at: p, 10)
        p = SelfHostWasm.push_uleb(mut out, at: p, sec_size)
        p = SelfHostWasm.pushByte(mut out, at: p, 1)
        p = SelfHostWasm.push_uleb(mut out, at: p, blen as u32)
        for i in 0..blen { p = SelfHostWasm.pushByte(mut out, at: p, scratch[i]) }
        p
    }
}

/// Top-level C-ABI bootstrap entry point: encode ULEB128 into `out`.
pub fun al_wasm_encode_uleb(_ value: u32, mut out: Span<u8>) -> usize {
    if out.count < 5 { return 0 }
    SelfHostWasm.encode_uleb32(value, mut out)
}

/// Top-level C-ABI bootstrap entry point: encode SLEB128 into `out`.
pub fun al_wasm_encode_sleb(_ value: i64, mut out: Span<u8>) -> usize {
    if out.count < 10 { return 0 }
    SelfHostWasm.encode_sleb64(value, mut out)
}

/// Top-level C-ABI bootstrap entry point: compile an `SsaIR` stream into a standalone `.wasm` module.
pub fun al_ir_emit_wasm(_ insts: Span<u64>, count: usize, mut scratch: Span<u8>, mut out: Span<u8>) -> usize {
    SelfHostWasm.emit_ir_module(insts, count: count, mut scratch, mut out)
}
