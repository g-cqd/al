/// Wave 67 (`t963`) End-to-End Verification Suite:
/// 1. `al ffi bindgen --c-header` `typedef struct` emission: single-line structs (`{ pub var x: f32; pub var y: f32 }`),
///    multi-line HFA structs (`PairF32`, `Vec3F`, `Vec4F`, `PairF64`), pointer (`*T`) & `Span<T>` fields,
///    `static let`/`static var` exclusion (no bogus empty namespace structs), string-literal immunity, and deduplication;
/// 2. `FfiExportSynth` bare `@export` preservation so `DriverCapiStruct` lowers `@export("C")` HFA structs to exact
///    AAPCS64 hardware FP registers (`[2 x float]` / `s0..s1`, `[3 x float]` / `s0..s2`, `[4 x float]` / `s0..s3`,
///    `[2 x double]` / `d0..d1`), including value-struct params, struct-owned static exports, and zero-copy `Span<f32> -> PairF32`;
/// 3. Live strict C11 (`cc -std=c11 -Wpedantic -Wall -Wextra -Werror -O2`) header inclusion, linking, and execution!
proven mod compiler.tests.t_ffi_hfa_and_typedef_bindgen

use al.std.core.error
use al.std.io.file
use al.std.io.mmap
use al.std.process.command
use al.std.process.types
use compiler.emit.bindgen_emit
use compiler.emit.bindgen_lex
use compiler.emit.ffi_export_synth

private fun countOccurrences(_ hay: Span<u8>, len: usize, _ pat: Span<u8>) -> usize {
    if pat.count == 0 || pat.count > len || len > hay.count { return 0 }
    var cnt: usize = 0
    for i in 0..(len -% pat.count +% 1) {
        var ok = true
        for k in 0..pat.count { if hay[i +% k] != pat[k] { ok = false
            break } }
        if ok { cnt +%= 1 }
    }
    cnt
}

private fun runCmd(_ bin: Str, _ a1: Str, _ a2: Str, _ a3: Str, _ a4: Str, _ a5: Str, _ a6: Str, _ a7: Str) throws(ProcessError) -> bool
spec { effects io.process } {
    var cmd = Command(bin)
    if a1 != "" { cmd.arg(a1) }
    if a2 != "" { cmd.arg(a2) }
    if a3 != "" { cmd.arg(a3) }
    if a4 != "" { cmd.arg(a4) }
    if a5 != "" { cmd.arg(a5) }
    if a6 != "" { cmd.arg(a6) }
    if a7 != "" { cmd.arg(a7) }
    let out: ProcessOutput = try cmd.run()
    let ok: bool = out.succeeded && out.exitCode == 0
    out.release()
    cmd.release()
    ok
}

private fun resolveAlBin() -> Str spec { effects io.fs } {
    File.exists(path: "build/al") ? "build/al" : "al"
}

suite "Wave 67 t963: bindgen --c-header typedef struct + AAPCS64 HFA Value-Struct C11 ABI" {
    test "bindgen --c-header emits deduplicated typedef structs (single-line, pointers, Span, no static fields, string-safe)" {
        let src: Span<u8> = b"proven mod hfa_bindgen_demo\npub struct PairF32 { pub var x: f32; pub var y: f32 }\npub struct PairF32 { pub var x: f32; pub var y: f32 }\npub struct PairF64 {\n    pub var a: f64\n    pub var b: f64\n}\npub struct PtrBox {\n    pub static let kVer: u32 = 1\n    pub var data: *f32\n    pub var raw: *void\n    pub var bytes: Span<u8>\n    pub var len: usize\n    pub var flag: bool\n}\npub struct StaticHost {\n    pub static let kOnly: u32 = 9\n    @export(\"al_host_pair\")\n    pub static fun pair(_ x: f32, _ y: f32) -> PairF32 { PairF32(x: x, y: y) }\n}\n@export(\"C\")\npub fun makePair(_ x: f32, _ y: f32) -> PairF32 {\n    let s: Str = \"struct FakeInStr { pub var bad: i32 }\"\n    let _u: usize = s.count\n    PairF32(x: x, y: y)\n}\n@export(\"C\")\npub fun makePair64(_ a: f64, _ b: f64) -> PairF64 { PairF64(a: a, b: b) }\n@export(\"C\")\npub fun takePtr(_ p: PtrBox, _ out: *PairF32) -> usize { p.len }\n"
        var hdr = Span<u8>(heap: 8_192)
        defer { hdr.deallocate() }
        var pos = Span<usize>(stack: 1)
        let nFns: u32 = BindgenEmit.emitCHeader(src, &hdr, &pos)
        let hLen: usize = pos[0]
        expect(nFns == 4)
        // Single-line PairF32 emits BOTH fields and is deduplicated (count == 1):
        expect(countOccurrences(hdr, len: hLen, b"typedef struct PairF32 {") == 1)
        expect(BindgenLex.containsBytes(hdr, len: hLen, b"float x;\n    float y;"))
        // Multi-line PairF64 emitted cleanly:
        expect(BindgenLex.containsBytes(hdr, len: hLen, b"typedef struct PairF64 {\n    double a;\n    double b;\n} PairF64;"))
        // PtrBox emits pointer + Span + scalar fields and EXCLUDES static let kVer:
        expect(BindgenLex.containsBytes(hdr, len: hLen, b"float * data;") && BindgenLex.containsBytes(hdr, len: hLen, b"void * raw;"))
        expect(BindgenLex.containsBytes(hdr, len: hLen, b"al_span_u8 bytes;") && BindgenLex.containsBytes(hdr, len: hLen, b"bool flag;"))
        expect(!BindgenLex.containsBytes(hdr, len: hLen, b"kVer") && !BindgenLex.containsBytes(hdr, len: hLen, b"typedef struct StaticHost"))
        expect(!BindgenLex.containsBytes(hdr, len: hLen, b"FakeInStr") && !BindgenLex.containsBytes(hdr, len: hLen, b"void * *"))
        // Prototypes emitted AFTER typedef structs:
        expect(BindgenLex.containsBytes(hdr, len: hLen, b"PairF32 al_host_pair(float x, float y);"))
        expect(BindgenLex.containsBytes(hdr, len: hLen, b"PairF32 makePair(float x, float y);"))
        expect(BindgenLex.containsBytes(hdr, len: hLen, b"PairF64 makePair64(double a, double b);"))
        expect(BindgenLex.containsBytes(hdr, len: hLen, b"size_t takePtr(PtrBox p, PairF32 * out);"))
    }

    test "FfiExportSynth preserves bare @export marker for C-ABI struct shims while keeping containsExportAttr false" {
        let src: Span<u8> = b"proven mod hfa_synth\npub struct PairF32 { pub var x: f32; pub var y: f32 }\n@export(\"C\")\npub fun makePair(_ x: f32, _ y: f32) -> PairF32 { PairF32(x: x, y: y) }\n@export(\"C\")\npub fun minMax(_ xs: Span<f32>) -> PairF32 { PairF32(x: 0.0, y: 0.0) }\n"
        var out = Span<u8>(heap: 8_192)
        defer { out.deallocate() }
        let n: usize = FfiExportSynth.expandSource(src, &out)
        expect(n > src.count && !FfiExportSynth.containsExportAttr(out, off: 0, len: n))
        expect(countOccurrences(out, len: n, b"@export") == 2)
        expect(BindgenLex.containsBytes(out, len: n, b"@export\npub fun minMax("))
    }

    serialized throws test "live C11 (-std=c11 -Wpedantic -Wall -Wextra -Werror) links and runs AAPCS64 HFA structs in hardware FP regs" {
        let alSrc: Span<u8> = b"proven mod t963_kernel\npub struct PairF32 { pub var x: f32; pub var y: f32 }\npub struct Vec3F {\n    pub var x: f32\n    pub var y: f32\n    pub var z: f32\n}\npub struct Vec4F {\n    pub var x: f32\n    pub var y: f32\n    pub var z: f32\n    pub var w: f32\n}\npub struct PairF64 {\n    pub var a: f64\n    pub var b: f64\n}\npub struct PtrBox {\n    pub static let kVer: u32 = 1\n    pub var data: *f32\n    pub var len: usize\n}\npub struct StaticHost {\n    pub static let kOnly: u32 = 7\n    @export(\"al_host_pair\")\n    pub static fun pair(_ x: f32, _ y: f32) -> PairF32 { PairF32(x: x + 10.0, y: y + 20.0) }\n}\n@export(\"C\")\npub fun makePairF32(_ x: f32, _ y: f32) -> PairF32 { PairF32(x: x + 1.5, y: y - 2.25) }\n@export(\"C\")\npub fun makeVec3F(_ x: f32, _ y: f32, _ z: f32) -> Vec3F { Vec3F(x: x * 2.0, y: y * 3.0, z: z * 4.0) }\n@export(\"C\")\npub fun makeVec4F(_ x: f32, _ y: f32, _ z: f32, _ w: f32) -> Vec4F { Vec4F(x: x + 1.0, y: y + 2.0, z: z + 3.0, w: w + 4.0) }\n@export(\"C\")\npub fun makePairF64(_ a: f64, _ b: f64) -> PairF64 { PairF64(a: a * 2.5, b: b - 0.125) }\n@export(\"C\")\npub fun addPairF32(_ u: PairF32, _ v: PairF32) -> PairF32 { PairF32(x: u.x + v.x, y: u.y + v.y) }\n@export(\"C\")\npub fun minMaxF32(_ xs: Span<f32>) -> PairF32 {\n    if xs.count == 0 { return PairF32(x: 0.0, y: 0.0) }\n    var lo: f32 = xs[0]\n    var hi: f32 = xs[0]\n    for i in 1..xs.count {\n        if xs[i] < lo { lo = xs[i] }\n        if xs[i] > hi { hi = xs[i] }\n    }\n    PairF32(x: lo, y: hi)\n}\n@export(\"C\")\npub fun ptrBoxLen(_ p: PtrBox) -> usize { p.len }\n"
        var hdr = Span<u8>(heap: 8_192)
        defer { hdr.deallocate() }
        var hPos = Span<usize>(stack: 1)
        expect(BindgenEmit.emitCHeader(alSrc, &hdr, &hPos) == 8)
        expect(MappedWeightFile.writeRawFile("/tmp/t963_kernel.al", alSrc))
        expect(MappedWeightFile.writeRawFile("/tmp/t963_kernel.h", hdr[0..hPos[0]]))
        let cSrc: Span<u8> = b"#include \"/tmp/t963_kernel.h\"\n#include <math.h>\nint main(void) {\n    PairF32 p2 = makePairF32(3.0f, 5.0f);\n    if (fabsf(p2.x - 4.5f) > 1e-6f || fabsf(p2.y - 2.75f) > 1e-6f) return 1;\n    Vec3F v3 = makeVec3F(1.5f, 2.5f, 3.5f);\n    if (fabsf(v3.x - 3.0f) > 1e-6f || fabsf(v3.y - 7.5f) > 1e-6f || fabsf(v3.z - 14.0f) > 1e-6f) return 2;\n    Vec4F v4 = makeVec4F(10.0f, 20.0f, 30.0f, 40.0f);\n    if (fabsf(v4.x - 11.0f) > 1e-6f || fabsf(v4.y - 22.0f) > 1e-6f || fabsf(v4.z - 33.0f) > 1e-6f || fabsf(v4.w - 44.0f) > 1e-6f) return 3;\n    PairF64 p64 = makePairF64(4.0, 1.5);\n    if (fabs(p64.a - 10.0) > 1e-12 || fabs(p64.b - 1.375) > 1e-12) return 4;\n    PairF32 hp = al_host_pair(1.25f, 2.5f);\n    if (fabsf(hp.x - 11.25f) > 1e-6f || fabsf(hp.y - 22.5f) > 1e-6f) return 5;\n    PairF32 ap = addPairF32((PairF32){1.5f, 2.5f}, (PairF32){3.25f, 4.75f});\n    if (fabsf(ap.x - 4.75f) > 1e-6f || fabsf(ap.y - 7.25f) > 1e-6f) return 6;\n    float vals[4] = { 3.5f, -1.25f, 9.75f, 2.0f };\n    PairF32 mm = minMaxF32(vals, 4);\n    if (fabsf(mm.x - (-1.25f)) > 1e-6f || fabsf(mm.y - 9.75f) > 1e-6f) return 7;\n    PtrBox pb = { vals, 42 };\n    if (ptrBoxLen(pb) != 42) return 8;\n    return 0;\n}\n"
        expect(MappedWeightFile.writeRawFile("/tmp/t963_caller.c", cSrc))
        let alBin: Str = resolveAlBin()
        expect(try runCmd(alBin, "build", "--auto", "--emit=obj", "-O2", "/tmp/t963_kernel.al", "-o", "/tmp/t963_kernel.o"))
        var cc = Command("cc")
        cc.arg("-std=c11")
        cc.arg("-Wpedantic")
        cc.arg("-Wall")
        cc.arg("-Wextra")
        cc.arg("-Werror")
        cc.arg("-O2")
        cc.arg("/tmp/t963_caller.c")
        cc.arg("/tmp/t963_kernel.o")
        cc.arg("-o")
        cc.arg("/tmp/t963_caller_bin")
        let ccOut: ProcessOutput = try cc.run()
        let ccOk: bool = ccOut.succeeded && ccOut.exitCode == 0
        ccOut.release()
        cc.release()
        expect(ccOk)
        expect(try runCmd("/tmp/t963_caller_bin", "", "", "", "", "", "", ""))
        let _r0: bool = MappedWeightFile.removeFile("/tmp/t963_kernel.al")
        let _r1: bool = MappedWeightFile.removeFile("/tmp/t963_kernel.h")
        let _r2: bool = MappedWeightFile.removeFile("/tmp/t963_kernel.o")
        let _r3: bool = MappedWeightFile.removeFile("/tmp/t963_caller.c")
        let _r4: bool = MappedWeightFile.removeFile("/tmp/t963_caller_bin")
    }
}
