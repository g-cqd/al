/// Wave 96 (`t1127` / `BSOTA-56 W96-B`): `TextOutputStreamable` & SSO `toString()` Parity on
/// `std/ml/{radix_prefix,moe_router,speculative}.al` (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_ml_runtime_stream

use al.std.ml.moe_router
use al.std.ml.radix_prefix
use al.std.ml.speculative
use al.std.text.string
use al.std.text.text_stream

suite "BSOTA-56 W96-B — RadixPrefixCache, MoeRouter & Speculative TextOutputStreamable Parity" {
    test "PrefixMatchResult & RadixCacheStats stream identically on TextSpanSink (0-alloc) & String" {
        var nTok = Span<u32>(stack: 16)
        var nSlot = Span<u32>(stack: 16)
        var nPar = Span<u32>(stack: 16)
        var nFc = Span<u32>(stack: 16)
        var nNs = Span<u32>(stack: 16)
        var nTick = Span<u64>(stack: 16)
        var nAct = Span<u8>(stack: 16)
        var meta = Span<u64>(stack: 2)
        expect(RadixPrefixCache.reset(&nPar, &nFc, &nNs, &nAct, &meta))

        let p: Span<u32> = [10, 20, 30]
        let s: Span<u32> = [0, 1, 2]
        expect(RadixPrefixCache.insertPrefix(p, s, len: 3, &nTok, &nSlot, &nPar, &nFc, &nNs, &nTick, &nAct, &meta) == 3)
        var outSlots = Span<u32>(stack: 4)
        let m: PrefixMatchResult = RadixPrefixCache.matchPrefix(p, promptLen: 3, nTok, nSlot, nFc, nNs, nAct, &nTick, &meta, &outSlots)

        var mb = Span<u8>(stack: 64)
        var ms = TextSpanSink(buffer: mb)
        expect(m.write(to: &ms) && ms.written == b"PrefixMatch(matched=3, lastNode=3)")
        var mStr: String = m.toString()
        defer { mStr.release() }
        expect(mStr.utf8 == ms.written)

        let stats: RadixCacheStats = RadixCacheStats.fromMeta(meta, maxNodes: 16)
        var sb = Span<u8>(stack: 64)
        var ss = TextSpanSink(buffer: sb)
        expect(stats.write(to: &ss) && ss.written == b"RadixCache(nodes=4/16, tick=2)")
        var sStr: String = stats.toString()
        defer { sStr.release() }
        expect(sStr.utf8 == ss.written)
    }

    test "MoeRouteDecision streams Top-K experts & invalid status identically on TextSpanSink & String" {
        var logits = Span<f32>(stack: 4)
        logits[0] = 0.2
        logits[1] = 2.0
        logits[2] = 2.0
        logits[3] = -1.0
        var scratch = Span<f32>(stack: 4)
        var exps = Span<u32>(stack: 2)
        var wts = Span<f32>(stack: 2)
        let ok: bool = MoeRouter.routeTopK(logits, expertCount: 4, topK: 2, normalizeTopK: true, &scratch, &exps, &wts)
        let dec: MoeRouteDecision = MoeRouteDecision.fromSelected(ok: ok, topK: 2, normalized: true, exps, wts)

        let want: Span<u8> = b"MoeRoute(topK=2, top=#1:0.50, next=#2:0.50, norm=true)"
        var db = Span<u8>(stack: 96)
        var ds = TextSpanSink(buffer: db)
        expect(dec.write(to: &ds) && ds.written == want)
        var dStr: String = dec.toString()
        defer { dStr.release() }
        expect(dStr.utf8 == want)

        let bad: MoeRouteDecision = MoeRouteDecision.fromSelected(ok: false, topK: 2, normalized: true, exps, wts)
        var bb = Span<u8>(stack: 32)
        var bs = TextSpanSink(buffer: bb)
        expect(bad.write(to: &bs) && bs.written == b"MoeRoute(invalid)")
    }

    test "SpeculativeDecision & SpeculativeBatchResult stream identically on TextSpanSink (0-alloc) & String" {
        var draft = Span<f32>(stack: 3)
        var target = Span<f32>(stack: 3)
        draft[0] = 0.6
        draft[1] = 0.2
        draft[2] = 0.2
        target[0] = 0.1
        target[1] = 0.7
        target[2] = 0.2
        var res = Span<f32>(stack: 3)

        let acc: SpeculativeDecision = SpeculativeEngine.verifyProposal(proposedToken: 0, draft, target, vocabSize: 3, coinAccept: 0.1, coinResample: 0.5, &res)
        let rej: SpeculativeDecision = SpeculativeEngine.verifyProposal(proposedToken: 0, draft, target, vocabSize: 3, coinAccept: 0.5, coinResample: 0.5, &res)
        let inv = SpeculativeDecision(accepted: false, tokenId: 0, valid: false)

        var ab = Span<u8>(stack: 64)
        var asink = TextSpanSink(buffer: ab)
        expect(acc.write(to: &asink) && asink.written == b"SpecDecision(accept, token=0)")
        var aStr: String = acc.toString()
        defer { aStr.release() }
        expect(aStr.utf8 == asink.written)

        var rb = Span<u8>(stack: 64)
        var rsink = TextSpanSink(buffer: rb)
        expect(rej.write(to: &rsink) && rsink.written == b"SpecDecision(reject, token=1)")
        var rStr: String = rej.toString()
        defer { rStr.release() }
        expect(rStr.utf8 == rsink.written)

        var ib = Span<u8>(stack: 32)
        var isink = TextSpanSink(buffer: ib)
        expect(inv.write(to: &isink) && isink.written == b"SpecDecision(invalid)")

        let batch = SpeculativeBatchResult(acceptedCount: 3, finalToken: 42, valid: true)
        var bb = Span<u8>(stack: 64)
        var bs = TextSpanSink(buffer: bb)
        expect(batch.write(to: &bs) && bs.written == b"SpecBatch(accepted=3, finalToken=42)")
        var bStr: String = batch.toString()
        defer { bStr.release() }
        expect(bStr.utf8 == bs.written)
    }
}
