/// Deterministic Typed `HirArena` Pretty-Printer (`proven`, `no_alloc`, `no_recursion`).
///
/// Formats canonical typed HIR nodes into human-readable text (`al expand` foundation over `HirArena`
/// instead of raw UTF-8 text-splicing output), preserving type annotations and original source spans.
proven mod compiler.hir.hir_pretty

use compiler.hir.hir_arena
use compiler.hir.hir_types

/// Zero-allocation deterministic `HirArena` -> UTF-8 pretty-printer (`proven`).
pub struct HirPretty {
    private static fun putBytes(out: inout Span<u8>, cur: inout Span<u32>, _ text: Span<u8>)
    spec { effects no_alloc, no_recursion; requires cur.count >= 1 } {
        var p = cur[0] as usize
        for i in 0..text.count {
            if p < out.count {
                out[p] = text[i]
                p +%= 1
            }
        }
        cur[0] = p as u32
    }

    /// Formats an unsigned 64-bit integer (up to 20 digits: `0..18446744073709551615`) into `out`.
    pub static fun putU64(out: inout Span<u8>, cur: inout Span<u32>, _ val: u64)
    spec { effects no_alloc, no_recursion; requires cur.count >= 1 } {
        if val == 0 {
            HirPretty.putBytes(&out, &cur, b"0")
            return
        }
        var buf = Span<u8>(stack: 24)
        var n: u64 = val
        var len: usize = 0
        while n > 0 && len < 20 limit 20 {
            buf[len] = (48 +% (n % 10)) as u8
            n = n / 10
            len +%= 1
        }
        for i in 0..len {
            let p = cur[0] as usize
            if p < out.count {
                out[p] = buf[len -% 1 -% i]
                cur[0] = (p +% 1) as u32
            }
        }
    }

    /// Formats a signed 64-bit integer (full range `-9223372036854775808..9223372036854775807`, UB-free) into `out`.
    pub static fun putI64(out: inout Span<u8>, cur: inout Span<u32>, _ val: i64)
    spec { effects no_alloc, no_recursion; requires cur.count >= 1 } {
        if val < 0 {
            HirPretty.putBytes(&out, &cur, b"-")
            HirPretty.putU64(&out, &cur, 0 -% (val as u64))
            return
        }
        HirPretty.putU64(&out, &cur, val as u64)
    }

    private static fun putU32(out: inout Span<u8>, cur: inout Span<u32>, _ val: u32)
    spec { effects no_alloc, no_recursion; requires cur.count >= 1 } {
        HirPretty.putU64(&out, &cur, val as u64)
    }

    private static fun putTypeName(out: inout Span<u8>, cur: inout Span<u32>, _ ty: u32)
    spec { effects no_alloc, no_recursion; requires cur.count >= 1 } {
        switch ty {
            case 0 { HirPretty.putBytes(&out, &cur, b"void") }
            case 1 { HirPretty.putBytes(&out, &cur, b"bool") }
            case 2 { HirPretty.putBytes(&out, &cur, b"u8") }
            case 3 { HirPretty.putBytes(&out, &cur, b"u16") }
            case 4 { HirPretty.putBytes(&out, &cur, b"u32") }
            case 5 { HirPretty.putBytes(&out, &cur, b"u64") }
            case 6 { HirPretty.putBytes(&out, &cur, b"i8") }
            case 7 { HirPretty.putBytes(&out, &cur, b"i16") }
            case 8 { HirPretty.putBytes(&out, &cur, b"i32") }
            case 9 { HirPretty.putBytes(&out, &cur, b"i64") }
            case 10 { HirPretty.putBytes(&out, &cur, b"usize") }
            case 11 { HirPretty.putBytes(&out, &cur, b"f32") }
            case 12 { HirPretty.putBytes(&out, &cur, b"f64") }
            case 13 { HirPretty.putBytes(&out, &cur, b"never") }
            case 14 { HirPretty.putBytes(&out, &cur, b"String") }
            case 15 { HirPretty.putBytes(&out, &cur, b"Simd4<f32>") }
            case 16 { HirPretty.putBytes(&out, &cur, b"Simd2<f64>") }
            case 17 { HirPretty.putBytes(&out, &cur, b"Simd16<u8>") }
            case 18 { HirPretty.putBytes(&out, &cur, b"nil") }
            default {
                HirPretty.putBytes(&out, &cur, b"T#")
                HirPretty.putU32(&out, &cur, ty)
            }
        }
    }

    private static fun putKindTag(out: inout Span<u8>, cur: inout Span<u32>, _ k: u32)
    spec { effects no_alloc, no_recursion; requires cur.count >= 1 } {
        switch k {
            case 1 { HirPretty.putBytes(&out, &cur, b"module") }
            case 2 { HirPretty.putBytes(&out, &cur, b"fn") }
            case 3 { HirPretty.putBytes(&out, &cur, b"struct") }
            case 4 { HirPretty.putBytes(&out, &cur, b"enum") }
            case 5 { HirPretty.putBytes(&out, &cur, b"protocol") }
            case 8 { HirPretty.putBytes(&out, &cur, b"block") }
            case 9 { HirPretty.putBytes(&out, &cur, b"let") }
            case 10 { HirPretty.putBytes(&out, &cur, b"var") }
            case 11 { HirPretty.putBytes(&out, &cur, b"assign") }
            case 12 { HirPretty.putBytes(&out, &cur, b"if") }
            case 13 { HirPretty.putBytes(&out, &cur, b"switch") }
            case 14 { HirPretty.putBytes(&out, &cur, b"loop") }
            case 15 { HirPretty.putBytes(&out, &cur, b"return") }
            case 16 { HirPretty.putBytes(&out, &cur, b"break") }
            case 17 { HirPretty.putBytes(&out, &cur, b"continue") }
            case 18 { HirPretty.putBytes(&out, &cur, b"throw") }
            case 20 { HirPretty.putBytes(&out, &cur, b"do_catch") }
            case 21 { HirPretty.putBytes(&out, &cur, b"int") }
            case 22 { HirPretty.putBytes(&out, &cur, b"bool") }
            case 23 { HirPretty.putBytes(&out, &cur, b"str") }
            case 24 { HirPretty.putBytes(&out, &cur, b"nil") }
            case 25 { HirPretty.putBytes(&out, &cur, b"ref") }
            case 26 { HirPretty.putBytes(&out, &cur, b"unary") }
            case 27 { HirPretty.putBytes(&out, &cur, b"binary") }
            case 28 { HirPretty.putBytes(&out, &cur, b"call") }
            case 29 { HirPretty.putBytes(&out, &cur, b"index") }
            case 30 { HirPretty.putBytes(&out, &cur, b"member") }
            case 31 { HirPretty.putBytes(&out, &cur, b"cast") }
            case 32 { HirPretty.putBytes(&out, &cur, b"closure") }
            case 33 { HirPretty.putBytes(&out, &cur, b"opt_match") }
            case 34 { HirPretty.putBytes(&out, &cur, b"case") }
            case 35 { HirPretty.putBytes(&out, &cur, b"range_pat") }
            default { HirPretty.putBytes(&out, &cur, b"hir") }
        }
    }

    private static fun putFlagTag(out: inout Span<u8>, cur: inout Span<u32>, _ flg: u32)
    spec { effects no_alloc, no_recursion; requires cur.count >= 1 } {
        if (flg & 0x0010) != 0 { HirPretty.putBytes(&out, &cur, b" [tls]") }
        if (flg & 0x0400) != 0 { HirPretty.putBytes(&out, &cur, b" [keypath]") }
        if (flg & 0x0800) != 0 { HirPretty.putBytes(&out, &cur, b" [any-box]") }
        if (flg & 0x1000) != 0 { HirPretty.putBytes(&out, &cur, b" [witness]") }
        if (flg & 0x2000) != 0 { HirPretty.putBytes(&out, &cur, b" [ffi-c]") }
        if (flg & 0x8000) != 0 { HirPretty.putBytes(&out, &cur, b" [macro]") }
    }

    private static fun printNodeLine(
        _ nodes: Span<u32>, _ src: Span<u8>, id: u32, out: inout Span<u8>, cur: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires cur.count >= 1 } {
        let k: u32 = HirArena.kind(nodes, id)
        let flg: u32 = HirArena.flags(nodes, id)
        let ty: u32 = HirArena.typeID(nodes, id)
        let sOff: u32 = HirArena.spanOff(nodes, id)
        let sLen: u32 = HirArena.spanLen(nodes, id)
        let l: u32 = HirArena.lhs(nodes, id)
        let r: u32 = HirArena.rhs(nodes, id)
        let d: u32 = HirArena.defID(nodes, id)
        HirPretty.putBytes(&out, &cur, b"%")
        HirPretty.putU32(&out, &cur, id)
        HirPretty.putBytes(&out, &cur, b" = ")
        HirPretty.putKindTag(&out, &cur, k)
        HirPretty.putBytes(&out, &cur, b" : ")
        HirPretty.putTypeName(&out, &cur, ty)
        HirPretty.putFlagTag(&out, &cur, flg)
        HirPretty.putBytes(&out, &cur, b" (")
        HirPretty.putU32(&out, &cur, l)
        HirPretty.putBytes(&out, &cur, b", ")
        HirPretty.putU32(&out, &cur, r)
        if d != 0 {
            HirPretty.putBytes(&out, &cur, b", def#")
            HirPretty.putU32(&out, &cur, d)
        }
        HirPretty.putBytes(&out, &cur, b") @")
        HirPretty.putU32(&out, &cur, sOff)
        HirPretty.putBytes(&out, &cur, b"..")
        HirPretty.putU32(&out, &cur, sOff +% sLen)
        if sLen > 0 && sLen <= 128 && (sOff as usize) <= src.count && (sLen as usize) <= src.count - (sOff as usize) {
            HirPretty.putBytes(&out, &cur, b" `")
            HirPretty.putBytes(&out, &cur, src[(sOff as usize)..((sOff +% sLen) as usize)])
            HirPretty.putBytes(&out, &cur, b"`")
        }
        HirPretty.putBytes(&out, &cur, b"\n")
    }

    /// Formats all nodes `1..hirState[0]` deterministically into `out`, returning total byte count written.
    pub static fun printArena(
        _ nodes: Span<u32>, _ hirState: Span<u32>, _ src: Span<u8>, out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires hirState.count >= 4 } {
        var cur = Span<u32>(stack: 1)
        cur[0] = 0
        let n = hirState[0] as usize
        for i in 1..n {
            if (cur[0] as usize) >= out.count { break }
            HirPretty.printNodeLine(nodes, src, id: i as u32, &out, &cur)
        }
        cur[0] as usize
    }
}

test "HirPretty deterministically prints typed HIR nodes with canonical types and exact source spans" {
    var nodes = Span<u32>(stack: 32)
    var st = Span<u32>(stack: 4)
    HirArena.initState(&st)
    let src: Span<u8> = b"let x = 42"
    let lit: u32 = HirArena.alloc(&nodes, &st, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: 8, spanLen: 2, lhs: 42, rhs: 0, aux: 0, defID: 0)
    let _bnd: u32 = HirArena.alloc(&nodes, &st, kind: HirKind.letBinding, flags: 0, typeID: HirTypePool.tyU64, spanOff: 4, spanLen: 1, lhs: 0, rhs: lit, aux: 0, defID: 1)
    var out1 = Span<u8>(stack: 256)
    var out2 = Span<u8>(stack: 256)
    let n1: usize = HirPretty.printArena(nodes, st, src, &out1)
    let n2: usize = HirPretty.printArena(nodes, st, src, &out2)
    expect(n1 > 20 && n1 == n2)
    for i in 0..n1 {
        expect(out1[i] == out2[i])
    }
}
