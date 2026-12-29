/// End-to-End Cross-Platform Regression Suite — `BSOTA-56 W96-C` (`t1128`):
/// `TextOutputStreamable` (`TextSpanSink` 0-alloc & owned `String` byte-for-byte parity) on
/// `std/platform/gpu/{device,metal}.al` and `std/meta/macro_vm.al` (`0` leaks, macOS + Linux + Wasm).
proven mod compiler.tests.t_bsota56_gpu_meta_stream

use al.std.meta.macro_vm
use al.std.platform.gpu.device
use al.std.platform.gpu.metal
use al.std.text.string
use al.std.text.text_stream

test "t1128 #1: MetalError & MetalBufferDescriptor TextOutputStreamable parity (0 leaks)" {
    let err: MetalError = .shaderCompileFailed
    var b1 = Span<u8>(stack: 48)
    var s1 = TextSpanSink(buffer: b1)
    expect(err.write(to: &s1) && s1.written == b"shaderCompileFailed" && err.toString().utf8 == s1.written)

    let desc: MetalBufferDescriptor = MetalBufferDescriptor.shared(bytes: 100)
    expect(desc.alignedBytes == 16_384 && desc.sharedStorage)
    var b2 = Span<u8>(stack: 96)
    var s2 = TextSpanSink(buffer: b2)
    expect(desc.write(to: &s2))
    expect(s2.written == b"MetalBufferDescriptor(bytes=100, aligned=16384, shared=true)")
    expect(desc.toString().utf8 == s2.written)
}

test "t1128 #2: DispatchGrid & CPUReferenceDevice TextOutputStreamable parity (0 leaks)" {
    let g1d: DispatchGrid = DispatchGrid.for1D(elements: 1000)
    expect(g1d.threadsX == 256 && g1d.groupsX == 4 && g1d.totalThreads == 1024)
    var b1 = Span<u8>(stack: 80)
    var s1 = TextSpanSink(buffer: b1)
    expect(g1d.write(to: &s1))
    expect(s1.written == b"DispatchGrid(groups=4x1, threads=256x1)" && g1d.toString().utf8 == s1.written)

    let g2d: DispatchGrid = DispatchGrid.for2D(cols: 64, rows: 32, tile: 16)
    expect(g2d.toString().utf8 == b"DispatchGrid(groups=4x2, threads=16x16)" && g2d.totalThreads == 2048)

    var cpu = CPUReferenceDevice()
    _ = cpu.recordDispatch()
    _ = cpu.recordDispatch()
    var b2 = Span<u8>(stack: 64)
    var s2 = TextSpanSink(buffer: b2)
    expect(cpu.write(to: &s2))
    expect(s2.written == b"CPUReferenceDevice(dispatches=2, page=128)" && cpu.toString().utf8 == s2.written)
}

test "t1128 #3: MacroSandboxVM evaluate & MacroEvalResult TextOutputStreamable across ok/trapped/fuelExhausted (0 leaks)" {
    let prog: Span<u64> = [
        MacroSandboxVM.opLoadArg, 0,
        MacroSandboxVM.opPush, 2,
        MacroSandboxVM.opMul,
        MacroSandboxVM.opRet
    ]
    let args: Span<i64> = [21]
    let okRes: MacroEvalResult = MacroSandboxVM.evaluate(prog, codeLen: prog.count, args, argCount: 1, maxSteps: 32)
    expect(okRes.isOk && okRes.value == 42 && okRes.stepsUsed == 4)

    var b1 = Span<u8>(stack: 96)
    var s1 = TextSpanSink(buffer: b1)
    expect(okRes.write(to: &s1))
    expect(s1.written == b"MacroEvalResult(status=ok, value=42, steps=4/32)" && okRes.toString().utf8 == s1.written)

    let bomb: Span<u64> = [MacroSandboxVM.opJmp, 0]
    let fuelRes: MacroEvalResult = MacroSandboxVM.evaluate(bomb, codeLen: 2, args, argCount: 1, maxSteps: 16)
    expect(fuelRes.status == MacroEvalStatus.fuelExhausted)
    expect(fuelRes.toString().utf8 == b"MacroEvalResult(status=fuelExhausted, value=0, steps=16/16)")

    let div0: Span<u64> = [MacroSandboxVM.opPush, 10, MacroSandboxVM.opPush, 0, MacroSandboxVM.opDiv, MacroSandboxVM.opRet]
    let trapRes: MacroEvalResult = MacroSandboxVM.evaluate(div0, codeLen: 6, args, argCount: 1, maxSteps: 32)
    expect(trapRes.status == MacroEvalStatus.trapped && trapRes.toString().utf8 == b"MacroEvalResult(status=trapped, value=0, steps=3/32)")
}
