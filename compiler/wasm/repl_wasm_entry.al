/// Freestanding WebAssembly (`--target wasm32`) Entry Point for the `al` Browser Playground REPL.
mod compiler.wasm.repl_wasm_entry

use compiler.wasm.repl_core

@export("malloc")
pub fun wasmMalloc(_ bytes: u32) -> u32 {
    let aligned: u32 = (bytes +% 15) & (~(15 as u32))
    let need: u32 = aligned == 0 ? 16 : aligned
    unsafe {
        var meta: *u32 = 393216
        var cur: u32 = meta[1]
        if cur < 524288 {
            cur = 524288
        }
        let next: u32 = cur +% need
        if next > 8126464 || next < cur {
            return 0
        }
        meta[1] = next
        cur
    }
}

@export("calloc")
pub fun wasmCalloc(_ count: u32, _ elemSize: u32) -> u32 {
    let total: u32 = count *% elemSize
    let ptr: u32 = wasmMalloc(total)
    if ptr != 0 {
        unsafe {
            var p: *u8 = ptr as u64
            for i in 0..(total as usize) {
                p[i] = 0
            }
        }
    }
    ptr
}

@export("realloc")
pub fun wasmRealloc(_ oldPtr: u32, _ newBytes: u32) -> u32 {
    let dst: u32 = wasmMalloc(newBytes)
    if dst != 0 && oldPtr != 0 {
        unsafe {
            let srcP: *u8 = oldPtr as u64
            var dstP: *u8 = dst as u64
            for i in 0..(newBytes as usize) {
                dstP[i] = srcP[i]
            }
        }
    }
    dst
}

@export("free")
pub fun wasmFree(_ ptr: u32) {
    let _ = ptr
}

@export("al_repl_in_ptr")
pub fun alReplInPtr() -> u32 { 262144 }

@export("al_repl_in_cap")
pub fun alReplInCap() -> u32 { 65536 }

@export("al_repl_out_ptr")
pub fun alReplOutPtr() -> u32 { 327680 }

@export("al_repl_out_len")
pub fun alReplOutLen() -> u32 {
    unsafe { ((393216 as u64) as *u32)[0] }
}

@export("al_repl_mode")
pub fun alReplMode(_ mode: u32, _ inLen: u32) -> u32 {
    let clamped: usize = inLen > 65536 ? 65536 : (inLen as usize)
    unsafe {
        var meta: *u32 = 393216
        meta[0] = 0
        meta[1] = 524288
    }
    var srcBuf = Span<u8>(heap: clamped +% 1)
    var outBuf = Span<u8>(heap: 65536)
    unsafe {
        let inP: *u8 = 262144
        for i in 0..clamped {
            srcBuf[i] = inP[i]
        }
    }
    var cur = Span<usize>(stack: 1)
    let rc: u32 = ReplCore.execute(mode: mode, srcBuf[0..clamped], &outBuf, &cur)
    let written: usize = cur[0] > 65536 ? 65536 : cur[0]
    unsafe {
        var outP: *u8 = 327680
        for i in 0..written {
            outP[i] = outBuf[i]
        }
        var meta: *u32 = 393216
        meta[0] = written as u32
    }
    rc
}
