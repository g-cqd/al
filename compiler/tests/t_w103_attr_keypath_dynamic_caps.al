/// End-to-End Regression Suite — Wave 103 (`v0.103.0`, `t1163`):
/// Raised 4x–8x Capacities Across `DynamicSynth`, `AttrSynth`, `KeyPathTlsSynth`, & `OptionSetSynth`:
/// 1. 48-case `CaseIterable, RawRepresentable` enum + 300-case `AttrSynth.synthesizeModule` capacity check (`> 256` old cap!).
/// 2. 40-bit `OptionSet` (`WideCaps40`) exercising bits `0..39`, hardware `popcount`/`tzcnt`/BLSR, & CT-6 predicates.
/// 3. Long-named `\VeryLongEnterpriseConfigurationNamespaceRecordType.veryLongEnterpriseMetricCounterFieldName`
///    KeyPath read/write + 48 distinct KeyPaths in `KeyPathTlsSynth.expandSource` (`> 32` old cap!).
/// 4. `@dynamicMemberLookup` + `@dynamicCallable` struct with a long header (`> 140` bytes before `{`, exceeding old `limit 128`).
proven mod compiler.tests.t_w103_attr_keypath_dynamic_caps

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream
use compiler.emit.attr_synth
use compiler.emit.keypath_tls_synth

pub enum Opcode48: CaseIterable, RawRepresentable, Equatable, Sendable {
    case c00 = 100
    case c01 = 101
    case c02 = 102
    case c03 = 103
    case c04 = 104
    case c05 = 105
    case c06 = 106
    case c07 = 107
    case c08 = 108
    case c09 = 109
    case c10 = 110
    case c11 = 111
    case c12 = 112
    case c13 = 113
    case c14 = 114
    case c15 = 115
    case c16 = 116
    case c17 = 117
    case c18 = 118
    case c19 = 119
    case c20 = 120
    case c21 = 121
    case c22 = 122
    case c23 = 123
    case c24 = 124
    case c25 = 125
    case c26 = 126
    case c27 = 127
    case c28 = 128
    case c29 = 129
    case c30 = 130
    case c31 = 131
    case c32 = 132
    case c33 = 133
    case c34 = 134
    case c35 = 135
    case c36 = 136
    case c37 = 137
    case c38 = 138
    case c39 = 139
    case c40 = 140
    case c41 = 141
    case c42 = 142
    case c43 = 143
    case c44 = 144
    case c45 = 145
    case c46 = 146
    case c47 = 147
}

pub struct WideCaps40: OptionSet, Equatable, Hashable, Sendable {
    pub let rawValue: u64
    pub static fun bit(_ idx: u64) -> WideCaps40 { WideCaps40(rawValue: (1 as u64) << idx) }
    pub static var all40: WideCaps40 { WideCaps40(rawValue: ((1 as u64) << 40) -% 1) }
}

pub struct VeryLongEnterpriseConfigurationNamespaceRecordType: Sendable {
    pub var veryLongEnterpriseMetricCounterFieldName: i64
    pub var secondaryValue: i64
}

pub protocol ExtraDynamicMarkerProtocolOne {}
pub protocol ExtraDynamicMarkerProtocolTwo {}
pub protocol ExtraDynamicMarkerProtocolThree {}
pub protocol ExtraDynamicMarkerProtocolFour {}

@dynamicMemberLookup
@dynamicCallable
pub struct LongHeaderDynamicProxy: Equatable, Hashable, Sendable, ExtraDynamicMarkerProtocolOne, ExtraDynamicMarkerProtocolTwo, ExtraDynamicMarkerProtocolThree, ExtraDynamicMarkerProtocolFour {
    pub let base: i64
    pub fun dynamicMember(_ name: Str) -> i64 {
        let p = name as *u8
        self.base +% (unsafe { p[0] } as i64)
    }
    pub fun dynamicallyCall(withArguments args: Span<i64>) -> i64 {
        var acc: i64 = self.base
        for i in 0..args.count { acc +%= args[i] }
        acc
    }
}

test "t1163 #1: 48-case CaseIterable/RawRepresentable enum & 300-case AttrSynth capacity (>256 cap, 0 leaks)" {
    expect(Opcode48.allCases.count == 48)
    expect(Opcode48.allCases[0] == .c00 && Opcode48.allCases[47] == .c47)
    expect(Opcode48.c00.rawValue == 100 && Opcode48.c47.rawValue == 147)
    let r47: Opcode48? = Opcode48(rawValue: 147)
    let rBad: Opcode48? = Opcode48(rawValue: 999)
    expect(r47 != nil && rBad == nil)
    if let v = r47 { expect(v == .c47) } else { expect(false) }

    // Direct 300-case AttrSynth test proving cOffs/cLens/cVals cap > 256 (now 512!)
    var bigEnum = String(capacity: 8192)
    bigEnum.appendBytes(b"pub enum Big300: CaseIterable, RawRepresentable {\n")
    for i in 0..300 {
        bigEnum.appendBytes(b"    case k")
        _ = TextStreamFmt.writeU64(to: &bigEnum, i as u64)
        bigEnum.appendBytes(b" = ")
        _ = TextStreamFmt.writeU64(to: &bigEnum, (1000 +% i) as u64)
        bigEnum.appendBytes(b"\n")
    }
    bigEnum.appendBytes(b"}\n")
    var out = Span<u8>(heap: 65_536)
    var pos = Span<usize>(stack: 1)
    defer { out.deallocate() }
    AttrSynth.synthesizeModule(bigEnum.utf8, &out, &pos)
    expect(pos[0] > 8000)
}

test "t1163 #2: 40-bit OptionSet exercises bits 0..39, popcount, BLSR popLowestBit & CT-6 predicates (0 leaks)" {
    var set = WideCaps40(rawValue: 0)
    expect(set.isEmpty && set.count == 0)
    let b0: WideCaps40 = WideCaps40.bit(0)
    let b19: WideCaps40 = WideCaps40.bit(19)
    let b39: WideCaps40 = WideCaps40.bit(39)
    _ = set.insert(b0)
    _ = set.insert(b19)
    _ = set.insert(b39)
    expect(set.count == 3 && set.contains(b39) && set.ctContains(b39) == 1 && !set.hasUnknownBits(allowed: WideCaps40.all40))
    expect(set.lowestBitIndex == 0)
    expect(set.popLowestBit() == b0 && set.lowestBitIndex == 19)
    expect(set.popLowestBit() == b19 && set.lowestBitIndex == 39)
    expect(set.popLowestBit() == b39 && set.isEmpty)
    expect(WideCaps40.all40.count == 40)
}

test "t1163 #3: Long-named KeyPath + 48-KeyPath capacity (>32 cap) & long-header @dynamicMemberLookup (0 leaks)" {
    let kp = \VeryLongEnterpriseConfigurationNamespaceRecordType.veryLongEnterpriseMetricCounterFieldName
    var rec = VeryLongEnterpriseConfigurationNamespaceRecordType(veryLongEnterpriseMetricCounterFieldName: 100, secondaryValue: 7)
    expect(rec[keyPath: kp] == 100)
    rec[keyPath: kp] = 250
    expect(rec[keyPath: kp] == 250 && rec[keyPath: \.secondaryValue] == 7)

    // Direct 48-KeyPath capacity test proving kpMeta cap > 32 (now 128!)
    var kpSrc = String(capacity: 4096)
    kpSrc.appendBytes(b"mod m\npub struct BigKp {\n")
    for i in 0..48 {
        kpSrc.appendBytes(b"    pub var f")
        _ = TextStreamFmt.writeU64(to: &kpSrc, i as u64)
        kpSrc.appendBytes(b": i64\n")
    }
    kpSrc.appendBytes(b"}\npub fun f() -> i64 {\n")
    for i in 0..48 {
        kpSrc.appendBytes(b"    let k")
        _ = TextStreamFmt.writeU64(to: &kpSrc, i as u64)
        kpSrc.appendBytes(b" = \\BigKp.f")
        _ = TextStreamFmt.writeU64(to: &kpSrc, i as u64)
        kpSrc.appendBytes(b"\n")
    }
    kpSrc.appendBytes(b"    0\n}\n")
    var kpOut = Span<u8>(heap: 32_768)
    defer { kpOut.deallocate() }
    let kpN: usize = KeyPathTlsSynth.expandSource(kpSrc.utf8, &kpOut)
    expect(kpN > 4000)

    // Long-header (>140 bytes before '{') @dynamicMemberLookup + @dynamicCallable struct works end-to-end!
    let proxy = LongHeaderDynamicProxy(base: 10)
    expect(proxy.alpha == (10 +% ('a' as i64)))
    expect(proxy(5, 7, 8) == 30)
}
