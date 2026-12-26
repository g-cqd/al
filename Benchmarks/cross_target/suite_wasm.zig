// Cross-target Zig reference 7-workload benchmark suite (shared WASM32 SIMD128 & x86_64).
// Bit-for-bit identical deterministic checksums with `suite_wasm.al` and `suite_x64.al`.
const std = @import("std");
const builtin = @import("builtin");

fn fillJson4k(buf: *[4096]u8) void {
    const row = "{\"id\":1029384,\"name\":\"svc-alpha\",\"ok\":true,\"val\":3.14,\"tags\":[\"a\",\"b\"]},";
    buf[0] = '[';
    var p: usize = 1;
    var k: usize = 0;
    while (k < 64) : (k += 1) {
        if (p + row.len + 2 > 4096) break;
        @memcpy(buf[p .. p + row.len], row);
        p += row.len;
    }
    buf[p - 1] = ']';
    while (p < 4096) : (p += 1) buf[p] = ' ';
}

fn fillUtf84k(buf: *[4096]u8) void {
    const pat = [16]u8{
        0x61, 0x6C, 0x2D, 0x63, 0x61, 0x66, 0xC3, 0xA9,
        0x2D, 0xE2, 0x82, 0xAC, 0xF0, 0x9F, 0x9A, 0x80,
    };
    var b: usize = 0;
    while (b < 256) : (b += 1) @memcpy(buf[b * 16 .. b * 16 + 16], &pat);
}

fn scanJson4k(buf: *const [4096]u8, salt: u64) u64 {
    var structs: u64 = 0;
    var quotes: u64 = 0;
    var hash: u64 = salt;
    var in_s = false;
    var esc = false;
    for (buf, 0..) |b, p| {
        if (in_s) {
            if (esc) {
                esc = false;
            } else if (b == '\\') {
                esc = true;
            } else if (b == '"') {
                in_s = false;
                quotes +%= 1;
            }
        } else if (b == '"') {
            in_s = true;
        } else if (b == '{' or b == '}' or b == '[' or b == ']' or b == ':' or b == ',') {
            structs +%= 1;
            hash = hash *% 31 +% @as(u64, b) +% @as(u64, p);
        }
    }
    return (structs << 32) ^ (quotes << 16) ^ (hash & 0xFFFF);
}

pub export fn benchJsonSimd(iters: i32) callconv(.c) u64 {
    var buf: [4096]u8 = undefined;
    fillJson4k(&buf);
    var acc: u64 = 0;
    const n: usize = if (iters > 0) @intCast(iters) else 1;
    var i: usize = 0;
    while (i < n) : (i += 1) acc ^= scanJson4k(&buf, @intCast(i));
    return acc;
}

inline fn rotl32(x: u32, comptime r: u5) u32 {
    return std.math.rotl(u32, x, r);
}

fn chacha20Xor(key: *const [32]u8, ctr_in: u32, nonce: *const [12]u8, input: *const [16384]u8, out: *[16384]u8) void {
    var init: [16]u32 = undefined;
    init[0] = 0x61707865;
    init[1] = 0x3320646E;
    init[2] = 0x79622D32;
    init[3] = 0x6B206574;
    for (0..8) |i| init[4 + i] = std.mem.readInt(u32, key[i * 4 ..][0..4], .little);
    init[13] = std.mem.readInt(u32, nonce[0..4], .little);
    init[14] = std.mem.readInt(u32, nonce[4..8], .little);
    init[15] = std.mem.readInt(u32, nonce[8..12], .little);
    var ctr = ctr_in;
    var off: usize = 0;
    while (off < 16384) : (off += 64) {
        var x = init;
        x[12] = ctr;
        init[12] = ctr;
        ctr +%= 1;
        for (0..10) |_| {
            qr(&x, 0, 4, 8, 12);
            qr(&x, 1, 5, 9, 13);
            qr(&x, 2, 6, 10, 14);
            qr(&x, 3, 7, 11, 15);
            qr(&x, 0, 5, 10, 15);
            qr(&x, 1, 6, 11, 12);
            qr(&x, 2, 7, 8, 13);
            qr(&x, 3, 4, 9, 14);
        }
        for (0..16) |i| {
            const ks = x[i] +% init[i];
            const inw = std.mem.readInt(u32, input[off + i * 4 ..][0..4], .little);
            std.mem.writeInt(u32, out[off + i * 4 ..][0..4], inw ^ ks, .little);
        }
    }
}

inline fn qr(x: *[16]u32, comptime a: usize, comptime b: usize, comptime c: usize, comptime d: usize) void {
    x[a] +%= x[b]; x[d] = rotl32(x[d] ^ x[a], 16);
    x[c] +%= x[d]; x[b] = rotl32(x[b] ^ x[c], 12);
    x[a] +%= x[b]; x[d] = rotl32(x[d] ^ x[a], 8);
    x[c] +%= x[d]; x[b] = rotl32(x[b] ^ x[c], 7);
}

pub export fn benchChaCha20(iters: i32) callconv(.c) u64 {
    var key: [32]u8 = undefined;
    var nonce: [12]u8 = undefined;
    var pt: [16384]u8 = undefined;
    var ct: [16384]u8 = undefined;
    for (0..32) |i| key[i] = @intCast(i);
    for (0..12) |i| nonce[i] = @intCast(i + 1);
    for (0..16384) |i| pt[i] = @intCast((i *% 13 +% 7) & 0xFF);
    var acc: u64 = 0;
    const n: usize = if (iters > 0) @intCast(iters) else 1;
    for (0..n) |i| {
        chacha20Xor(&key, @as(u32, @intCast(i)) +% 1, &nonce, &pt, &ct);
        acc +%= @as(u64, ct[0]) +% (@as(u64, ct[8191]) << 8) +% (@as(u64, ct[16383]) << 16);
    }
    return acc;
}

pub export fn benchSha512(iters: i32) callconv(.c) u64 {
    var msg: [16384]u8 = undefined;
    var dig: [64]u8 = undefined;
    for (0..16384) |i| msg[i] = @intCast((i *% 31 +% 5) & 0xFF);
    var acc: u64 = 0;
    const n: usize = if (iters > 0) @intCast(iters) else 1;
    for (0..n) |i| {
        msg[0] = @intCast(i & 0xFF);
        std.crypto.hash.sha2.Sha512.hash(&msg, &dig, .{});
        acc ^= @as(u64, dig[0]) | (@as(u64, dig[1]) << 8) | (@as(u64, dig[2]) << 16) | (@as(u64, dig[63]) << 24);
    }
    return acc;
}

pub export fn benchUtf8(iters: i32) callconv(.c) u64 {
    var buf: [4096]u8 = undefined;
    fillUtf84k(&buf);
    var acc: u64 = 0;
    const n: usize = if (iters > 0) @intCast(iters) else 1;
    for (0..n) |i| {
        buf[0] = @intCast(0x61 + (i & 15));
        acc +%= if (std.unicode.utf8ValidateSlice(&buf)) 1 else 0;
    }
    return acc;
}

pub export fn benchDotF32(iters: i32) callconv(.c) u64 {
    var a: [1024]f32 align(16) = undefined;
    var b: [1024]f32 align(16) = undefined;
    for (0..1024) |i| {
        a[i] = @as(f32, @floatFromInt((i & 15) + 1)) * 0.25;
        b[i] = @as(f32, @floatFromInt(((i *% 3) & 15) + 1)) * 0.125;
    }
    var sum: f32 = 0.0;
    const n: usize = if (iters > 0) @intCast(iters) else 1;
    for (0..n) |i| {
        a[0] = @as(f32, @floatFromInt((i & 7) + 1)) * 0.25;
        var v0: @Vector(4, f32) = @splat(0.0);
        var v1: @Vector(4, f32) = @splat(0.0);
        var j: usize = 0;
        while (j < 1024) : (j += 8) {
            const a0: @Vector(4, f32) = a[j..][0..4].*;
            const b0: @Vector(4, f32) = b[j..][0..4].*;
            const a1: @Vector(4, f32) = a[j + 4 ..][0..4].*;
            const b1: @Vector(4, f32) = b[j + 4 ..][0..4].*;
            v0 += a0 * b0;
            v1 += a1 * b1;
        }
        sum += @reduce(.Add, v0 + v1);
    }
    return @intFromFloat(sum * 16.0 + 0.5);
}

inline fn bsearch4096(arr: *const [4096]u32, target: u32) usize {
    var base: usize = 0;
    var half: usize = 2048;
    for (0..12) |_| {
        const mid = base + half;
        if (arr[mid] <= target) base = mid;
        half >>= 1;
    }
    return base;
}

pub export fn benchBsearch(iters: i32) callconv(.c) u64 {
    var arr: [4096]u32 = undefined;
    for (0..4096) |i| arr[i] = @as(u32, @intCast(i)) *% 3;
    var acc: u64 = 0;
    var x: u32 = 0x12345678;
    const n: usize = if (iters > 0) @intCast(iters) else 1;
    for (0..n) |_| {
        for (0..100000) |_| {
            x ^= x << 13;
            x ^= x >> 17;
            x ^= x << 5;
            acc +%= @as(u64, bsearch4096(&arr, x % 12288));
        }
    }
    return acc;
}

pub export fn benchSumCompute(iters: i32) callconv(.c) u64 {
    var acc: u64 = 0x9E3779B97F4A7C15;
    const n: usize = if (iters > 0) @intCast(iters) else 1;
    for (0..n) |i| {
        var s: u64 = acc ^ @as(u64, @intCast(i));
        for (0..100000) |k| {
            const v: u64 = @intCast(k);
            s = (s +% v *% 0xBF58476D1CE4E5B9) ^ (s >> 27);
            s = s *% 0x94D049BB133111EB;
        }
        acc ^= s;
    }
    return acc;
}

extern "c" fn printf(fmt: [*:0]const u8, ...) c_int;
extern "c" fn clock_gettime(clk_id: c_int, tp: *Timespec) c_int;
const Timespec = extern struct { tv_sec: isize, tv_nsec: isize };

fn nowNs() u64 {
    var ts: Timespec = .{ .tv_sec = 0, .tv_nsec = 0 };
    const clk_mono: c_int = if (comptime builtin.os.tag == .macos) 6 else 1;
    _ = clock_gettime(clk_mono, &ts);
    return @as(u64, @intCast(ts.tv_sec)) *% 1_000_000_000 +% @as(u64, @intCast(ts.tv_nsec));
}

pub fn main() void {
    if (comptime builtin.target.cpu.arch == .wasm32) return;
    const benches = .{
        .{ "JSON_SIMD", benchJsonSimd, @as(i32, 5000) },
        .{ "CHACHA20", benchChaCha20, @as(i32, 1000) },
        .{ "SHA512", benchSha512, @as(i32, 500) },
        .{ "UTF8", benchUtf8, @as(i32, 5000) },
        .{ "DOT_F32", benchDotF32, @as(i32, 50000) },
        .{ "BSEARCH", benchBsearch, @as(i32, 10) },
        .{ "SUM_COMPUTE", benchSumCompute, @as(i32, 50) },
    };
    inline for (benches) |b| {
        const t0 = nowNs();
        const c = b[1](b[2]);
        const t1 = nowNs();
        _ = printf("%s %llu %llu\n", b[0].ptr, t1 -% t0, c);
    }
}
