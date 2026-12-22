/// Regression suite for `Span<UserStruct>` (`spanObj`), stack struct spans, and memberwise struct construction.
proven mod compiler.tests.sh33_struct_span_and_init

pub struct SampleItem {
    pub let id: u32
    pub let weight: i64
    pub let active: bool
}

fun sumActive(_ items: Span<SampleItem>, count: usize) -> i64 {
    var total: i64 = 0
    for i in 0..count {
        let item: SampleItem = items[i]
        if item.active {
            total += item.weight
        }
    }
    total
}

suite "SH33 — Span<UserStruct> & Memberwise Struct Construction" {
    test "Span<SampleItem> literal and stack mutation" {
        let items: Span<SampleItem> = [
            SampleItem(id: 1, weight: 10, active: true),
            SampleItem(id: 2, weight: 99, active: false),
            SampleItem(id: 3, weight: -4, active: true)
        ]
        expect(items.count == 3)
        expect(sumActive(items, count: 3) == 6)

        var scratch = Span<SampleItem>(stack: 3)
        scratch[0] = SampleItem(id: 10, weight: 25, active: true)
        scratch[1] = SampleItem(id: 11, weight: 17, active: true)
        scratch[2] = SampleItem(id: 12, weight: 99, active: false)
        expect(sumActive(scratch, count: 2) == 42)
        let first: SampleItem = scratch[0]
        let second: SampleItem = scratch[1]
        expect(first.id == 10 && second.id == 11)
        // Direct `Span<Struct>[idx].field` (stack span, parameter span, and sub-slice) must read the exact field index.
        expect(scratch[0].weight == 25 && scratch[1].weight == 17 && scratch[2].weight == 99)
        expect(scratch[1].active && !scratch[2].active)
        let sub: Span<SampleItem> = scratch[1..3]
        expect(sub[0].weight == 17 && sub[1].weight == 99)
    }
}
