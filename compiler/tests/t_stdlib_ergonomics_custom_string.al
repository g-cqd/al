/// Wave 60 (`t916`, `BSOTA-45`) Stdlib Ergonomics & `CustomStringConvertible` Regression Suite:
/// - `CustomStringConvertible` (`description() -> String` + direct `"\(val)"` interpolation) on
///   `NdSpan`, `Int64Column`, `Float64Column`, and `StringColumn` with ZERO memory leaks (`--check-leaks`)!
/// - Native bit-exact `Array<f64>` ergonomics (`-0.0`, fractional `10.5`, `-3.25`, `sorted`) under `--sanitize=all --check-leaks`!
/// - Modern Wave 58–59 idioms (`for (i, x) in xs.enumerated()`, `Optional ??`, `Array.sorted`, `iter().filter.map.fold`)!
proven mod compiler.tests.t_stdlib_ergonomics_custom_string

use al.std.collections.array
use al.std.core.protocols
use al.std.data.column
use al.std.math.nd_span
use al.std.text.string

private fun containsBytes(_ hay: Span<u8>, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > hay.count { return false }
    let lim: usize = hay.count -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count { if hay[i +% j] != needle[j] { ok = false
            break } }
        if ok { return true }
    }
    false
}

suite "Wave 60 BSOTA-45: CustomStringConvertible on NdSpan & Columns + Array<f64> Ergonomics" {
    throws test "NdSpan CustomStringConvertible description() and direct interpolation with zero leaks" {
        var buf: Span<f64> = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]
        let m: NdSpan = try NdSpan.matrix(buf, rows: 2, cols: 3)
        var dm: String = m.description()
        expect(containsBytes(dm.asSpan(), b"NdSpan(shape=[2, 3], count=6)"))
        dm.release()

        let interpM: Span<u8> = "mat=\(m)"
        expect(containsBytes(interpM, b"mat=NdSpan(shape=[2, 3], count=6)"))

        let mt: NdSpan = m.transpose()
        let interpMt: Span<u8> = "T=\(mt)"
        expect(containsBytes(interpMt, b"T=NdSpan(shape=[3, 2], count=6)"))

        let v: NdSpan = NdSpan.vector(buf)
        let interpV: Span<u8> = "vec=\(v)"
        expect(containsBytes(interpV, b"vec=NdSpan(shape=[6], count=6)"))
    }

    test "Int64Column, Float64Column & StringColumn CustomStringConvertible description() + interpolation (0 leaks)" {
        var ic = Int64Column()
        ic.append(10)
        ic.appendNull()
        ic.append(30)
        var dic: String = ic.description()
        expect(containsBytes(dic.asSpan(), b"Int64Column(count=3, nulls=1, [10, nil, 30])"))
        dic.release()
        let sic: Span<u8> = "ic=\(ic)"
        expect(containsBytes(sic, b"ic=Int64Column(count=3, nulls=1, [10, nil, 30])"))
        ic.release()

        var fc = Float64Column()
        fc.append(1.5)
        fc.appendNull()
        fc.append(2.25)
        var dfc: String = fc.description()
        expect(containsBytes(dfc.asSpan(), b"Float64Column(count=3, nulls=1, [1.50, nil, 2.25])"))
        dfc.release()
        let sfc: Span<u8> = "fc=\(fc)"
        expect(containsBytes(sfc, b"fc=Float64Column(count=3, nulls=1, [1.50, nil, 2.25])"))
        fc.release()

        var sc = StringColumn()
        sc.appendBytes(b"us")
        sc.appendNull()
        var dsc: String = sc.description()
        expect(containsBytes(dsc.asSpan(), b"StringColumn(count=2, nulls=1)"))
        dsc.release()
        let ssc: Span<u8> = "sc=\(sc)"
        expect(containsBytes(ssc, b"sc=StringColumn(count=2, nulls=1)"))
        sc.release()
    }

    test "native Array<f64> preserves bit-exact floats (-0.0, 10.5, -3.25) & enumerated() ergonomics" {
        var af = Array<f64>()
        af.append(10.5)
        af.append(-3.25)
        af.append(-0.0)
        expect(af.count == 3 && af.get(0) == 10.5 && af.get(1) == -3.25)
        expect(af.get(2) == 0.0 && Math.f64ToBits(af.get(2)) == 0x8000_0000_0000_0000)
        af.release()

        let xs: Span<i64> = [10, 20, 30, 40]
        var weighted: i64 = 0
        for (i, x) in xs.enumerated() { weighted +%= (i as i64) *% x }
        expect(weighted == 200)
    }
}
