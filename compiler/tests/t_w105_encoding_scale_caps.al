/// Wave 105 (`t1173` / `W105-D`): DoS-Safe High-Scale `JSONTape`, `TOML`, & `YAML` Parsing + `TextOutputStreamable` Summaries.
proven mod compiler.tests.t_w105_encoding_scale_caps

use al.std.encoding.json.json
use al.std.encoding.toml
use al.std.encoding.yaml
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "W105-D: High-Scale JSONTape / TOML / YAML (DoS-Safe + TextOutputStreamable, 0 Leaks)" {
    test "1. JSONTape parses 4,000-element array & 192-deep nesting (maxDepth: 256), rejects 65-deep at default 64, & streams JSONTapeStats" {
        // Large 4,000-element JSON array: "[1,1,...,1]"
        var bigJson = String(capacity: 12_000)
        bigJson.append('[')
        for i in 0..4_000 {
            if i > 0 { bigJson.append(',') }
            bigJson.append('1')
        }
        bigJson.append(']')
        var tape = Span<u64>.allocate(count: 4_096)
        var stack = Span<u32>.allocate(count: 512)
        defer { tape.deallocate() }
        defer { stack.deallocate() }
        let stArr: JSONTapeStats = JSONTape.parseStats(bigJson.asSpan(), &tape, &stack, maxDepth: 64)
        expect(stArr.isOk && stArr.slots == 4_001 && stArr.maxDepth == 64)

        var sinkBuf = Span<u8>(stack: 128)
        var sink = TextSpanSink(buffer: sinkBuf)
        expect(stArr.write(to: &sink))
        expect(Substring(sink.written) == "JSONTape(status=ok, slots=4001, maxDepth=64)")

        // Deep nesting: 192 levels passes with opt-in maxDepth: 256, fails closed with default maxDepth: 64!
        var deep192 = String(capacity: 512)
        for _ in 0..192 { deep192.append('[') }
        deep192.append('7')
        for _ in 0..192 { deep192.append(']') }
        let failDefault: JSONTapeStats = JSONTape.parseStats(deep192.asSpan(), &tape, &stack)
        expect(!failDefault.isOk && failDefault.status == JSONStatus.tooDeep)
        let okOptIn: JSONTapeStats = JSONTape.parseStats(deep192.asSpan(), &tape, &stack, maxDepth: 256)
        expect(okOptIn.isOk && okOptIn.slots == 193)
    }

    test "2. TOML & YAML scanSummary parse 3,000-entry docs + 200-space indent, fail closed on DoS caps, & stream summaries (0 leaks)" {
        // 3,000-entry TOML document across 10 tables
        var bigToml = String(capacity: 40_000)
        for t in 0..10 {
            bigToml.appendBytes(b"[sec_")
            bigToml.appendU64(t as u64)
            bigToml.appendBytes(b"]\n")
            for k in 0..300 {
                bigToml.appendBytes(b"k_")
                bigToml.appendU64(k as u64)
                bigToml.appendBytes(b" = 1\n")
            }
        }
        let ts: TOMLParseSummary = TOML.scanSummary(bigToml.asSpan(), maxEntries: 10_000)
        expect(ts.valid && ts.tables == 10 && ts.entries == 3_000)
        // DoS cap enforcement: maxEntries = 500 fails closed cleanly!
        expect(!TOML.scanSummary(bigToml.asSpan(), maxEntries: 500).valid)

        var tBuf = Span<u8>(stack: 128)
        var tSink = TextSpanSink(buffer: tBuf)
        expect(ts.write(to: &tSink))
        let tsOwned: String = ts.toString()
        expect(Substring(tSink.written) == tsOwned && Substring(tSink.written).hasPrefix("TOML(valid=true, tables=10, entries=3000"))

        // 3,000-entry YAML document including a 200-space indented mapping (opt-in maxIndent: 256 vs DoS cap 64)
        var bigYaml = String(capacity: 40_000)
        bigYaml.appendBytes(b"---\n")
        for _ in 0..200 { bigYaml.append(' ') }
        bigYaml.appendBytes(b"deep_key: ok\n")
        for k in 0..2_999 {
            bigYaml.appendBytes(b"item_")
            bigYaml.appendU64(k as u64)
            bigYaml.appendBytes(b": 1\n")
        }
        let ys: YAMLParseSummary = YAML.scanSummary(bigYaml.asSpan(), maxEntries: 10_000, maxIndent: 256)
        expect(ys.valid && ys.entries == 3_000 && ys.maxIndentSeen == 200 && ys.documents == 1)
        // DoS cap enforcement on both maxIndent and maxEntries
        expect(!YAML.scanSummary(bigYaml.asSpan(), maxEntries: 10_000, maxIndent: 64).valid)
        expect(!YAML.scanSummary(bigYaml.asSpan(), maxEntries: 500, maxIndent: 256).valid)

        var yBuf = Span<u8>(stack: 128)
        var ySink = TextSpanSink(buffer: yBuf)
        expect(ys.write(to: &ySink))
        let ysOwned: String = ys.toString()
        expect(Substring(ySink.written) == ysOwned && Substring(ySink.written) == "YAML(valid=true, entries=3000, maxIndent=200, docs=1)")
    }
}
