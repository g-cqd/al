/// E2E Regression Suite — Addressor-First `yield` / `yield &` Projections (`t822`, `t862`, `BSOTA-20` & `BSOTA-30`).
///
/// Exercises zero-coroutine-frame, zero-heap-allocation (`effects no_alloc`) addressor projections:
/// 1. Read `yield` subscript with implicit `self` (`pub subscript(_ i: usize) -> yield T { yield self.data[i] }`),
/// 2. Mutable `yield &` subscript (`pub mutating subscript(_ i: usize) -> yield T { yield &self.data[i] }`),
/// 3. Direct in-place mutation through subscript (`box[i] = v`, `box[i] += 10`, `pts[i].x = 99`, `pts[i].y += 5`),
/// 4. Passing projected elements as `inout` (`bump(&box[i])`, `bumpPoint(&pts[i])`, `bump(&raw[i])`),
/// 5. Field-addressor `yield &self.a` / `yield &self.b` (branching single-yield addressor),
/// 6. Hard rejection of retired `yield mut` / `-> yield mut` / `: borrowing`, plus `OwnershipStmts` exclusivity/loop/alias checks.
proven mod compiler.tests.t_yield_addressor

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.ownership_stmts

pub struct YieldBox {
    pub var data: Span<u64>

    pub subscript(_ i: usize) -> yield u64
    spec { effects no_alloc, no_recursion; requires i < self.data.count } {
        yield self.data[i]
    }

    pub mutating subscript(_ i: usize) -> yield u64
    spec { effects no_alloc, no_recursion; requires i < self.data.count } {
        yield &self.data[i]
    }
}

pub struct PairSlot {
    pub var a: u64
    pub var b: u64

    pub subscript(_ i: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        if i == 0 { yield self.a }
        yield self.b
    }

    pub mutating subscript(_ i: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        if i == 0 { yield &self.a }
        yield &self.b
    }
}

pub struct Vec2 {
    pub var x: i64
    pub var y: i64
}

pub struct Vec2Buf {
    pub var items: Span<Vec2>

    pub subscript(_ i: usize) -> yield Vec2
    spec { effects no_alloc, no_recursion; requires i < self.items.count } {
        yield self.items[i]
    }

    pub mutating subscript(_ i: usize) -> yield Vec2
    spec { effects no_alloc, no_recursion; requires i < self.items.count } {
        yield &self.items[i]
    }
}

pub fun bumpU64(_ slot: inout u64, delta: u64)
spec { effects no_alloc, no_recursion } {
    slot +%= delta
}

pub fun bumpVec2(_ pt: inout Vec2, dx: i64, dy: i64)
spec { effects no_alloc, no_recursion } {
    pt.x +%= dx
    pt.y +%= dy
}

private fun checkOwnSrc(_ src: Span<u8>) -> u32 {
    var toks = Span<u64>(stack: 256)
    var scr = Span<u8>(stack: 64)
    let tn: usize = lexTokenize(src, &toks, &scr)
    var ast = Span<u32>(stack: 1024)
    var extra = Span<u32>(stack: 512)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if st[3] != 0 || root == 0 { return 999 }
    var syms = Span<u64>(stack: 1024)
    var symSt = Span<u32>(stack: 8)
    let symCnt: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    let dOff = AstArena.nodeA(ast, root) as usize
    let dCnt = AstArena.nodeB(ast, root) as usize
    var errs: u32 = 0
    for i in 0..dCnt {
        if dOff +% i >= extra.count { break }
        let d: u32 = extra[dOff +% i]
        if AstArena.nodeKind(ast, d) == AstKind.structDeclaration {
            let mOff = AstArena.nodeA(ast, d) as usize
            let mCnt = AstArena.nodeB(ast, d) as usize
            for j in 0..mCnt {
                if mOff +% j >= extra.count { break }
                let m: u32 = extra[mOff +% j]
                if AstArena.nodeKind(ast, m) == AstKind.funDeclaration {
                    errs +%= OwnershipStmts.checkFunction(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, functionNode: m, ownerToken: AstArena.nodeToken(ast, d))
                }
            }
        }
    }
    errs
}

private fun parseErrs(_ src: Span<u8>) -> u32 {
    var toks = Span<u64>(heap: 2048)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(heap: 8192)
    var extra = Span<u32>(heap: 4096)
    var st = Span<u32>(stack: 8)
    let _r: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    st[3]
}

test "yield / yield & addressor supports read, in-place +=, field mutation & inout projection with no_alloc" {
    // 1. Scalar YieldBox: read, =, +=, and inout projection bump(&box[i])
    var backing = Span<u64>(stack: 4)
    backing[0] = 10
    backing[1] = 20
    backing[2] = 30
    backing[3] = 40
    var box = YieldBox(data: backing)
    expect(box[0] == 10 && box[2] == 30)
    box[1] = 25
    box[2] += 12
    bumpU64(&box[3], delta: 7)
    expect(box[0] == 10 && box[1] == 25 && box[2] == 42 && box[3] == 47)

    // 2. Direct &span[i] inout projection on raw Span<u64>
    bumpU64(&backing[0], delta: 5)
    expect(backing[0] == 15)

    // 3. Branching field-addressor PairSlot (yield &self.a / yield &self.b)
    var pair = PairSlot(a: 100, b: 200)
    expect(pair[0] == 100 && pair[1] == 200)
    pair[0] += 15
    bumpU64(&pair[1], delta: 33)
    expect(pair[0] == 115 && pair[1] == 233 && pair.a == 115 && pair.b == 233)

    // 4. Struct-element Vec2Buf: box[i].x = 99, box[i].y += 5, and bumpVec2(&pts[i])
    var vecMem = Span<Vec2>(stack: 2)
    vecMem[0] = Vec2(x: 1, y: 2)
    vecMem[1] = Vec2(x: 10, y: 20)
    var pts = Vec2Buf(items: vecMem)
    pts[0].x = 99
    pts[0].y += 8
    bumpVec2(&pts[1], dx: 5, dy: -3)
    let p0: Vec2 = pts[0]
    let p1: Vec2 = pts[1]
    expect(p0.x == 99 && p0.y == 10 && p1.x == 15 && p1.y == 17)

    // 5. Contextual keyword check: variable named `yield` still parses & runs cleanly!
    let yield: u64 = 77
    expect(yield == 77)
}

test "OwnershipStmts & parser enforce yield & exclusivity, loop ban, non-escaping origin & retire yield mut / : borrowing" {
    // Valid addressor passes with 0 errors
    let okSrc: Span<u8> = b"mod m\npub struct B { pub var d: Span<u64>\n pub mutating subscript(_ i: usize) -> yield u64 { yield &self.d[i] } }\n"
    expect(parseErrs(okSrc) == 0 && checkOwnSrc(okSrc) == 0)

    // Retired `yield mut`, `-> yield mut`, and `: borrowing` are hard parse errors!
    let badYieldMut: Span<u8> = b"mod m\npub struct B { pub var d: Span<u64>\n pub mutating subscript(_ i: usize) -> u64 { yield mut self.d[i] } }\n"
    let badRetMut: Span<u8> = b"mod m\npub struct B { pub var d: Span<u64>\n pub mutating subscript(_ i: usize) -> yield mut u64 { yield &self.d[i] } }\n"
    let badBorrow: Span<u8> = b"mod m\npub fun f(_ x: borrowing u64) -> u64 { x }\n"
    expect(parseErrs(badYieldMut) > 0 && parseErrs(badRetMut) > 0 && parseErrs(badBorrow) > 0)

    // Rejects yield & on immutable (non-mutating) receiver
    let immutSrc: Span<u8> = b"mod m\npub struct B { pub var d: Span<u64>\n pub subscript(_ i: usize) -> u64 { yield &self.d[i] } }\n"
    expect(checkOwnSrc(immutSrc) > 0)

    // Rejects yield & of dangling local variable (non-receiver origin)
    let localSrc: Span<u8> = b"mod m\npub struct B { pub var d: Span<u64>\n pub mutating subscript(_ i: usize) -> u64 { var tmp: u64 = i as u64\n yield &tmp } }\n"
    expect(checkOwnSrc(localSrc) > 0)

    // Rejects yield & inside a loop (single-yield-per-path rule)
    let loopSrc: Span<u8> = b"mod m\npub struct B { pub var d: Span<u64>\n pub mutating subscript(_ i: usize) -> u64 { for k in 0..2 { yield &self.d[k] }\n yield &self.d[0] } }\n"
    expect(checkOwnSrc(loopSrc) > 0)

    // Rejects yield & when receiver originMask is already aliased by a live local projection
    let aliasSrc: Span<u8> = b"mod m\npub struct B { pub var d: Span<u64>\n pub mutating subscript(_ i: usize) -> u64 { let alias: Span<u64> = self.d\n yield &self.d[i] } }\n"
    expect(checkOwnSrc(aliasSrc) > 0)
}
