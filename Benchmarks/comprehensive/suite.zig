const std = @import("std");
const builtin = @import("builtin");

const Timespec = extern struct { tv_sec: isize, tv_nsec: isize };
extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
extern "c" fn printf(fmt: [*:0]const u8, ...) c_int;

const LOG_BYTES: usize = 33_554_432;
const JSON_BYTES: usize = 16_777_216;
const TS_COUNT: usize = 262_144;
const QUERY_COUNT: usize = 2_000_000;
const PROTO_COUNT: usize = 500_000;
const SORT_COUNT: usize = 500_000;
const MAT_N: usize = 160;
const MAT_REPS: usize = 8;
const CHACHA_BYTES: usize = 16_777_216;

fn nowNs() u64 {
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
    for (0..n) |i| {
        const b = buf[i];
        if (b == 10) {
            lines +%= 1; acc +%= i;
        } else if (b == 53 and i > 0 and i + 2 < n and buf[i - 1] == 32) {
            const d1 = buf[i + 1]; const d2 = buf[i + 2];
            if (d1 >= 48 and d1 <= 57 and d2 >= 48 and d2 <= 57) {
                err5xx +%= 1; acc ^= i;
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
            if (esc) { esc = false; }
            else if (b == 92) { esc = true; }
            else if (b == 34) { in_str = false; strings +%= 1; }
        } else if (b == 34) {
            in_str = true;
        } else if (b == 123 or b == 125 or b == 91 or b == 93 or b == 58 or b == 44) {
            structural +%= 1;
            pos_hash = (pos_hash *% 31) +% i +% b;
        }
    }
    return (structural << 32) ^ (strings << 16) ^ (pos_hash & 0xFFFF_FFFF);
}

noinline fn fnv1a64(buf: []const u8, salt: u64) u64 {
    var h: u64 = 0xCBF2_9CE4_8422_2325 ^ salt;
    for (buf) |b| h = (h ^ b) *% 0x0000_0100_0000_01B3;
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
            if (ts[mid] < target) lo = mid + 1 else hi = mid;
        }
        acc = (acc *% 131) +% lo +% (if (lo < n) ts[lo] else 0);
    }
    return acc;
}

inline fn putVarint(buf: []u8, pos0: usize, v0: u64) usize {
    var p = pos0;
    var v = v0;
    for (0..10) |_| {
        if (v < 0x80) {
            if (p < buf.len) { buf[p] = @intCast(v); p += 1; }
            break;
        }
        if (p < buf.len) { buf[p] = @intCast((v & 0x7F) | 0x80); p += 1; }
        v >>= 7;
    }
    return p;
}

inline fn readVarint(buf: []const u8, pos0: usize, end: usize, out_val: *u64) usize {
    var p = pos0;
    var v: u64 = 0;
    var sh: u6 = 0;
    for (0..10) |_| {
        if (p >= end) break;
        const b = buf[p]; p += 1;
        v |= @as(u64, b & 0x7F) << sh;
        if ((b & 0x80) == 0) break;
        sh +%= 7;
    }
    out_val.* = v;
    return p;
}

noinline fn benchProtoWire(wire: []u8, count: usize) u64 {
    var p: usize = 0;
    var seed: u64 = 0x517C_C1B7_2722_0A95;
    for (0..count) |_| {
        const id = splitmix64(&seed) & 0x0FFF_FFFF;
        const delta: i64 = @as(i64, @intCast(splitmix64(&seed) & 0xFFFF_FFFF)) - 0x7FFF_FFFF;
        const ts = splitmix64(&seed);
        const zz: u64 = (@as(u64, @bitCast(delta)) << 1) ^ @as(u64, @bitCast(delta >> 63));
        if (p < wire.len) { wire[p] = 0x08; p += 1; }
        p = putVarint(wire, p, id);
        if (p < wire.len) { wire[p] = 0x10; p += 1; }
        p = putVarint(wire, p, zz);
        if (p + 9 <= wire.len) {
            wire[p] = 0x19; p += 1;
            std.mem.writeInt(u64, wire[p..][0..8], ts, .little);
            p += 8;
        }
    }
    var r: usize = 0;
    var acc: u64 = p;
    var val: u64 = 0;
    while (r < p) {
        const tag = wire[r]; r += 1;
        if (tag == 0x08) { r = readVarint(wire, r, p, &val); acc = (acc *% 131) +% val; }
        else if (tag == 0x10) { r = readVarint(wire, r, p, &val); acc ^= (val >> 1) ^ (0 -% (val & 1)); }
        else if (tag == 0x19 and r + 8 <= p) {
            acc +%= std.mem.readInt(u64, wire[r..][0..8], .little);
            r += 8;
        } else break;
    }
    return acc;
}

fn radixPass(src: []const u64, dst: []u64, shift: u6, counts: *[256]u32) void {
    @memset(counts, 0);
    for (src) |v| counts[@intCast((v >> shift) & 0xFF)] += 1;
    var sum: u32 = 0;
    for (0..256) |b| { const cnt = counts[b]; counts[b] = sum; sum += cnt; }
    for (src) |v| {
        const b: usize = @intCast((v >> shift) & 0xFF);
        const idx = counts[b];
        counts[b] = idx + 1;
        dst[idx] = v;
    }
}

noinline fn benchRadixSort(a: []u64, b: []u64) u64 {
    var counts: [256]u32 = undefined;
    for (0..4) |pass| {
        const sh0: u6 = @intCast(pass * 16);
        radixPass(a, b, sh0, &counts);
        radixPass(b, a, sh0 + 8, &counts);
    }
    var acc: u64 = 0;
    var ok: u64 = 1;
    for (a, 0..) |v, i| {
        if (i > 0 and a[i - 1] > v) ok = 0;
        acc = (acc *% 31) ^ v;
    }
    return acc ^ ok;
}

noinline fn benchMatmul(a: []const f64, b: []const f64, mat_c: []f64, n: usize, reps: usize) u64 {
    var acc: u64 = 0;
    for (0..reps) |rep| {
        @memset(mat_c, 0.0);
        for (0..n) |i| {
            const row = i * n;
            for (0..n) |k| {
                const aik = a[row + k];
                const boff = k * n;
                for (0..n) |j| mat_c[row + j] += aik * b[boff + j];
            }
        }
        var sum: u64 = 0;
        for (mat_c) |v| sum +%= @intFromFloat(v);
        acc = (acc *% 131) +% sum +% rep;
    }
    return acc;
}

inline fn qr(s: *[16]u32, a: usize, b: usize, cc: usize, d: usize) void {
    s[a] +%= s[b]; s[d] = std.math.rotl(u32, s[d] ^ s[a], 16);
    s[cc] +%= s[d]; s[b] = std.math.rotl(u32, s[b] ^ s[cc], 12);
    s[a] +%= s[b]; s[d] = std.math.rotl(u32, s[d] ^ s[a], 8);
    s[cc] +%= s[d]; s[b] = std.math.rotl(u32, s[b] ^ s[cc], 7);
}

noinline fn benchChacha20(buf: []u8) u64 {
    var init_st = [16]u32{ 0x6170_7865, 0x3320_646E, 0x7962_2D32, 0x6B20_6574, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0x0900_0000, 0x4A00_0000, 0 };
    for (0..8) |i| init_st[4 + i] = 0x0302_0100 +% @as(u32, @intCast(i)) *% 0x0404_0404;
    const blocks = buf.len / 64;
    for (0..blocks) |blk| {
        var st = init_st;
        st[12] = @intCast(blk + 1);
        for (0..10) |_| {
            qr(&st, 0, 4, 8, 12); qr(&st, 1, 5, 9, 13); qr(&st, 2, 6, 10, 14); qr(&st, 3, 7, 11, 15);
            qr(&st, 0, 5, 10, 15); qr(&st, 1, 6, 11, 12); qr(&st, 2, 7, 8, 13); qr(&st, 3, 4, 9, 14);
        }
        const base = blk * 64;
        for (0..16) |w| {
            const ks = st[w] +% (if (w == 12) @as(u32, @intCast(blk + 1)) else init_st[w]);
            const off = base + w * 4;
            const v = std.mem.readInt(u32, buf[off..][0..4], .little) ^ ks;
            std.mem.writeInt(u32, buf[off..][0..4], v, .little);
        }
    }
    var h: u64 = 0xCBF2_9CE4_8422_2325;
    var i: usize = 0;
    while (i < buf.len) : (i += 64) h = (h ^ buf[i]) *% 0x0000_0100_0000_01B3;
    return h;
}

pub fn main() !void {
    const alloc = std.heap.c_allocator;
    const log_buf = try alloc.alloc(u8, LOG_BYTES); defer alloc.free(log_buf);
    const ok = "2026-04-12T10:15:30Z GET /api/v1/orders/98412 200 1421\n";
    const err = "2026-04-12T10:15:31Z POST /api/v1/checkout 503 88420\n";
    var pos: usize = 0;
    var row: u64 = 0;
    while (pos < LOG_BYTES) : (row += 1) {
        const line: []const u8 = if ((row & 7) == 5) err else ok;
        const take = @min(LOG_BYTES - pos, line.len);
        @memcpy(log_buf[pos .. pos + take], line[0..take]);
        pos += take;
    }
    const json_buf = try alloc.alloc(u8, JSON_BYTES); defer alloc.free(json_buf);
    const rec = "{\"id\":48219,\"service\":\"edge-gw\",\"msg\":\"ok \\\"quoted\\\" path\",\"lat_us\":312,\"tags\":[\"prod\",\"eu\"]},";
    pos = 0;
    while (pos < JSON_BYTES) {
        const take = @min(JSON_BYTES - pos, rec.len);
        @memcpy(json_buf[pos .. pos + take], rec[0..take]);
        pos += take;
    }
    const ts = try alloc.alloc(u64, TS_COUNT); defer alloc.free(ts);
    var seed: u64 = 0x243F_6A88_85A3_08D3;
    var cur: u64 = 1_700_000_000;
    for (ts) |*v| { cur +%= (splitmix64(&seed) & 255) + 1; v.* = cur; }
    const span_ts = cur - 1_700_000_000 + 64;
    const queries = try alloc.alloc(u64, QUERY_COUNT); defer alloc.free(queries);
    for (queries) |*q| q.* = 1_700_000_000 + (splitmix64(&seed) % span_ts);
    const wire = try alloc.alloc(u8, 16_777_216); defer alloc.free(wire);
    const sort_a = try alloc.alloc(u64, SORT_COUNT); defer alloc.free(sort_a);
    const sort_b = try alloc.alloc(u64, SORT_COUNT); defer alloc.free(sort_b);
    for (sort_a) |*v| v.* = splitmix64(&seed);
    const mat_a = try alloc.alloc(f64, MAT_N * MAT_N); defer alloc.free(mat_a);
    const mat_b = try alloc.alloc(f64, MAT_N * MAT_N); defer alloc.free(mat_b);
    const mat_c = try alloc.alloc(f64, MAT_N * MAT_N); defer alloc.free(mat_c);
    for (0..MAT_N) |i| for (0..MAT_N) |j| {
        mat_a[i * MAT_N + j] = @floatFromInt((i * 7 + j * 13) & 7);
        mat_b[i * MAT_N + j] = @floatFromInt((i * 11 + j * 5 + 3) & 7);
    };
    const cc_buf = try alloc.alloc(u8, CHACHA_BYTES); defer alloc.free(cc_buf);
    for (0..CHACHA_BYTES) |i| cc_buf[i] = @intCast((i * 37 + 11) & 0xFF);

    var total: u64 = 0;
    var t0 = nowNs(); var chk = scanLogs(log_buf, 0); var dt = nowNs() - t0; total += dt;
    _ = printf("WORKLOAD=LOG NS=%llu CHK=%llu\n", dt, chk);
    t0 = nowNs(); chk = scanJson(json_buf, 0); dt = nowNs() - t0; total += dt;
    _ = printf("WORKLOAD=JSON NS=%llu CHK=%llu\n", dt, chk);
    t0 = nowNs(); chk = fnv1a64(log_buf, 0); dt = nowNs() - t0; total += dt;
    _ = printf("WORKLOAD=HASH NS=%llu CHK=%llu\n", dt, chk);
    t0 = nowNs(); chk = queryTimestamps(ts, queries, 0); dt = nowNs() - t0; total += dt;
    _ = printf("WORKLOAD=BSEARCH NS=%llu CHK=%llu\n", dt, chk);
    t0 = nowNs(); chk = benchProtoWire(wire, PROTO_COUNT); dt = nowNs() - t0; total += dt;
    _ = printf("WORKLOAD=PROTO NS=%llu CHK=%llu\n", dt, chk);
    t0 = nowNs(); chk = benchRadixSort(sort_a, sort_b); dt = nowNs() - t0; total += dt;
    _ = printf("WORKLOAD=SORT NS=%llu CHK=%llu\n", dt, chk);
    t0 = nowNs(); chk = benchMatmul(mat_a, mat_b, mat_c, MAT_N, MAT_REPS); dt = nowNs() - t0; total += dt;
    _ = printf("WORKLOAD=MATMUL NS=%llu CHK=%llu\n", dt, chk);
    t0 = nowNs(); chk = benchChacha20(cc_buf); dt = nowNs() - t0; total += dt;
    _ = printf("WORKLOAD=CHACHA NS=%llu CHK=%llu\n", dt, chk);
    _ = printf("TOTAL_NS=%llu\n", total);
}
