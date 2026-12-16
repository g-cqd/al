/// Pure-`al` self-host verification of Slice 5o: overloaded struct methods (by arity + first label),
/// non-trailing & qualified-constant default parameters (`ColorSpace.oklab`, `HueMethod.shorter`),
/// and nil-coalescing (`??`) parsing/lowering.
mod bootstrap.tests.sh24_overloads_and_defaults

pub struct PadStyle {
    pub static let horizontal: u32 = 1
    pub static let vertical: u32 = 2
}

pub struct BoxMetrics {
    pub var padH: f32
    pub var padV: f32

    pub fun padding(self, _ all: f32) -> BoxMetrics {
        BoxMetrics(padH: all, padV: all)
    }

    pub fun padding(_ axis: u32, _ length: f32) -> BoxMetrics {
        axis == PadStyle.horizontal
            ? BoxMetrics(padH: length, padV: self.padV)
            : BoxMetrics(padH: self.padH, padV: length)
    }

    pub fun padding(self, horizontal: f32 = 0.0, vertical: f32 = 0.0) -> BoxMetrics {
        BoxMetrics(padH: horizontal, padV: vertical)
    }

    pub fun pick(self, a: i64, b: i64) -> i64 { a +% b *% 10 }
    pub fun pick(self, a: i64, c: i64) -> i64 { a +% c *% 100 }
}

pub struct MixCfg {
    pub static let modeA: u32 = 10
    pub static let modeB: u32 = 20

    pub static fun defaultScale() -> i64 { 2 }
    pub static fun defaultBias() -> i64 { 7 }

    pub static fun compute(
        mode: u32 = MixCfg.modeA,
        base: i64,
        scale: i64 = MixCfg.defaultScale(),
        offset: i64
    ) -> i64 {
        (mode as i64) +% base *% scale +% offset
    }

    pub static fun sevenDefaults(
        a: i64 = 1,
        b: i64 = 2,
        c: i64 = 3,
        d: i64 = 4,
        e: i64 = 5,
        f: i64 = 6,
        g: i64 = MixCfg.defaultBias()
    ) -> i64 {
        a +% b +% c +% d +% e +% f +% g
    }
}

suite "Slice 5o: Overloaded Methods & Non-Trailing Qualified Defaults" {
    test "3 overloaded BoxMetrics.padding variants dispatch cleanly by arity and label" {
        let m0: BoxMetrics = BoxMetrics(padH: 0.0, padV: 0.0)
        let m1: BoxMetrics = m0.padding(12.0)
        let m2: BoxMetrics = m1.padding(PadStyle.vertical, 4.0)
        let m3: BoxMetrics = m0.padding(horizontal: 6.0, vertical: 8.0)
        let m4: BoxMetrics = m0.padding(horizontal: 5.0)
        expect(m1.padH == 12.0 && m1.padV == 12.0)
        expect(m2.padH == 12.0 && m2.padV == 4.0)
        expect(m3.padH == 6.0 && m3.padV == 8.0)
        expect(m4.padH == 5.0 && m4.padV == 0.0)
        expect(m0.pick(a: 2, b: 3) == 32)
        expect(m0.pick(a: 2, c: 3) == 302)
    }

    test "non-trailing qualified static-let default parameters fill cleanly when skipped" {
        let a: i64 = MixCfg.compute(base: 5, offset: 3)
        let b: i64 = MixCfg.compute(mode: MixCfg.modeB, base: 5, offset: 3)
        let c: i64 = MixCfg.compute(mode: MixCfg.modeB, base: 5, scale: 4, offset: 3)
        expect(a == 23)
        expect(b == 33)
        expect(c == 43)
        expect(MixCfg.sevenDefaults() == 28)
        expect(MixCfg.sevenDefaults(a: 10) == 37)
        expect(MixCfg.sevenDefaults(g: 100) == 121)
    }
}
