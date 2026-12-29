/// Wave 92 (`t1106` / `BSOTA-56 W92-B`): `TextOutputStreamable` & SSO `toString()` Parity on
/// `std/ml/{hf_config,gguf_loader,sampling_spec}` (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_ml_config_stream

use al.std.ml.gguf_loader
use al.std.ml.hf_config
use al.std.ml.sampling_spec
use al.std.text.string
use al.std.text.text_stream

suite "BSOTA-56 W92-B — ML Config, GGUF Layout & Sampling TextOutputStreamable Parity" {
    test "HfModelConfig & HfSafetensorsEntry stream identically to TextSpanSink (0-alloc) & String" {
        let smol: Span<u8> = b"{\"model_type\":\"llama\",\"hidden_size\":576,\"num_hidden_layers\":30,\"num_attention_heads\":9,\"num_key_value_heads\":3,\"vocab_size\":49152}"
        let cfg: HfModelConfig = HfConfigParser.parseConfigJson(smol)
        let wantCfg: Span<u8> = b"HfModelConfig(llama L=30 H=576 heads=9/3 headDim=64 vocab=49152)"
        var cb = Span<u8>(stack: 128)
        var cs = TextSpanSink(buffer: cb)
        expect(cfg.write(to: &cs) && cs.written == wantCfg)
        var cStr: String = cfg.toString()
        defer { cStr.release() }
        expect(cStr.utf8 == wantCfg)

        let badCfg: HfModelConfig = HfConfigParser.parseConfigJson(b"{}")
        var bb = Span<u8>(stack: 64)
        var bs = TextSpanSink(buffer: bb)
        expect(badCfg.write(to: &bs) && bs.written == b"HfModelConfig(err=2)")

        let stJson: Span<u8> = b"{\"w\":{\"dtype\":\"F16\",\"shape\":[4,8],\"data_offsets\":[0,64]}}"
        let ent: HfSafetensorsEntry = HfConfigParser.lookupSafetensorsTensor(stJson, dataOffset: 256, fileBytes: 4096, tensorName: b"w")
        let wantEnt: Span<u8> = b"HfSafetensorsEntry(dtype=1 shape=[4,8] off=256 bytes=64)"
        var eb = Span<u8>(stack: 128)
        var es = TextSpanSink(buffer: eb)
        expect(ent.write(to: &es) && es.written == wantEnt)
        var eStr: String = ent.toString()
        defer { eStr.release() }
        expect(eStr.utf8 == wantEnt)
    }

    test "GgufParsedLayout & GgufTensorEntry stream identically to TextSpanSink (0-alloc) & String" {
        let layout = GgufParsedLayout(ok: true, version: 3, tensorCount: 291, metadataCount: 24, tensorTableOffset: 512, alignment: 32, dataOffset: 4096, fileBytes: 1_048_576)
        let wantLay: Span<u8> = b"GgufLayout(v3 tensors=291 meta=24 align=32 dataOff=4096 bytes=1048576)"
        var lb = Span<u8>(stack: 128)
        var ls = TextSpanSink(buffer: lb)
        expect(layout.write(to: &ls) && ls.written == wantLay)
        var lStr: String = layout.toString()
        defer { lStr.release() }
        expect(lStr.utf8 == wantLay)

        let badLay = GgufParsedLayout(ok: false, version: 0, tensorCount: 0, metadataCount: 0, tensorTableOffset: 0, alignment: 32, dataOffset: 0, fileBytes: 0)
        var blb = Span<u8>(stack: 32)
        var bls = TextSpanSink(buffer: blb)
        expect(badLay.write(to: &bls) && bls.written == b"GgufLayout(invalid)")

        let ten = GgufTensorEntry(ok: true, ggmlType: 12, schemeId: 22, elementCount: 256, fileOffset: 4096, byteCount: 144)
        let wantTen: Span<u8> = b"GgufTensor(ggml=12 scheme=22 elems=256 off=4096 bytes=144)"
        var tb = Span<u8>(stack: 128)
        var ts = TextSpanSink(buffer: tb)
        expect(ten.write(to: &ts) && ts.written == wantTen)
        var tStr: String = ten.toString()
        defer { tStr.release() }
        expect(tStr.utf8 == wantTen)
    }

    test "SampledToken & SamplingConfig stream identically to TextSpanSink (0-alloc) & String" {
        var logits = Span<f32>(stack: 3)
        logits[0] = -1.0 / 0.0
        logits[1] = 3.25
        logits[2] = 1.0
        let pick: SampledToken = VerifiedSampler.argmaxChecked(logits, count: 3)
        var pb = Span<u8>(stack: 64)
        var ps = TextSpanSink(buffer: pb)
        expect(pick.write(to: &ps) && ps.written == b"SampledToken(id=1, logit=3.25)")
        var pStr: String = pick.toString()
        defer { pStr.release() }
        expect(pStr.utf8 == ps.written)

        let refused = SampledToken(hasToken: false, tokenId: 0, logit: -1.0 / 0.0)
        var rb = Span<u8>(stack: 32)
        var rs = TextSpanSink(buffer: rb)
        expect(refused.write(to: &rs) && rs.written == b"SampledToken(refused)")
        var rStr: String = refused.toString()
        defer { rStr.release() }
        expect(rStr.utf8 == rs.written)

        let sc: SamplingConfig = SamplingConfig.defaults()
        let greedy: SamplingConfig = SamplingConfig.greedy()
        expect(sc.isValid() && greedy.isValid() && sc != greedy)
        var sb = Span<u8>(stack: 96)
        var ss = TextSpanSink(buffer: sb)
        expect(sc.write(to: &ss) && ss.written == b"SamplingConfig(temp=0.70, topK=40, topP=0.95, minP=0.05)")
        var sStr: String = sc.toString()
        defer { sStr.release() }
        expect(sStr.utf8 == ss.written)
    }
}
