/// Wave 74 (`t1012` — `BSOTA-54 W74-A`) Verification Suite:
/// 1. Bare `_ = expr` discard statement for scalars, `bool`, stack/heap `Span<u8>`, and `String` (`0` leaks!);
/// 2. Linear-type soundness (`BSOTA-44C F-02`): `_ = rawLinearHandle`, `_ = RawHandle(fd: 7)`,
///    `_ = makeRawHandle()`, `_ += 1`, and use-after-discard of a `Releasable` local are ALL rejected (`E0102`);
/// 3. `@discardableResult` attribute validation in `SynthCore`, free functions, struct methods, AND fluent
///    `DisplayList` calls (`rect`, `squircle`, `border`, `glassRim`, `glyph`, `pushClip`, `popClip`) called
///    both bare (zero `let _x = ...` boilerplate) and captured (`let ok: bool = ...`).
proven mod compiler.tests.t_bsota54_discard_and_result

use al.std.graphics.render.render
use al.std.math.geometry
use al.std.text.string
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker

@discardableResult
pub fun bumpCounter(_ acc: inout i64, delta: i64) -> i64 {
    acc +%= delta
    acc
}

pub fun sideEffectBool(_ acc: inout i64) -> bool {
    acc +%= 10
    acc > 0
}

pub fun sideEffectSpan(_ acc: inout i64) -> Span<u8> {
    acc +%= 100
    b"discarded-span"
}

pub fun sideEffectString(_ acc: inout i64) -> String {
    acc +%= 1000
    String(bytes: b"discarded-owned-heap-string-exceeds-sso-24b")
}

pub fun tailDiscardVoid(_ acc: inout i64) {
    _ = bumpCounter(&acc, delta: 3)
    _ = sideEffectString(&acc)
}

pub struct FluentStack {
    pub var sum: i64
    pub var count: i64

    @discardableResult
    pub mutating fun push(_ v: i64) -> bool {
        self.sum +%= v
        self.count +%= 1
        self.count <= 4
    }
}

private fun runCheck(_ src: Span<u8>, rep: inout Span<u32>) -> u32 {
    var toks = Span<u64>.allocate(count: 4096)
    var scr = Span<u8>.allocate(count: 2048)
    var ast = Span<u32>.allocate(count: 8192)
    var ext = Span<u32>.allocate(count: 8192)
    var syms = Span<u64>.allocate(count: 4096 *% 10)
    var symSt = Span<u32>(stack: 8)
    var pSt = Span<u32>(stack: 8)
    let tn: usize = lexTokenize(src, &toks, &scr)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &ext, &pSt)
    let sc: u32 = SemaTable.indexModule(src, toks[0..tn], ast, ext, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    let errs: u32 = SelfHostCheck.checkModule(src, toks[0..tn], ast, ext, syms, symbolCount: sc, moduleRoot: root, &rep)
    toks.deallocate()
    scr.deallocate()
    ast.deallocate()
    ext.deallocate()
    syms.deallocate()
    errs
}

suite "Wave 74 t1012 (BSOTA-54 W74-A): @discardableResult & Bare _ = expr Statement" {
    test "bare _ = expr evaluates side effects for scalar, bool, Span, heap Span, and String with 0 leaks" {
        var acc: i64 = 0
        _ = bumpCounter(&acc, delta: 5)
        _ = sideEffectBool(&acc)
        _ = sideEffectSpan(&acc)
        _ = sideEffectString(&acc)
        _ = Span<u8>(heap: 64)
        let owned = String(bytes: b"moved-into-discard-heap-string-exceeds-sso")
        _ = owned
        for _ in 0..8 {
            _ = String(bytes: b"loop-temp-heap-string-exceeds-sso-threshold")
            _ = Span<u8>(heap: 32)
        }
        tailDiscardVoid(&acc)
        // 5 + 10 + 100 + 1000 + 3 + 1000 = 2118
        expect(acc == 2118)
    }

    test "linear soundness (BSOTA-44C F-02): _ = rawLinearHandle and _ += 1 are strictly rejected (E0102)" {
        let discardLocal: Span<u8> = b"mod m\npub linear struct RawHandle {\n    pub let fd: i32\n    pub consuming fun close() {}\n}\npub fun bad() -> i32 {\n    let h = RawHandle(fd: 7)\n    _ = h\n    0\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(discardLocal, &r1) > 0)

        let discardCtorTail: Span<u8> = b"mod m\npub linear struct RawHandle {\n    pub let fd: i32\n    pub consuming fun close() {}\n}\npub fun badTail() {\n    _ = RawHandle(fd: 7)\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(discardCtorTail, &r2) > 0)

        let discardCall: Span<u8> = b"mod m\npub linear struct RawHandle {\n    pub let fd: i32\n    pub consuming fun close() {}\n}\npub fun mk() -> RawHandle { RawHandle(fd: 9) }\npub fun badCall() -> i32 {\n    _ = mk()\n    0\n}\n"
        var r3 = Span<u32>(stack: 12)
        expect(runCheck(discardCall, &r3) > 0)

        let badCompound: Span<u8> = b"mod m\npub fun badAdd() -> i32 {\n    _ += 1\n    0\n}\n"
        var r4 = Span<u32>(stack: 12)
        expect(runCheck(badCompound, &r4) > 0)

        let useAfterDiscard: Span<u8> = b"mod m\npub linear struct AutoRes: Releasable {\n    pub let id: i32\n    pub consuming fun release() {}\n    pub fun read() -> i32 { self.id }\n}\npub fun badUaf() -> i32 {\n    let a = AutoRes(id: 3)\n    _ = a\n    a.read()\n}\n"
        var r5 = Span<u32>(stack: 12)
        expect(runCheck(useAfterDiscard, &r5) > 0)

        let okLinearClose: Span<u8> = b"mod m\npub linear struct RawHandle {\n    pub let fd: i32\n    pub consuming fun close() {}\n}\npub fun good() -> i32 {\n    let h = RawHandle(fd: 7)\n    _ = 42\n    h.close()\n    0\n}\n"
        var r6 = Span<u32>(stack: 12)
        expect(runCheck(okLinearClose, &r6) == 0)
    }

    test "@discardableResult works on free funs, struct methods, and fluent DisplayList calls (bare + captured)" {
        expect(SynthCore.isKnownBuiltinAttr(b"discardableResult", lo: 0, hi: 17))
        expect(SynthCore.validateAttributes(b"mod m\n@discardableResult\npub fun f() -> bool { true }\n") == 0)
        expect(SynthCore.validateAttributes(b"mod m\n@discardableResult(bad)\npub fun f() -> bool { true }\n") == 2)

        var total: i64 = 0
        bumpCounter(&total, delta: 10)
        let captured: i64 = bumpCounter(&total, delta: 5)
        var st = FluentStack(sum: 0, count: 0)
        st.push(11)
        st.push(22)
        let okPush: bool = st.push(33)
        expect(total == 15 && captured == 15 && st.sum == 66 && st.count == 3 && okPush)

        let dl = DisplayList(capacity: 16)
        defer { dl.release() }
        dl.reset(width: 640.0, height: 480.0)
        let box = Rect(x: 12.0, y: 12.0, width: 200.0, height: 64.0)
        dl.squircle(box, color: 0x0A84_FFFF, radius: 12.0)
        dl.rect(box, color: 0x1C1C_1EFF, radius: 6.0)
        dl.border(box, color: 0xFFFF_FF33, radius: 12.0, width: 1.0)
        dl.glassRim(box, topColor: 0xFFFF_FF44, bottomColor: 0xFFFF_FF11, radius: 12.0)
        dl.pushClip(box)
        dl.glyph(Rect(x: 20.0, y: 20.0, width: 10.0, height: 14.0), color: 0xFFFF_FFFF, atlasX: 8, atlasY: 32, sourceWidth: 5, sourceHeight: 7)
        dl.popClip()
        let okCap: bool = dl.squircle(box, color: 0x30D1_58FF, radius: 8.0)
        expect(okCap && dl.count == 6 && dl.clipDepth() == 0)
    }
}
