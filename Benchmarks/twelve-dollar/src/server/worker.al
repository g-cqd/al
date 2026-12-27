// style:disable:file parameter_count,naming_convention -- C-ABI worker entrypoint `al_twelve_run_worker` passing pre-allocated arenas
/// Multi-worker `kqueue` reactor serving the `$12 Server Challenge` API (`proven`).
proven mod src.server.worker

use al.std.http.types
use al.std.net.reactor
use al.std.time.clock
use src.app.sqlite
use src.server.slab

/// One `KqueueReactor` worker (`ConnectionSlab` + `DeadlineWheel`) serving the challenge `Api` on fds from `runner.c`.
pub struct Worker {
    private static fun refreshDate(nowNanoseconds: u64, date29: inout Span<u8>, clocks: inout Span<u64>)
    spec { effects io.clock, no_alloc, no_recursion; requires date29.count >= 29 && clocks.count >= 1 } {
        if clocks[0] == 0 || (nowNanoseconds >= clocks[0] && (nowNanoseconds - clocks[0]) >= 1_000_000_000) {
            let unixSeconds: i64 = Clock.unixSeconds()
            if unixSeconds >= 0 && unixSeconds <= 253_402_300_799 {
                let _n: usize = Clock.formatIMFFixdate(unixSeconds as u64, &date29)
            }
            clocks[0] = nowNanoseconds
        }
    }

    private static fun admit(
        metadata: inout Span<u64>, control: inout Span<u64>, wheel: inout Span<u32>, changes: inout Span<u8>,
        slots: usize, clientFileDescriptor: i32, nowNanoseconds: u64
    )
    spec {
        effects io.net, no_alloc, no_recursion
        requires slots >= 1 && slots <= 16_384 && slots *% 8 <= metadata.count && control.count >= 12
        requires wheel.count >= 49_408 && changes.count >= 4_096
    } {
        if clientFileDescriptor < 0 { return }
        let slot: usize = ConnectionSlab.allocateSlot(&metadata, &control, &wheel, &changes, slots: slots, fileDescriptor: clientFileDescriptor, nowNanoseconds: nowNanoseconds)
        if slot >= slots {
            Reactor.closeFileDescriptor(clientFileDescriptor)
        }
    }

    /// Drains up to 256 atomic 4-byte client fds from the `SOCK_DGRAM` handoff socketpair.
    private static fun acceptHandoff(
        handoffFileDescriptor: i32, slots: usize,
        metadata: inout Span<u64>, control: inout Span<u64>, wheel: inout Span<u32>, changes: inout Span<u8>, nowNanoseconds: u64
    )
    spec {
        effects io.net, no_alloc, no_recursion
        requires slots >= 1 && slots <= 16_384 && slots *% 8 <= metadata.count && control.count >= 12
        requires wheel.count >= 49_408 && changes.count >= 4_096
    } {
        var fdBuffer = Span<u8>(stack: 4)
        for _ in 0..256 {
            if control[4] != 0 || control[11] != 0 { break }
            let got: i64 = Reactor.receiveNonblocking(handoffFileDescriptor, &fdBuffer, length: 4)
            if got != 4 { break }
            let fdBits: u32 = (fdBuffer[0] as u32) | ((fdBuffer[1] as u32) << 8) | ((fdBuffer[2] as u32) << 16) | ((fdBuffer[3] as u32) << 24)
            let clientFileDescriptor = fdBits as i32
            if clientFileDescriptor >= 0 {
                Reactor.tuneTCPFileDescriptor(clientFileDescriptor)
                Worker.admit(&metadata, &control, &wheel, &changes, slots: slots, clientFileDescriptor: clientFileDescriptor, nowNanoseconds: nowNanoseconds)
            }
        }
    }

    /// Accepts up to 256 pending connections directly from this worker's `SO_REUSEPORT` listen socket.
    private static fun acceptDirect(
        listenFileDescriptor: i32, slots: usize,
        metadata: inout Span<u64>, control: inout Span<u64>, wheel: inout Span<u32>, changes: inout Span<u8>, nowNanoseconds: u64
    )
    spec {
        effects io.net, no_alloc, no_recursion
        requires slots >= 1 && slots <= 16_384 && slots *% 8 <= metadata.count && control.count >= 12
        requires wheel.count >= 49_408 && changes.count >= 4_096
    } {
        for _ in 0..256 {
            if control[4] != 0 || control[11] != 0 { break }
            let clientFileDescriptor: i32 = Reactor.acceptNonblocking(listenFileDescriptor)
            if clientFileDescriptor < 0 { break }
            Reactor.tuneTCPFileDescriptor(clientFileDescriptor)
            Worker.admit(&metadata, &control, &wheel, &changes, slots: slots, clientFileDescriptor: clientFileDescriptor, nowNanoseconds: nowNanoseconds)
        }
    }

    private static fun checkDrain(listenFileDescriptor: i32, _ drainFlag: Span<u32>, control: inout Span<u64>, changes: inout Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires drainFlag.count >= 1 && control.count >= 12 && changes.count >= 4_096 && listenFileDescriptor >= 0 } {
        if drainFlag[0] != 0 && control[11] == 0 {
            control[11] = 1
            let _q: bool = ConnectionSlab.queueChange(&changes, &control, fileDescriptor: listenFileDescriptor, filter: Reactor.eventFilterRead, flags: Reactor.eventDisable, udata: 0)
        }
        control[11] != 0 && control[1] == 0
    }

    private static fun prepareAll(_ db: u64, ctx: inout Span<u64>) -> bool
    spec { effects io.clock, no_alloc, no_recursion; requires ctx.count >= 9 } {
        ctx[0] = db
        ctx[1] = Sqlite.prepare(db, b"SELECT CAST('{\"posts\":[' || ifnull(group_concat(j, ','), '') || ']}' AS BLOB) FROM (SELECT json_object('id',p.id,'body',p.body,'created_at',p.created_at,'author',u.username,'like_count',(SELECT count(*) FROM likes l WHERE l.post_id = p.id)) AS j FROM posts p JOIN users u ON u.id = p.user_id ORDER BY p.created_at DESC, p.id DESC LIMIT 20)\0")
        ctx[2] = Sqlite.prepare(db, b"SELECT CAST('{\"post\":' || json_object('id',p.id,'body',p.body,'created_at',p.created_at,'author',u.username,'like_count',(SELECT count(*) FROM likes l WHERE l.post_id = p.id)) || '}' AS BLOB) FROM posts p JOIN users u ON u.id = p.user_id WHERE p.id = ?1\0")
        ctx[3] = Sqlite.prepare(db, b"INSERT INTO posts (user_id, body) VALUES (?1, ?2) RETURNING id, created_at\0")
        ctx[4] = Sqlite.prepare(db, b"SELECT 1 FROM posts WHERE id = ?1\0")
        ctx[5] = Sqlite.prepare(db, b"INSERT INTO likes (user_id, post_id) SELECT ?1, ?2 WHERE EXISTS (SELECT 1 FROM posts WHERE id = ?2) ON CONFLICT (user_id, post_id) DO NOTHING\0")
        ctx[6] = Sqlite.prepare(db, b"SELECT 1\0")
        ctx[7] = Clock.unixSeconds() as u64
        ctx[1] != 0 && ctx[2] != 0 && ctx[3] != 0 && ctx[4] != 0 && ctx[5] != 0 && ctx[6] != 0
    }

    private static fun handleEvent(
        _ events: Span<u8>,
        index: usize,
        metadata: inout Span<u64>,
        control: inout Span<u64>,
        wheel: inout Span<u32>,
        changes: inout Span<u8>,
        receiveArena: inout Span<u8>,
        transmitArena: inout Span<u8>,
        limits: HTTPLimits,
        _ date29: Span<u8>,
        nowNanoseconds: u64,
        _ appCtx: Span<u64>,
        _ secret: Span<u8>,
        work: inout Span<u8>
    )
    spec {
        effects io.net, io.clock, no_alloc, no_recursion
        requires control.count >= 12 && wheel.count >= 49_408 && changes.count >= 4_096 && date29.count >= 29
        requires appCtx.count >= 9 && work.count >= 38_144
    } {
        let slots = (control[2] <= 16_384 ? control[2] : 16_384) as usize
        if slots == 0 || (slots *% 8) > metadata.count { return }
        let handoffFileDescriptor = (control[7] & 0x7FFF_FFFF) as i32
        let udata: u64 = Reactor.eventUserData(events, index: index)
        if udata == 2 {
            if appCtx[8] != 0 {
                Worker.acceptDirect(listenFileDescriptor: handoffFileDescriptor, slots: slots, &metadata, &control, &wheel, &changes, nowNanoseconds: nowNanoseconds)
            } else {
                Worker.acceptHandoff(handoffFileDescriptor: handoffFileDescriptor, slots: slots, &metadata, &control, &wheel, &changes, nowNanoseconds: nowNanoseconds)
            }
            return
        }
        if udata < 10 { return }
        let slot = (udata - 10) as usize
        if slot >= slots || (slot *% 8_192) +% 8_192 > receiveArena.count || (slot *% 16_384) +% 16_384 > transmitArena.count {
            return
        }
        if Reactor.eventFilter(events, index: index) == Reactor.eventFilterWrite {
            ConnectionSlab.flushTransmit(&metadata, &control, &wheel, &changes, &transmitArena, slot: slot)
            return
        }
        let isEOF: bool = (Reactor.eventFlags(events, index: index) & Reactor.eventEOF) != 0
        let _served: u64 = ConnectionSlab.onReadable(
            &metadata, &control, &wheel, &changes, &receiveArena, &transmitArena,
            slot: slot, limits: limits, date29, nowNanoseconds: nowNanoseconds, eventEOF: isEOF,
            appCtx, secret, &work
        )
    }

    private static fun dispatchReadyEvents(
        n: i32,
        _ events: Span<u8>,
        metadata: inout Span<u64>,
        control: inout Span<u64>,
        wheel: inout Span<u32>,
        changes: inout Span<u8>,
        receiveArena: inout Span<u8>,
        transmitArena: inout Span<u8>,
        _ date29: Span<u8>,
        nowNanoseconds: u64,
        _ ctx: Span<u64>,
        _ secret: Span<u8>,
        work: inout Span<u8>
    )
    spec {
        effects io.net, io.clock, no_alloc, no_recursion
        requires control.count >= 12 && wheel.count >= 49_408 && changes.count >= 4_096 && date29.count >= 29
        requires ctx.count >= 9 && work.count >= 38_144
    } {
        if n <= 0 { return }
        let limits = HTTPLimits.defaults
        let count: usize = (n as usize) <= 256 ? (n as usize) : 256
        for i in 0..count {
            Worker.handleEvent(
                events, index: i, &metadata, &control, &wheel, &changes, &receiveArena, &transmitArena,
                limits: limits, date29, nowNanoseconds: nowNanoseconds, ctx, secret, &work
            )
        }
    }

    /// Runs the worker until `drainFlag[0] != 0` and all connections are closed. Returns `1` if started, `0` on setup failure.
    pub static fun run(
        handoffFileDescriptor: i32,
        headerTimeoutMilliseconds: u32,
        slots: usize,
        _ drainFlag: Span<u32>,
        receiveArena: inout Span<u8>,
        transmitArena: inout Span<u8>,
        _ dbPath: Span<u8>,
        _ secret: Span<u8>
    ) throws(ReactorError) -> u64
    spec { effects io.net, io.clock } {
        if handoffFileDescriptor < 0 || slots == 0 || slots > 16_384 || drainFlag.count < 1 {
            return 0
        }
        var ctx = Span<u64>(stack: 9)
        let db: u64 = Sqlite.open(dbPath, exclusive: headerTimeoutMilliseconds == 10_001)
        if db == 0 || !Worker.prepareAll(db, &ctx) { return 0 }
        ctx[8] = headerTimeoutMilliseconds >= 10_001 ? 1 : 0

        let reactor: KqueueReactor = try KqueueReactor()
        var work = Span<u8>.allocate(count: 40_960)
        defer { work.deallocate() }
        var metadata = Span<u64>.allocate(count: 131_072)
        defer { metadata.deallocate() }
        var wheel = Span<u32>.allocate(count: 49_408)
        defer { wheel.deallocate() }
        var events = Span<u8>(stack: 8_192)
        var changes = Span<u8>(stack: 4_096)
        var control = Span<u64>(stack: 12)
        var date29 = Span<u8>(stack: 32)
        var clocks = Span<u64>(stack: 2)
        clocks[0] = 0
        clocks[1] = 0

        let startNanoseconds: u64 = Clock.nowNanoseconds()
        let headerNanoseconds: u64 = (headerTimeoutMilliseconds == 0 ? 10_000 : (headerTimeoutMilliseconds as u64)) * 1_000_000
        ConnectionSlab.initialize(&metadata, &control, &wheel, slots: slots, ingressFileDescriptor: handoffFileDescriptor, nowNanoseconds: startNanoseconds, headerTimeoutNanoseconds: headerNanoseconds)
        Worker.refreshDate(nowNanoseconds: startNanoseconds, &date29, &clocks)
        let _q: bool = ConnectionSlab.queueChange(&changes, &control, fileDescriptor: handoffFileDescriptor, filter: Reactor.eventFilterRead, flags: Reactor.eventAdd | Reactor.eventEnable, udata: 2)

        while !Worker.checkDrain(listenFileDescriptor: handoffFileDescriptor, drainFlag, &control, &changes) limit 100_000_000_000 {
            let changeCount: i32 = control[5] <= 128 ? (control[5] as i32) : 128
            control[5] = 0
            var ready: i32 = 0
            do { ready = try reactor.pollBatch(changes, changeCount: changeCount, &events, maximumEvents: 256, timeoutMilliseconds: 50) } catch _ { ready = 0 }
            let nowNanoseconds: u64 = Clock.nowNanoseconds()
            Worker.refreshDate(nowNanoseconds: nowNanoseconds, &date29, &clocks)
            let _swept: u32 = ConnectionSlab.advanceWheel(&metadata, &control, &wheel, &changes, slots: slots, date29, nowNanoseconds: nowNanoseconds)
            Worker.dispatchReadyEvents(
                n: ready, events, &metadata, &control, &wheel, &changes, &receiveArena, &transmitArena,
                date29, nowNanoseconds: nowNanoseconds, ctx, secret, &work
            )
        }
        reactor.release()
        1
    }
}

/// C-ABI entry point: caller-allocated slab arenas, shared `drainFlag`, NUL-terminated `dbPath`, JWT `secret` bytes.
/// Uses flat `(ptr, len)` C-ABI parameters so `runner.c` and `runner_linux.c` match AAPCS64 & System V AMD64 identically.
pub fun al_twelve_run_worker(
    handoffFileDescriptor: i32,
    headerTimeoutMilliseconds: u32,
    slots: usize,
    _ drainPtr: *u32,
    drainLen: usize,
    _ rxPtr: *u8,
    rxLen: usize,
    _ txPtr: *u8,
    txLen: usize,
    _ dbPtr: *u8,
    dbLen: usize,
    _ secretPtr: *u8,
    secretLen: usize
) -> u64
spec { effects io.net, io.clock, unsafe } {
    let drainFlag: Span<u32> = unsafe { Span(drainPtr, count: drainLen) }
    var receiveArena: Span<u8> = unsafe { Span(rxPtr, count: rxLen) }
    var transmitArena: Span<u8> = unsafe { Span(txPtr, count: txLen) }
    let dbPath: Span<u8> = unsafe { Span(dbPtr, count: dbLen) }
    let secret: Span<u8> = unsafe { Span(secretPtr, count: secretLen) }
    var result: u64 = 0
    do {
        result = try Worker.run(
            handoffFileDescriptor: handoffFileDescriptor, headerTimeoutMilliseconds: headerTimeoutMilliseconds, slots: slots,
            drainFlag, &receiveArena, &transmitArena, dbPath, secret
        )
    } catch _ {
        result = 0
    }
    result
}

test "Worker.run rejects invalid fd/slot args cleanly with zero leaks" {
    var drain = Span<u32>(stack: 1)
    var rx = Span<u8>(stack: 8)
    var tx = Span<u8>(stack: 8)
    let db: Span<u8> = b"/nonexistent/feed.db\0"
    let sec: Span<u8> = b"secret"
    let rc: u64 = al_twelve_run_worker(
        handoffFileDescriptor: -1, headerTimeoutMilliseconds: 10_001, slots: 0,
        drain.rawPtr, drainLen: 1, rx.rawPtr, rxLen: 8, tx.rawPtr, txLen: 8,
        db.rawPtr, dbLen: db.count, sec.rawPtr, secretLen: sec.count
    )
    expect(rc == 0)
}
