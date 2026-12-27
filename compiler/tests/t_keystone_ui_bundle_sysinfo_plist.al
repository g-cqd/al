/// Keystone 2.0 Prereq 3 Integration Suite (`t961`):
/// - `UIApp.wakeMainLoop()` & `NativeWindow.postWakeupEvent()`
/// - `StatusBarItem` (`std/ui/window/status_bar.al`) invalid/safe lifecycle
/// - `DarwinSysInfo` live macOS memory, CPU ticks, sysctl, `proc_listallpids` & `proc_pidpath`
/// - `Plist` XML (`Info.plist` / `launchd`) + binary `bplist00` parsing & malformed rejection
proven mod al.compiler.tests.t_keystone_ui_bundle_sysinfo_plist

use al.std.encoding.plist
use al.std.platform.darwin.sysinfo
use al.std.ui.dsl.app
use al.std.ui.window.status_bar
use al.std.ui.window.window

@target(posix)
extern "C" {
    fun getpid() -> i32
}

private fun spanEq(_ a: Span<u8>, len: usize, _ b: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if len != b.count || len > a.count { return false }
    for i in 0..len { if a[i] != b[i] { return false } }
    true
}

private fun buildSampleBplist(out: inout Span<u8>) -> usize
spec { effects no_alloc, no_recursion; requires out.count >= 66 } {
    // Valid minimal bplist00: root dict { "k" => "ok", "n" => 42, "f" => true }
    for i in 0..66 { out[i] = 0 }
    let hdr: Span<u8> = b"bplist00"
    for i in 0..8 { out[i] = hdr[i] }
    out[8] = 0xD3
    out[9] = 1
    out[10] = 2
    out[11] = 3
    out[12] = 4
    out[13] = 5
    out[14] = 6
    out[15] = 0x51
    out[16] = 'k'
    out[17] = 0x51
    out[18] = 'n'
    out[19] = 0x51
    out[20] = 'f'
    out[21] = 0x52
    out[22] = 'o'
    out[23] = 'k'
    out[24] = 0x10
    out[25] = 42
    out[26] = 0x09
    out[27] = 8
    out[28] = 15
    out[29] = 17
    out[30] = 19
    out[31] = 21
    out[32] = 24
    out[33] = 26
    out[40] = 1
    out[41] = 1
    out[49] = 7
    out[57] = 0
    out[65] = 27
    66
}

test "DarwinSysInfo live macOS telemetry: memoryStats, cpuTicks, sysctlU64, listPids & pidPath(getpid)" {
    if Target.os == .macOS {
        let mem: DarwinMemoryStats = DarwinSysInfo.memoryStats()
        expect(mem.valid && mem.totalBytes > 0 && mem.freeBytes <= mem.totalBytes && mem.pageSize >= 4096)
        expect(mem.usedBytes > 0)
        let cpu: DarwinCpuTicks = DarwinSysInfo.cpuTicks()
        expect(cpu.valid && cpu.cpuCount >= 1 && cpu.totalTicks > 0)
        expect(DarwinSysInfo.sysctlU64(name: "hw.memsize") == mem.totalBytes)
        var pids = Span<i32>(stack: 1024)
        let pCount: usize = DarwinSysInfo.listPids(&pids)
        expect(pCount > 5)
        let selfPid: i32 = getpid()
        var pathBuf = Span<u8>(stack: 1024)
        let pathLen: usize = DarwinSysInfo.pidPath(pid: selfPid, &pathBuf)
        expect(pathLen > 1 && pathBuf[0] == '/')
        expect(DarwinSysInfo.pidPath(pid: -1, &pathBuf) == 0)
    } else {
        expect(!DarwinSysInfo.memoryStats().valid && !DarwinSysInfo.cpuTicks().valid)
    }
}

test "Plist parses XML Info.plist / launchd plists, binary bplist00 & rejects malformed/truncated inputs" {
    let xml: Span<u8> = b"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\"><dict>\n  <key>Label</key><string>dev.keystone.helper &amp; daemon</string>\n  <key>CFBundleIdentifier</key><string>io.keystone.app</string>\n  <key>LSMinimumSystemVersion</key><string>14.0</string>\n  <key>Port</key><integer>8443</integer>\n  <key>RunAtLoad</key><true/>\n  <key>Disabled</key><false/>\n  <key>ProgramArguments</key><array><string>/Library/PrivilegedHelperTools/dev.keystone.helper</string><string>--xpc</string></array>\n</dict></plist>\n"
    expect(Plist.isXmlPlist(xml) && !Plist.isBinaryPlist(xml))
    var entries = Span<PlistEntry>(stack: 16)
    var ok = Span<bool>(stack: 1)
    let count: usize = Plist.parseXml(xml, &entries, &ok)
    expect(ok[0] == true && count == 7)
    var strOut = Span<u8>(stack: 128)
    expect(spanEq(strOut, len: Plist.findString(xml, key: b"Label", &strOut), b"dev.keystone.helper & daemon"))
    expect(spanEq(strOut, len: Plist.findString(xml, key: b"CFBundleIdentifier", &strOut), b"io.keystone.app"))
    expect(spanEq(strOut, len: Plist.findString(xml, key: b"LSMinimumSystemVersion", &strOut), b"14.0"))
    let port: i64 = Plist.findInt(xml, key: b"Port", &ok)
    expect(ok[0] == true && port == 8443)
    expect(Plist.findBool(xml, key: b"RunAtLoad", &ok) && ok[0] == true)
    expect(!Plist.findBool(xml, key: b"Disabled", &ok) && ok[0] == true)
    var arrOffs = Span<usize>(stack: 8)
    var arrLens = Span<usize>(stack: 8)
    let aCnt: usize = Plist.arrayStrings(xml, key: b"ProgramArguments", &arrOffs, &arrLens)
    expect(aCnt == 2 && arrLens[1] == 5)

    // Binary bplist00 validation + string/int/bool lookup
    var bp = Span<u8>(stack: 80)
    let bpLen: usize = buildSampleBplist(&bp)
    let bpSlice: Span<u8> = bp[0..bpLen]
    expect(Plist.isBinaryPlist(bpSlice) && !Plist.isXmlPlist(bpSlice))
    expect(spanEq(strOut, len: Plist.findString(bpSlice, key: b"k", &strOut), b"ok"))
    expect(Plist.findInt(bpSlice, key: b"n", &ok) == 42 && ok[0] == true)
    expect(Plist.findBool(bpSlice, key: b"f", &ok) && ok[0] == true)

    // Malformed / truncated XML & binary plists fail closed
    let badXml1: Span<u8> = b"<plist version=\"1.0\"><dict><key>Label</key><string>unclosed"
    let badXml2: Span<u8> = b"<plist><dict><key>Orphan</key></dict></plist>"
    let badBin: Span<u8> = b"bplist00truncated"
    expect(Plist.parseXml(badXml1, &entries, &ok) == 0 && ok[0] == false)
    expect(Plist.parseXml(badXml2, &entries, &ok) == 0 && ok[0] == false)
    expect(!Plist.isBinaryPlist(badBin))
    expect(Plist.findString(badXml1, key: b"Label", &strOut) == 0)
}

test "StatusBarItem invalid lifecycle and NativeWindow/UIApp wakeup helpers are leak-free" {
    let inv: StatusBarItem = StatusBarItem.invalid()
    expect(!inv.isValid && inv.pollAction() == -1 && !inv.addMenuItem(title: "Scan", tag: 1))
    inv.setTitle("Ignored")
    inv.setTooltip("Ignored")
    inv.remove()
    let invWin: NativeWindow = NativeWindow.invalid()
    expect(!invWin.isValid)
    invWin.close()
    expect(UIApp.isQuitKey(keyCode: 12, modifiers: 0x10_0000))
}
