const std = @import("std");
const builtin = @import("builtin");

const LOG_BYTES: usize = 33_554_432;
const JSON_BYTES: usize = 16_777_216;
const TS_COUNT: usize = 262_144;
const QUERY_COUNT: usize = 2_000_000;

const Timespec = extern struct {
    tv_sec: isize,
    tv_nsec: isize,
};

extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;

inline fn nowNs() u64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    const clk_id: c_int = if (builtin.os.tag == .macos) 8 else 1;
    _ = clock_gettime(clk_id, &ts);
    return @as(u64, @intCast(ts.tv_sec)) *% 1_000_000_000 +% @as(u64, @intCast(ts.tv_nsec));
}

inline fn splitmix64(state: *u64) u64 {
    state.* +%= 0x9E37_79B9_7F4A_7C15;
    var z = state.*;
    z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9;
    z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB;
    return z ^ (z >> 31);
}

noinline fn scanLogs(buf: []const u8, salt: u64) u64 {
    const n = buf.len;
    var lines: u64 = 0;
    var err5xx: u64 = 0;
    var acc: u64 = salt;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const b = buf[i];
        if (b == 10) {
            lines +%= 1;
            acc +%= @as(u64, i);
        } else if (b == 53 and i > 0 and i + 2 < n and buf[i - 1] == 32) {
            const d1 = buf[i + 1];
            const d2 = buf[i + 2];
            if (d1 >= 48 and d1 <= 57 and d2 >= 48 and d2 <= 57) {
                err5xx +%= 1;
                acc ^= @as(u64, i);
            }
        }
    }
    return (lines << 32) ^ (err5xx << 16) ^ (acc & 0xFFFF_FFFF);
}

noinline fn scanJson(buf: []const u8, salt: u64) u64 {
    var in_str = false;
    var esc = false;
    var structural: u64 = 0;
    var strings: u64 = 0;
    var pos_hash: u64 = salt;
    for (buf, 0..) |b, i| {
        if (in_str) {
            if (esc) {
                esc = false;
            } else if (b == 92) {
                esc = true;
            } else if (b == 34) {
                in_str = false;
                strings +%= 1;
            }
        } else if (b == 34) {
            in_str = true;
        } else if (b == 123 or b == 125 or b == 91 or b == 93 or b == 58 or b == 44) {
            structural +%= 1;
            pos_hash = (pos_hash *% 31) +% @as(u64, i) +% @as(u64, b);
        }
    }
    return (structural << 32) ^ (strings << 16) ^ (pos_hash & 0xFFFF_FFFF);
}

noinline fn fnv1a64(buf: []const u8, salt: u64) u64 {
    var h: u64 = 0xCBF2_9CE4_8422_2325 ^ salt;
    for (buf) |b| {
        h = (h ^ @as(u64, b)) *% 0x0000_0100_0000_01B3;
    }
    return h;
}

noinline fn queryTimestamps(ts: []const u64, queries: []const u64, salt: u64) u64 {
    const n = ts.len;
    var acc: u64 = salt;
    for (queries) |target| {
        var lo: usize = 0;
        var hi: usize = n;
        while (lo < hi) {
            const mid = lo + ((hi - lo) >> 1);
            if (ts[mid] < target) {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        const idx = if (lo < n) lo else n - 1;
        acc = (acc *% 1_315_423_911) ^ (ts[idx] -% target);
    }
    return acc;
}

fn median7(samples: *[7]u64) u64 {
    std.mem.sort(u64, samples[0..], {}, std.sort.asc(u64));
    return samples[3];
}

pub fn main() !void {
    const alloc = std.heap.page_allocator;
    const log_buf = try alloc.alloc(u8, LOG_BYTES);
    defer alloc.free(log_buf);
    const json_buf = try alloc.alloc(u8, JSON_BYTES);
    defer alloc.free(json_buf);
    const ts = try alloc.alloc(u64, TS_COUNT);
    defer alloc.free(ts);
    const queries = try alloc.alloc(u64, QUERY_COUNT);
    defer alloc.free(queries);

    const log_tmpl = "GET /api/v1/items/000000000000 HTTP/1.1 200 0000000000000001420\n";
    for (0..(LOG_BYTES >> 6)) |r| {
        const base = r << 6;
        @memcpy(log_buf[base .. base + 64], log_tmpl);
        if (r % 17 == 0) {
            log_buf[base + 40] = '5';
            log_buf[base + 41] = '0';
            log_buf[base + 42] = '3';
        }
        log_buf[base + 29] = @as(u8, '0') + @as(u8, @truncate(r & 7));
    }

    const json_tmpl = "{\"id\":100001,\"ok\":true,\"msg\":\"hi \\\"ok\\\"!\",\"n\":[1,2,3,4,5,6,7]},\n";
    for (0..(JSON_BYTES >> 6)) |r| {
        const base = r << 6;
        @memcpy(json_buf[base .. base + 64], json_tmpl);
        json_buf[base + 11] = @as(u8, '0') + @as(u8, @truncate(r & 7));
    }

    var st: u64 = 0x1234_5678_9ABC_DEF0;
    ts[0] = 1_700_000_000_000;
    for (1..TS_COUNT) |i| {
        ts[i] = ts[i - 1] + 10 + (splitmix64(&st) & 127);
    }
    const min_t = ts[0];
    const span = (ts[TS_COUNT - 1] - min_t) + 1;
    for (queries) |*q| {
        q.* = min_t + (splitmix64(&st) % span);
    }

    var s: [7]u64 = undefined;
    var chk: u64 = 0;

    chk = scanLogs(log_buf, 99);
    for (&s, 0..) |*slot, r| {
        const t0 = nowNs();
        chk ^= scanLogs(log_buf, @as(u64, r));
        slot.* = nowNs() -% t0;
    }
    std.debug.print("LOG_NS={d} LOG_CHK={d}\n", .{ median7(&s), chk });

    chk = scanJson(json_buf, 99);
    for (&s, 0..) |*slot, r| {
        const t0 = nowNs();
        chk ^= scanJson(json_buf, @as(u64, r));
        slot.* = nowNs() -% t0;
    }
    std.debug.print("JSON_NS={d} JSON_CHK={d}\n", .{ median7(&s), chk });

    chk = fnv1a64(log_buf, 99);
    for (&s, 0..) |*slot, r| {
        const t0 = nowNs();
        chk ^= fnv1a64(log_buf, @as(u64, r));
        slot.* = nowNs() -% t0;
    }
    std.debug.print("HASH_NS={d} HASH_CHK={d}\n", .{ median7(&s), chk });

    chk = queryTimestamps(ts, queries, 99);
    for (&s, 0..) |*slot, r| {
        const t0 = nowNs();
        chk ^= queryTimestamps(ts, queries, @as(u64, r));
        slot.* = nowNs() -% t0;
    }
    std.debug.print("TS_NS={d} TS_CHK={d}\n", .{ median7(&s), chk });
}
