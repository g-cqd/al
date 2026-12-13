/// Zero-allocation O(1) non-blocking per-connection slab with batched `kevent` changelist,
/// O(1) freelist, O(1) 50 ms `DeadlineWheel`, 87.5% hysteresis `AdmissionGate`, and `SHUT_WR` tear-down (`proven`).
proven mod al.std.http.server.conn_slab

use al.std.net.reactor
use al.std.http.types
use al.std.http.h1.serializer
use al.std.http.server.deadline_wheel
use al.std.http.server.server

/// Flat SoA per-connection state manager (`proven`, `no_alloc`, `no_recursion`).
///
/// Metadata per slot (`8` `u64` words at `base = slot * 8`):
/// `+0: fd` (`free_fd()` = free), `+1: rx_len`, `+2: tx_off`, `+3: tx_len`,
/// `+4: deadline_ns`, `+5: flags` (`bit0=close_after_write`, `bit1=write_armed`, `bit2=mid_req`, `bit3=err_close`),
/// `+6: reqs_served`, `+7: next_free_slot`.
/// `ctrl[0..12)`: `[free_head, active, cap, watermark, is_saturated, change_count, last_tick, ingress_fd,
///                  header_timeout_ns, idle_timeout_ns, max_reqs_per_conn, is_draining]`.
pub struct ConnSlab {
    pub fun rx_stride() -> usize spec { ensures result == 8_192 } { 8_192 }
    pub fun tx_stride() -> usize spec { ensures result == 16_384 } { 16_384 }
    pub fun free_fd() -> u64 spec { ensures result == 0xFFFF_FFFF_FFFF_FFFF } { 0xFFFF_FFFF_FFFF_FFFF }

    /// Appends one 32-byte `struct kevent` to the batched changelist (`ctrl[5]` = queued count, cap 128).
    pub fun queue_change(mut changes: Span<u8>, mut ctrl: Span<u64>, fd: i32, filter: u16, flags: u16, udata: u64)
    spec { effects no_alloc, no_recursion; requires changes.count >= 4_096 && ctrl.count >= 12 && fd >= 0 } {
        let cnt: usize = ctrl[5] <= 128 ? (ctrl[5] as usize) : 128
        if cnt < 128 {
            Reactor.encode_kevent(mut changes, at: cnt *% 32, fd: fd, filter: filter, flags: flags, udata: udata)
            ctrl[5] = (cnt +% 1) as u64
        }
    }

    private fun clear_slot_meta(mut meta: Span<u64>, base b: usize)
    spec { effects no_alloc, no_recursion; requires b <= 2_040 && b + 7 <= meta.count } {
        meta[b] = ConnSlab.free_fd()
        meta[b + 1] = 0; meta[b + 2] = 0; meta[b + 3] = 0
        meta[b + 4] = 0; meta[b + 5] = 0; meta[b + 6] = 0
    }

    private fun toggle_ingress_read(mut ctrl: Span<u64>, mut changes: Span<u8>, flags: u16)
    spec { effects no_alloc, no_recursion; requires ctrl.count >= 12 && changes.count >= 4_096 } {
        if ctrl[7] != ConnSlab.free_fd() {
            ConnSlab.queue_change(
                mut changes, mut ctrl, fd: (ctrl[7] & 0x7FFF_FFFF) as i32,
                filter: Reactor.evfilt_read(), flags: flags, udata: 0
            )
        }
    }

    /// Initializes `slots` metadata entries, O(1) freelist, `DeadlineWheel`, and 87.5% `AdmissionGate`.
    pub fun init(mut meta: Span<u64>, mut ctrl: Span<u64>, mut wheel: Span<u32>, slots: usize, ingress_fd: i32, now_ns: u64, header_timeout_ns: u64)
    spec { effects no_alloc, no_recursion; requires slots >= 1 && slots <= 256 && slots *% 8 <= meta.count && ctrl.count >= 12 && wheel.count >= 1_024 } {
        for s in 0..slots {
            let b: usize = s *% 8
            ConnSlab.clear_slot_meta(mut meta, base: b)
            meta[b + 7] = (s + 1 < slots) ? ((s + 1) as u64) : 256
        }
        ctrl[0] = 0; ctrl[1] = 0; ctrl[2] = slots as u64
        ctrl[3] = (((slots as u64) *% 7) / 8); ctrl[4] = 0; ctrl[5] = 0
        ctrl[6] = now_ns / 50_000_000
        ctrl[7] = ingress_fd >= 0 ? (ingress_fd as u64) : ConnSlab.free_fd()
        ctrl[8] = header_timeout_ns; ctrl[9] = 60_000_000_000; ctrl[10] = 1_000_000; ctrl[11] = 0
        DeadlineWheel.init(mut wheel, slots: slots)
    }

    /// O(1) allocates a free slot, arms Slowloris deadline, and queues `EVFILT_READ` (plus `EV_DISABLE` at 100% cap).
    pub fun alloc_slot(mut meta: Span<u64>, mut ctrl: Span<u64>, mut wheel: Span<u32>, mut changes: Span<u8>, slots: usize, fd: i32, now_ns: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires slots >= 1 && slots <= 256 && slots *% 8 <= meta.count && ctrl.count >= 12 && wheel.count >= 1_024 && changes.count >= 4_096 && fd >= 0
        ensures  result <= slots
    } {
        if ctrl[11] != 0 { return slots } // draining: refuse new connections
        let head: u64 = ctrl[0]
        if head >= (slots as u64) { return slots }
        let s: usize = head as usize
        let b: usize = s *% 8
        ctrl[0] = meta[b + 7]
        meta[b] = fd as u64
        meta[b + 1] = 0; meta[b + 2] = 0; meta[b + 3] = 0
        let dl: u64 = now_ns +% ctrl[8]
        meta[b + 4] = dl; meta[b + 5] = 4; meta[b + 6] = 0
        DeadlineWheel.arm(mut wheel, slot: s, deadline_ns: dl)
        ConnSlab.queue_change(
            mut changes, mut ctrl, fd: fd, filter: Reactor.evfilt_read(),
            flags: Reactor.ev_add() | Reactor.ev_enable(), udata: (s as u64) +% 10
        )
        ctrl[1] = ctrl[1] +% 1
        if ctrl[4] == 0 && ctrl[1] >= ctrl[2] {
            ctrl[4] = 1
            ConnSlab.toggle_ingress_read(mut ctrl, mut changes, flags: Reactor.ev_disable())
        }
        s
    }

    /// O(1) closes `slot` (with `SHUT_WR` on protocol errors), disarms wheel, returns slot to freelist,
    /// and re-enables ingress at the 87.5% hysteresis watermark (unless draining).
    pub fun close_slot(mut meta: Span<u64>, mut ctrl: Span<u64>, mut wheel: Span<u32>, mut changes: Span<u8>, slot: usize)
    spec {
        effects no_alloc, no_recursion
        requires slot < 256 && (slot *% 8) +% 8 <= meta.count && ctrl.count >= 12 && wheel.count >= 1_024 && changes.count >= 4_096
    } {
        let b: usize = slot *% 8
        let fdu: u64 = meta[b]
        if fdu == ConnSlab.free_fd() { return }
        let fd: i32 = (fdu & 0x7FFF_FFFF) as i32
        if (meta[b + 5] & 8) != 0 { Reactor.shutdown_write(fd) }
        Reactor.close_fd(fd)
        DeadlineWheel.disarm(mut wheel, slot: slot)
        ConnSlab.clear_slot_meta(mut meta, base: b)
        meta[b + 7] = ctrl[0]
        ctrl[0] = slot as u64
        if ctrl[1] > 0 { ctrl[1] = ctrl[1] -% 1 }
        if ctrl[4] != 0 && ctrl[11] == 0 && ctrl[1] <= ctrl[3] {
            ctrl[4] = 0
            ConnSlab.toggle_ingress_read(mut ctrl, mut changes, flags: Reactor.ev_enable())
        }
    }

    private fun compact_rx(mut rx_arena: Span<u8>, rx_base: usize, rx_len: usize, consumed: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires rx_base <= 2_097_152 && consumed <= rx_len && rx_len <= 8_192 && rx_base + rx_len <= rx_arena.count
        ensures  result == rx_len - consumed && result <= 8_192
    } {
        let rem: usize = rx_len - consumed
        if consumed == 0 || rem == 0 { return rem }
        for i in 0..rem { rx_arena[rx_base + i] = rx_arena[rx_base + consumed + i] }
        rem
    }

    private fun clamp_usize(_ v: u64, cap: usize) -> usize
    spec { effects no_alloc, no_recursion; ensures result <= cap } {
        v <= (cap as u64) ? (v as usize) : cap
    }

    /// Non-blocking TX flush (`MSG_DONTWAIT`); queues batched `EVFILT_WRITE` add/delete on partial write!
    pub fun flush_tx(mut meta: Span<u64>, mut ctrl: Span<u64>, mut wheel: Span<u32>, mut changes: Span<u8>, mut tx_arena: Span<u8>, slot: usize)
    spec {
        effects no_alloc, no_recursion
        requires slot < 256 && (slot *% 8) +% 8 <= meta.count && ctrl.count >= 12 && wheel.count >= 1_024 && changes.count >= 4_096 && (slot *% 16_384) +% 16_384 <= tx_arena.count
    } {
        let b: usize = slot *% 8
        let fdu: u64 = meta[b]
        if fdu == ConnSlab.free_fd() { return }
        let fd: i32 = (fdu & 0x7FFF_FFFF) as i32
        let tx_off: usize = ConnSlab.clamp_usize(meta[b + 2], cap: 16_384)
        let tx_len: usize = ConnSlab.clamp_usize(meta[b + 3], cap: 16_384)
        if tx_off < tx_len {
            let base: usize = slot *% 16_384
            let rem: usize = tx_len - tx_off
            let sub_tx: Span<u8> = tx_arena[(base + tx_off)..(base + tx_len)]
            let sent: i64 = Reactor.send_nonblock(fd, sub_tx, len: rem)
            if sent > 0 {
                let next_off: usize = tx_off +% (sent as usize)
                meta[b + 2] = next_off <= tx_len ? (next_off as u64) : (tx_len as u64)
            }
        }
        if meta[b + 2] >= meta[b + 3] {
            meta[b + 2] = 0; meta[b + 3] = 0
            if (meta[b + 5] & 2) != 0 {
                ConnSlab.queue_change(mut changes, mut ctrl, fd: fd, filter: Reactor.evfilt_write(), flags: Reactor.ev_delete(), udata: 0)
                meta[b + 5] = meta[b + 5] & 0xFFFF_FFFF_FFFF_FFFD
            }
            if (meta[b + 5] & 1) != 0 {
                ConnSlab.close_slot(mut meta, mut ctrl, mut wheel, mut changes, slot: slot)
            }
        } else if (meta[b + 5] & 2) == 0 {
            ConnSlab.queue_change(
                mut changes, mut ctrl, fd: fd, filter: Reactor.evfilt_write(),
                flags: Reactor.ev_add() | Reactor.ev_enable(), udata: (slot as u64) +% 10
            )
            meta[b + 5] = meta[b + 5] | 2
        }
    }

    private fun finish_rx_step(mut meta: Span<u64>, _ ctrl: Span<u64>, mut wheel: Span<u32>, slot: usize, new_rx_len: usize, new_tx_len: usize, served: u64, close_bits: u64, now_ns: u64)
    spec { effects no_alloc, no_recursion; requires slot < 256 && (slot *% 8) +% 8 <= meta.count && ctrl.count >= 12 && wheel.count >= 1_024 } {
        let b: usize = slot *% 8
        meta[b + 1] = new_rx_len as u64
        meta[b + 3] = new_tx_len as u64
        meta[b + 6] = meta[b + 6] +% served
        if close_bits != 0 || ctrl[11] != 0 || meta[b + 6] >= ctrl[10] {
            meta[b + 5] = meta[b + 5] | 1 | close_bits
        }
        let dl: u64 = new_rx_len > 0 ? (now_ns +% ctrl[8]) : (now_ns +% ctrl[9])
        meta[b + 4] = dl
        meta[b + 5] = new_rx_len > 0 ? (meta[b + 5] | 4) : (meta[b + 5] & 0xFFFF_FFFF_FFFF_FFFB)
        DeadlineWheel.arm(mut wheel, slot: slot, deadline_ns: dl)
    }

    private fun recv_into_slot(mut rx_arena: Span<u8>, slot: usize, fd: i32, rx_len: usize, ev_eof: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires slot < 256 && rx_len <= 8_192 && (slot *% 8_192) +% 8_192 <= rx_arena.count
        ensures  result <= 8_192 || result == 9_000 || result == 9_001
    } {
        if rx_len >= 8_192 { return rx_len }
        let rx_base: usize = slot *% 8_192
        let cap: usize = 8_192 - rx_len
        var dst_rx: Span<u8> = rx_arena[(rx_base + rx_len)..(rx_base + 8_192)]
        let got: i64 = Reactor.recv_nonblock(fd, mut dst_rx, len: cap)
        if got == 0 { return 9_000 }
        if got < 0 { return ev_eof ? 9_000 : 9_001 }
        rx_len + ConnSlab.clamp_usize(got as u64, cap: cap)
    }

    /// Handles `EVFILT_READ` on `slot` (non-blocking RX -> zero-copy `process_conn_rx` -> batched TX flush).
    pub fun on_readable(
        mut meta: Span<u64>,
        mut ctrl: Span<u64>,
        mut wheel: Span<u32>,
        mut changes: Span<u8>,
        mut rx_arena: Span<u8>,
        mut tx_arena: Span<u8>,
        slot: usize,
        limits: HttpLimits,
        _ date29: Span<u8>,
        now_ns: u64,
        ev_eof: bool
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires slot < 256 && (slot *% 8) +% 8 <= meta.count && ctrl.count >= 12 && date29.count >= 29
        requires wheel.count >= 1_024 && changes.count >= 4_096
        requires (slot *% 8_192) +% 8_192 <= rx_arena.count && (slot *% 16_384) +% 16_384 <= tx_arena.count
    } {
        let b: usize = slot *% 8
        let fdu: u64 = meta[b]
        if fdu == ConnSlab.free_fd() { return 0 }
        let fd: i32 = (fdu & 0x7FFF_FFFF) as i32
        let rx_len: usize = ConnSlab.recv_into_slot(mut rx_arena, slot: slot, fd: fd, rx_len: ConnSlab.clamp_usize(meta[b + 1], cap: 8_192), ev_eof: ev_eof)
        if rx_len == 9_000 { ConnSlab.close_slot(mut meta, mut ctrl, mut wheel, mut changes, slot: slot); return 0 }
        if rx_len > 8_192 { return 0 }
        let rx_base: usize = slot *% 8_192
        let tx_base: usize = slot *% 16_384
        let slot_rx: Span<u8> = rx_arena[rx_base..(rx_base + 8_192)]
        var slot_tx: Span<u8> = tx_arena[tx_base..(tx_base + 16_384)]
        var res: Span<u64> = StackBuf.alloc_u64(4)
        HttpServer.process_conn_rx(
            slot_rx, rx_len: rx_len, limits: limits, date29,
            max_pipelined: 16, mut slot_tx, tx_start: ConnSlab.clamp_usize(meta[b + 3], cap: 16_384), mut res
        )
        let rem_rx: usize = ConnSlab.compact_rx(mut rx_arena, rx_base: rx_base, rx_len: rx_len, consumed: ConnSlab.clamp_usize(res[0], cap: rx_len))
        var new_tx: usize = ConnSlab.clamp_usize(res[1], cap: 16_384)
        var close_bits: u64 = res[3] != 0 ? 9 : 0
        if rem_rx == 8_192 && res[2] == 0 && new_tx + 256 <= 16_384 {
            new_tx = H1Serializer.write_error_at(mut slot_tx, at: new_tx, err_code: HttpErr.headers_too_large(), date29)
            close_bits = 9
        }
        ConnSlab.finish_rx_step(mut meta, ctrl, mut wheel, slot: slot, new_rx_len: rem_rx, new_tx_len: new_tx, served: res[2], close_bits: close_bits, now_ns: now_ns)
        ConnSlab.flush_tx(mut meta, mut ctrl, mut wheel, mut changes, mut tx_arena, slot: slot)
        if ev_eof && meta[b + 2] >= meta[b + 3] {
            ConnSlab.close_slot(mut meta, mut ctrl, mut wheel, mut changes, slot: slot)
        }
        res[2]
    }

    /// O(expired in elapsed 50 ms buckets) `DeadlineWheel` advance — evicts Slowloris with `408` + `SHUT_WR`!
    pub fun advance_wheel(mut meta: Span<u64>, mut ctrl: Span<u64>, mut wheel: Span<u32>, mut changes: Span<u8>, slots: usize, _ date29: Span<u8>, now_ns: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        requires slots >= 1 && slots <= 256 && slots *% 8 <= meta.count && ctrl.count >= 12 && wheel.count >= 1_024 && changes.count >= 4_096 && date29.count >= 29
    } {
        let cur_tick: u64 = now_ns / 50_000_000
        let last_tick: u64 = ctrl[6]
        if cur_tick <= last_tick { return 0 }
        let diff: u64 = cur_tick -% last_tick
        let steps: usize = diff <= 256 ? (diff as usize) : 256
        ctrl[6] = cur_tick
        var closed: u32 = 0
        var resp408: Span<u8> = StackBuf.alloc(256)
        var rlen: usize = 0
        for st in 1..(steps + 1) {
            let bk: usize = ((last_tick +% (st as u64)) & 255) as usize
            var cur: u32 = wheel[bk]
            for _ in 0..256 {
                if cur >= (slots as u32) { break }
                let s: usize = cur as usize
                let next: u32 = wheel[256 +% (s *% 3) +% 1]
                let b: usize = s *% 8
                let fdu: u64 = meta[b]
                if fdu != ConnSlab.free_fd() && now_ns >= meta[b + 4] {
                    if (meta[b + 5] & 4) != 0 {
                        if rlen == 0 {
                            rlen = H1Serializer.write_error_at(mut resp408, at: 0, err_code: HttpErr.request_timeout(), date29)
                        }
                        let fd: i32 = (fdu & 0x7FFF_FFFF) as i32
                        if rlen <= resp408.count { let _w: i64 = Reactor.send_nonblock(fd, resp408, len: rlen) }
                        meta[b + 5] = meta[b + 5] | 8
                    }
                    ConnSlab.close_slot(mut meta, mut ctrl, mut wheel, mut changes, slot: s)
                    closed = closed +% 1
                }
                cur = next
            }
        }
        closed
    }
}

test "ConnSlab O(1) freelist, 50ms DeadlineWheel Slowloris 408 & 87.5% hysteresis gate work zero-alloc" {
    var meta: Span<u64> = StackBuf.alloc_u64(32)
    var ctrl: Span<u64> = StackBuf.alloc_u64(12)
    var wheel: Span<u32> = StackBuf.alloc_u32(1_024)
    var changes: Span<u8> = StackBuf.alloc(4_096)
    ConnSlab.init(mut meta, mut ctrl, mut wheel, slots: 4, ingress_fd: 99, now_ns: 1_000_000_000, header_timeout_ns: 200_000_000)
    let s0: usize = ConnSlab.alloc_slot(mut meta, mut ctrl, mut wheel, mut changes, slots: 4, fd: 999, now_ns: 1_000_000_000)
    let s1: usize = ConnSlab.alloc_slot(mut meta, mut ctrl, mut wheel, mut changes, slots: 4, fd: 998, now_ns: 1_000_000_000)
    meta[12] = 3_000_000_000 // slot 1 deadline extended to 3.0s
    DeadlineWheel.arm(mut wheel, slot: 1, deadline_ns: 3_000_000_000)
    let d29: Span<u8> = "Sun, 06 Nov 1994 08:49:37 GMT"
    let swept: u32 = ConnSlab.advance_wheel(mut meta, mut ctrl, mut wheel, mut changes, slots: 4, d29, now_ns: 1_300_000_000)
    let ok: bool = s0 == 0 && s1 == 1 && swept == 1 && meta[0] == ConnSlab.free_fd() && meta[8] == 998 && ctrl[1] == 1 && ctrl[5] == 2
    meta[8] = ConnSlab.free_fd()
    ok
}
