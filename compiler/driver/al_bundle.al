/// `al bundle` & `al release` Packaging & Distribution Driver (`compiler.driver.al_bundle`).
///
/// Produces production artifacts directly from `al.toml` (or an explicit entry `.al`):
/// `--static-lib`, `--shared-lib`, `--xcframework [--spm]`, `--wasm`, `--app [--sign <id>]` (`[bundle.macos]`), `--tarball`.
mod compiler.driver.al_bundle

use compiler.driver.al_doctor
use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_project
use compiler.emit.bindgen_emit
use compiler.emit.wit_component

/// Production artifact packager for static/shared libs, XCFrameworks, WASM components, macOS `.app`s, and tarballs.
pub struct DriverBundle {
    private static fun appendCStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let p = s as *u8
        var i: usize = 0
        while p[i] != 0 limit 16_384 {
            if pos[0] +% 1 < out.count { out[pos[0]] = p[i]
                pos[0] +%= 1 }
            i +%= 1
        }
        if pos[0] < out.count { out[pos[0]] = 0 }
    }
    private static fun appendXmlEscaped(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let p = s as *u8
        var i: usize = 0
        while p[i] != 0 limit 2048 {
            let b: u8 = p[i]
            if b == '&' || b == '<' || b == '>' || b == '"' {
                DriverBundle.appendCStr(b == '&' ? "&amp;" : (b == '<' ? "&lt;" : (b == '>' ? "&gt;" : "&quot;")), &out, &pos)
            } else if pos[0] +% 1 < out.count { out[pos[0]] = b
                pos[0] +%= 1 }
            i +%= 1
        }
        if pos[0] < out.count { out[pos[0]] = 0 }
    }
    private static fun append3(_ a: Str, _ b: Str, _ c: Str, out: inout Span<u8>, pos: inout Span<usize>) { DriverBundle.appendCStr(a, &out, &pos)
        DriverBundle.appendCStr(b, &out, &pos)
        DriverBundle.appendCStr(c, &out, &pos) }
    private static fun join4(_ a: Str, _ b: Str, _ c: Str, _ d: Str, dst: inout Span<u8>) -> Str { var pos = Span<usize>(stack: 1)
        DriverBundle.append3(a, b, c, &dst, &pos)
        DriverBundle.appendCStr(d, &dst, &pos)
        dst.ptr }
    private static fun argSlot(_ s: Str) -> u64 { DriverFS.strLength(s) > 0 ? (s as u64) : 0 }
    private static fun runTool(_ exe: Str, _ a1: Str, _ a2: Str, _ a3: Str, _ a4: Str, _ a5: Str, _ a6: Str, _ a7: Str, _ a8: Str, _ a9: Str) -> i32 {
        var args = Span<u64>(stack: 12)
        args[0] = exe as u64
        args[1] = DriverBundle.argSlot(a1)
        args[2] = DriverBundle.argSlot(a2)
        args[3] = DriverBundle.argSlot(a3)
        args[4] = DriverBundle.argSlot(a4)
        args[5] = DriverBundle.argSlot(a5)
        args[6] = DriverBundle.argSlot(a6)
        args[7] = DriverBundle.argSlot(a7)
        args[8] = DriverBundle.argSlot(a8)
        args[9] = DriverBundle.argSlot(a9)
        DriverLlvmLink.spawnAndWait(exe, args)
    }
    private static fun runTool3(_ exe: Str, _ a1: Str, _ a2: Str, _ a3: Str) -> i32 { DriverBundle.runTool(exe, a1, a2, a3, "", "", "", "", "", "") }
    private static fun mkdirP(_ dir: Str) -> i32 { DriverBundle.runTool3("/bin/mkdir", "-p", "--", dir) }
    private static fun rmRf(_ path: Str) { let _r: i32 = DriverBundle.runTool3("/bin/rm", "-rf", "--", path) }
    private static fun print3(_ a: Str, _ b: Str, _ c: Str) { DriverFS.printStr(a)
        DriverFS.printStr(b)
        DriverFS.printStr(c) }
    private static fun putXcfLib(xArgs: inout Span<u64>, at: usize, _ lib: Str, _ inc: Str) { xArgs[at] = "-library" as u64
        xArgs[at +% 1] = lib as u64
        xArgs[at +% 2] = "-headers" as u64
        xArgs[at +% 3] = inc as u64 }
    private static fun cIdentByte(_ c: u8) -> u8 { ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_') ? c : '_' }
    private static fun makeCIdent(_ s: Str, out: inout Span<u8>) -> Str {
        let p: *u8 = s
        let len: usize = DriverFS.strLength(s)
        var pos: usize = 0
        if len > 0 && p[0] >= '0' && p[0] <= '9' && pos +% 1 < out.count { out[pos] = '_'
            pos +%= 1 }
        for i in 0..len { if pos +% 1 >= out.count { break }
            out[pos] = DriverBundle.cIdentByte(p[i])
            pos +%= 1 }
        if pos < out.count { out[pos] = 0 }
        out.ptr
    }
    private static fun emitHeaderAndModulemap(_ selfBin: Str, _ entry: Str, _ incDir: Str, _ name: Str) -> i32 {
        guard DriverBundle.mkdirP(incDir) == 0 else { return 1 }
        var pBuf = Span<u8>(stack: 1024)
        var modId = Span<u8>(stack: 256)
        var mmBuf = Span<u8>(stack: 2048)
        var mp = Span<usize>(stack: 1)
        let hdr: Str = DriverBundle.join4(incDir, "/", name, ".h", &pBuf)
        guard DriverBundle.runTool(selfBin, "ffi", "bindgen", "--c-header", entry, "-o", hdr, "", "", "") == 0 else { return 1 }
        DriverBundle.append3("module ", DriverBundle.makeCIdent(name, &modId), " {\n    header \"", &mmBuf, &mp)
        DriverBundle.append3(name, ".h\"\n    export *\n}\n", "", &mmBuf, &mp)
        DriverFS.writeFile(DriverBundle.join4(incDir, "/module.modulemap", "", "", &pBuf), mmBuf, byteCount: mp[0]) ? 0 : 1
    }
    private static fun bundleLib(_ selfBin: Str, _ entry: Str, _ name: Str, _ outDir: Str, shared: bool) -> i32 {
        guard DriverBundle.mkdirP(outDir) == 0 else { return 1 }
        var objB = Span<u8>(stack: 1024)
        var libB = Span<u8>(stack: 1024)
        var incB = Span<u8>(stack: 1024)
        let incP: Str = DriverBundle.join4(outDir, "/include", "", "", &incB)
        let libP: Str = DriverBundle.join4(outDir, "/lib", name, shared ? (Target.os == .linux ? ".so" : ".dylib") : ".a", &libB)
        if shared {
            guard DriverBundle.runTool(selfBin, "build", "-O3", "--auto", "--shared", "-o", libP, entry, "", "") == 0 else { return 2 }
        } else {
            let objP: Str = DriverBundle.join4(outDir, "/.al_tmp_", name, ".o", &objB)
            guard DriverBundle.runTool(selfBin, "build", "--emit=obj", "-O3", "--auto", "-o", objP, entry, "", "") == 0 else { return 2 }
            DriverBundle.rmRf(libP)
            let arRc: i32 = DriverBundle.runTool3("/usr/bin/ar", "rcs", libP, objP)
            DriverBundle.rmRf(objP)
            guard arRc == 0 else { return 3 }
        }
        guard DriverBundle.emitHeaderAndModulemap(selfBin, entry, incP, name) == 0 else { return 4 }
        DriverBundle.print3(shared ? "al bundle (--shared-lib): " : "al bundle (--static-lib): ", libP, "\n")
        0
    }
    private static fun buildArchArchive(_ selfBin: Str, _ target: Str, _ entry: Str, _ stageDir: Str, _ sliceTag: Str, libOut: inout Span<u8>) -> i32 {
        var objB = Span<u8>(stack: 1024)
        let objP: Str = DriverBundle.join4(stageDir, "/", sliceTag, ".o", &objB)
        let libP: Str = DriverBundle.join4(stageDir, "/", sliceTag, ".a", &libOut)
        guard DriverBundle.runTool(selfBin, "build", "--emit=obj", "-O3", "--auto", "--target", target, "-o", objP, entry) == 0 else { return 2 }
        DriverBundle.rmRf(libP)
        let rc: i32 = DriverBundle.runTool3("/usr/bin/ar", "rcs", libP, objP)
        DriverBundle.rmRf(objP)
        rc
    }

    /// Emits a ready-to-import Swift 6 `Package.swift` wrapping `<name>.xcframework` + deduplicated Swift bridge target.
    pub static fun emitSpmManifest(_ name: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        var modId = Span<u8>(stack: 256)
        let m: Str = DriverBundle.makeCIdent(name, &modId)
        DriverBundle.append3("// swift-tools-version: 6.0\n// Auto-generated by al bundle --xcframework --spm\nimport PackageDescription\n\nlet package = Package(\n    name: \"", m, "\",\n    platforms: [.macOS(.v13), .iOS(.v16)],\n    products: [\n        .library(name: \"", &out, &pos)
        DriverBundle.append3(m, "Swift\", targets: [\"", m, &out, &pos)
        DriverBundle.append3("Swift\"])\n    ],\n    targets: [\n        .binaryTarget(name: \"", m, "\", path: \"", &out, &pos)
        DriverBundle.append3(name, ".xcframework\"),\n        .target(name: \"", m, &out, &pos)
        DriverBundle.append3("Swift\", dependencies: [\"", m, "\"], path: \"Sources/", &out, &pos)
        DriverBundle.append3(m, "Swift\")\n    ]\n)\n", "", &out, &pos)
    }
    private static fun emitSpmFiles(_ entry: Str, _ name: Str, _ outDir: Str) -> i32 {
        var modId = Span<u8>(stack: 256)
        let m: Str = DriverBundle.makeCIdent(name, &modId)
        var swDir = Span<u8>(stack: 1024)
        var fileP = Span<u8>(stack: 1024)
        let swDirS: Str = DriverBundle.join4(outDir, "/Sources/", m, "Swift", &swDir)
        guard DriverBundle.mkdirP(swDirS) == 0 else { return 1 }
        var buf = Span<u8>(heap: 16_384)
        defer { buf.deallocate() }
        var pos = Span<usize>(stack: 1)
        DriverBundle.emitSpmManifest(name, &buf, &pos)
        guard DriverFS.writeFile(DriverBundle.join4(outDir, "/Package.swift", "", "", &fileP), buf, byteCount: pos[0]) else { return 4 }
        pos[0] = 0
        BindgenEmit.emitSwiftRuntime(&buf, &pos)
        guard DriverFS.writeFile(DriverBundle.join4(swDirS, "/AlRuntime.swift", "", "", &fileP), buf, byteCount: pos[0]) else { return 4 }
        var src = Span<u8>(heap: 1_048_576)
        var swBuf = Span<u8>(heap: 1_048_576)
        defer { src.deallocate() }
        defer { swBuf.deallocate() }
        let nBytes: usize = DriverFS.readFileInto(entry, &src, at: 0)
        guard nBytes != 0xFFFF_FFFF && nBytes > 0 else { return 4 }
        var swPos = Span<usize>(stack: 1)
        DriverBundle.append3("import ", m, "\n", &swBuf, &swPos)
        let _nf: u32 = BindgenEmit.emitSwiftBridgeWithOptions(src[0..nBytes], includeRuntime: false, &swBuf, &swPos)
        DriverFS.writeFile(DriverBundle.join4(swDirS, "/", m, "Swift.swift", &fileP), swBuf, byteCount: swPos[0]) ? 0 : 4
    }
    private static fun bundleXcframework(_ selfBin: Str, _ entry: Str, _ name: Str, _ outDir: Str, withSpm: bool) -> i32 {
        guard DriverBundle.mkdirP(outDir) == 0 else { return 1 }
        var stageB = Span<u8>(stack: 1024)
        var incB = Span<u8>(stack: 1024)
        var macLib = Span<u8>(stack: 1024)
        var iosLib = Span<u8>(stack: 1024)
        var simLib = Span<u8>(stack: 1024)
        var catLib = Span<u8>(stack: 1024)
        var xcfB = Span<u8>(stack: 1024)
        let stageP: Str = DriverBundle.join4(outDir, "/.al_xcf_stage", "", "", &stageB)
        let incP: Str = DriverBundle.join4(stageP, "/include", "", "", &incB)
        DriverBundle.rmRf(stageP)
        guard DriverBundle.emitHeaderAndModulemap(selfBin, entry, incP, name) == 0 else { DriverBundle.rmRf(stageP)
            return 4 }
        let okA: bool = DriverBundle.buildArchArchive(selfBin, "arm64", entry, stageP, "macos", &macLib) == 0
            && DriverBundle.buildArchArchive(selfBin, "arm64-ios", entry, stageP, "ios", &iosLib) == 0
            && DriverBundle.buildArchArchive(selfBin, "arm64-iossim", entry, stageP, "iossim", &simLib) == 0
            && DriverBundle.buildArchArchive(selfBin, "arm64-maccatalyst", entry, stageP, "maccatalyst", &catLib) == 0
        guard okA else { DriverBundle.rmRf(stageP)
            return 2 }
        let xcfP: Str = DriverBundle.join4(outDir, "/", name, ".xcframework", &xcfB)
        DriverBundle.rmRf(xcfP)
        var xArgs = Span<u64>(stack: 22)
        xArgs[0] = "/usr/bin/xcodebuild" as u64
        xArgs[1] = "-create-xcframework" as u64
        DriverBundle.putXcfLib(&xArgs, at: 2, macLib.ptr, incP)
        DriverBundle.putXcfLib(&xArgs, at: 6, iosLib.ptr, incP)
        DriverBundle.putXcfLib(&xArgs, at: 10, simLib.ptr, incP)
        DriverBundle.putXcfLib(&xArgs, at: 14, catLib.ptr, incP)
        xArgs[18] = "-output" as u64
        xArgs[19] = xcfP as u64
        let xRc: i32 = DriverLlvmLink.spawnAndWait("/usr/bin/xcodebuild", xArgs)
        DriverBundle.rmRf(stageP)
        guard xRc == 0 && (!withSpm || DriverBundle.emitSpmFiles(entry, name, outDir) == 0) else { return xRc != 0 ? 5 : 4 }
        DriverBundle.print3(withSpm ? "al bundle (--xcframework --spm): " : "al bundle (--xcframework): ", xcfP, "\n")
        0
    }
    private static fun skipHorizWs(_ s: Span<u8>, from: usize) -> usize { var p: usize = from
        while p < s.count && (s[p] == ' ' || s[p] == '\t') limit s.count { p +%= 1 }
        p }
    private static fun nextLine(_ s: Span<u8>, from: usize) -> usize { var p: usize = from
        while p < s.count && s[p] != '\n' limit s.count { p +%= 1 }
        p < s.count ? (p +% 1) : s.count }
    private static fun lineMatchesAt(_ toml: Span<u8>, pos: usize, _ pat: Str) -> bool { let len: usize = DriverFS.strLength(pat)
        let p: *u8 = pat
        if pos +% len > toml.count { return false }
        for i in 0..len { if toml[pos +% i] != p[i] { return false } }
        true }
    private static fun findMacosKeyValStart(_ toml: Span<u8>, _ key: Str) -> usize {
        let kLen: usize = DriverFS.strLength(key)
        var i: usize = 0
        var inSec = false
        while i < toml.count limit toml.count {
            let s: usize = DriverBundle.skipHorizWs(toml, from: i)
            let nxt: usize = DriverBundle.nextLine(toml, from: s)
            if s < toml.count && toml[s] == '[' { inSec = DriverBundle.lineMatchesAt(toml, pos: s, "[bundle.macos]") }
            else if inSec && DriverBundle.lineMatchesAt(toml, pos: s, key) {
                let eq: usize = DriverBundle.skipHorizWs(toml, from: s +% kLen)
                if eq < toml.count && toml[eq] == '=' { return DriverBundle.skipHorizWs(toml, from: eq +% 1) }
            }
            i = nxt
        }
        toml.count
    }
    private static fun copyQuotedInto(_ toml: Span<u8>, from: usize, out: inout Span<u8>, base: usize, cap: usize, endPos: inout Span<usize>) -> usize {
        var p: usize = from
        var w: usize = 0
        while p < toml.count && toml[p] != '"' && toml[p] != '\n' && w +% 1 < cap && base +% w +% 1 < out.count limit toml.count {
            out[base +% w] = toml[p]
            w +%= 1
            p +%= 1
        }
        if base +% w < out.count { out[base +% w] = 0 }
        endPos[0] = (p < toml.count && toml[p] == '"') ? (p +% 1) : p
        w
    }

    /// Reads a string value for `key` from `[bundle.macos]` inside `toml` into NUL-terminated `out`.
    pub static fun readMacosKey(_ toml: Span<u8>, _ key: Str, out: inout Span<u8>) -> usize {
        if out.count > 0 { out[0] = 0 }
        let p: usize = DriverBundle.findMacosKeyValStart(toml, key)
        if p >= toml.count || toml[p] != '"' { return 0 }
        var endP = Span<usize>(stack: 1)
        DriverBundle.copyQuotedInto(toml, from: p +% 1, &out, base: 0, cap: out.count, &endP)
    }

    /// Reads a string array `key = ["a", "b"]` from `[bundle.macos]` into fixed 256-byte NUL slots in `out`.
    pub static fun readMacosArray(_ toml: Span<u8>, _ key: Str, out: inout Span<u8>, maxItems: usize) -> usize {
        var p: usize = DriverBundle.findMacosKeyValStart(toml, key)
        if p >= toml.count || toml[p] != '[' { return 0 }
        p +%= 1
        var cnt: usize = 0
        var endP = Span<usize>(stack: 1)
        while p < toml.count && toml[p] != ']' && cnt < maxItems limit toml.count {
            if toml[p] != '"' { p +%= 1
                continue }
            if DriverBundle.copyQuotedInto(toml, from: p +% 1, &out, base: cnt *% 256, cap: 256, &endP) > 0 { cnt +%= 1 }
            p = endP[0]
        }
        cnt
    }
    private static fun writePlistField(_ key: Str, _ val: Str, buf: inout Span<u8>, pos: inout Span<usize>) { DriverBundle.append3("  <key>", key, "</key><string>", &buf, &pos)
        DriverBundle.appendXmlEscaped(val, &buf, &pos)
        DriverBundle.appendCStr("</string>\n", &buf, &pos) }
    /// Formats a macOS `Info.plist` XML document into `out` (returns byte length written, NUL-terminated).
    pub static fun formatAppPlist(_ name: Str, _ disp: Str, _ bid: Str, _ ver: Str, _ minOs: Str, out: inout Span<u8>) -> usize {
        var pos = Span<usize>(stack: 1)
        DriverBundle.appendCStr("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\"><dict>\n", &out, &pos)
        DriverBundle.writePlistField("CFBundleName", name, &out, &pos)
        DriverBundle.writePlistField("CFBundleDisplayName", disp, &out, &pos)
        DriverBundle.writePlistField("CFBundleExecutable", name, &out, &pos)
        DriverBundle.writePlistField("CFBundleIdentifier", bid, &out, &pos)
        DriverBundle.writePlistField("CFBundleShortVersionString", ver, &out, &pos)
        DriverBundle.writePlistField("CFBundlePackageType", "APPL", &out, &pos)
        if DriverFS.strLength(minOs) > 0 { DriverBundle.writePlistField("LSMinimumSystemVersion", minOs, &out, &pos) }
        DriverBundle.appendCStr("</dict></plist>\n", &out, &pos)
        pos[0]
    }
    private static fun writeAppPlist(_ plistPath: Str, _ name: Str, _ disp: Str, _ bid: Str, _ ver: Str, _ minOs: Str) -> bool {
        var buf = Span<u8>.allocate(count: 16_384)
        defer { buf.deallocate() }
        DriverFS.writeFile(plistPath, buf, byteCount: DriverBundle.formatAppPlist(name, disp, bid, ver, minOs, &buf))
    }
    private static fun baseNamePtr(_ path: Str) -> Str { let p: *u8 = path
        let n: usize = DriverFS.strLength(path)
        var last: usize = 0
        for i in 0..n { if p[i] == '/' && i +% 1 < n { last = i +% 1 } }
        (p + last) as Str }
    private static fun codesignTarget(_ identity: Str, _ ent: Str, _ targetPath: Str) -> i32 {
        if DriverFS.strLength(ent) > 0 { return DriverBundle.runTool("/usr/bin/codesign", "--force", "--options", "runtime", "--timestamp", "--entitlements", ent, "--sign", identity, targetPath) }
        DriverBundle.runTool("/usr/bin/codesign", "--force", "--options", "runtime", "--timestamp", "--sign", identity, targetPath, "", "")
    }
    private static fun stageBundleFiles(_ items: Span<u8>, count: usize, _ dstDir: Str, _ signId: Str, _ entPath: Str) -> i32 {
        if count == 0 { return 0 }
        guard DriverBundle.mkdirP(dstDir) == 0 else { return 1 }
        var dstB = Span<u8>(stack: 1024)
        for i in 0..count {
            let srcStr = ((items.ptr as *u8) + (i *% 256)) as Str
            guard DriverProject.isSafePath(srcStr, allowAbs: false) else { return 2 }
            let dstP: Str = DriverBundle.join4(dstDir, "/", DriverBundle.baseNamePtr(srcStr), "", &dstB)
            guard DriverBundle.runTool3("/bin/cp", "-p", srcStr, dstP) == 0 else { return 4 }
            if DriverFS.strLength(signId) > 0 { guard DriverBundle.codesignTarget(signId, entPath, dstP) == 0 else { return 5 } }
        }
        0
    }
    private static fun bundleMacApp(_ selfBin: Str, _ entry: Str, _ name: Str, _ version: Str, _ outDir: Str, _ signId: Str) -> i32 {
        var tomlBuf = Span<u8>.allocate(count: 65_536)
        var items = Span<u8>.allocate(count: 8192)
        defer { tomlBuf.deallocate() }
        defer { items.deallocate() }
        let tLen: usize = DriverFS.readFileInto("al.toml", &tomlBuf, at: 0)
        let toml: Span<u8> = (tLen != 0xFFFF_FFFF && tLen > 0) ? tomlBuf[0..tLen] : tomlBuf[0..0]
        var bid = Span<u8>(stack: 1024)
        var disp = Span<u8>(stack: 1024)
        var ver = Span<u8>(stack: 128)
        var minOs = Span<u8>(stack: 128)
        var ent = Span<u8>(stack: 1024)
        if DriverBundle.readMacosKey(toml, "bundle_id", &bid) == 0 { let _b: Str = DriverBundle.join4("dev.al.", name, "", "", &bid) }
        if DriverBundle.readMacosKey(toml, "display_name", &disp) == 0 { let _d: Str = DriverBundle.join4(name, "", "", "", &disp) }
        if DriverBundle.readMacosKey(toml, "version", &ver) == 0 { let _v: Str = DriverBundle.join4(version, "", "", "", &ver) }
        let _mo: usize = DriverBundle.readMacosKey(toml, "min_macos", &minOs)
        let _en: usize = DriverBundle.readMacosKey(toml, "entitlements", &ent)
        if DriverFS.strLength(ent.ptr) > 0 && !DriverProject.isSafePath(ent.ptr, allowAbs: false) { return 2 }
        var appB = Span<u8>(stack: 1024)
        var macB = Span<u8>(stack: 1024)
        var auxB = Span<u8>(stack: 1024)
        let appP: Str = DriverBundle.join4(outDir, "/", name, ".app", &appB)
        let macP: Str = DriverBundle.join4(appP, "/Contents/MacOS", "", "", &macB)
        guard DriverBundle.mkdirP(macP) == 0 else { return 1 }
        guard DriverBundle.runTool(selfBin, "build", "-O3", "--auto", "-o", DriverBundle.join4(macP, "/", name, "", &auxB), entry, "", "", "") == 0 else { return 2 }
        guard DriverBundle.writeAppPlist(DriverBundle.join4(appP, "/Contents/Info.plist", "", "", &auxB), name, disp.ptr, bid.ptr, ver.ptr, minOs.ptr) else { return 4 }
        guard DriverBundle.stageBundleFiles(items, count: DriverBundle.readMacosArray(toml, "helpers", &items, maxItems: 32), DriverBundle.join4(appP, "/Contents/Library/HelperTools", "", "", &auxB), signId, ent.ptr) == 0
            && DriverBundle.stageBundleFiles(items, count: DriverBundle.readMacosArray(toml, "launch_daemons", &items, maxItems: 32), DriverBundle.join4(appP, "/Contents/Library/LaunchDaemons", "", "", &auxB), "", "") == 0 else { return 4 }
        if DriverFS.strLength(signId) > 0 { guard DriverBundle.codesignTarget(signId, ent.ptr, appP) == 0 else { return 5 } }
        DriverBundle.print3("al bundle (--app): ", appP, "\n")
        0
    }
    private static fun bundleTarball(_ selfBin: Str, _ entry: Str, _ name: Str, _ version: Str, _ outDir: Str) -> i32 {
        var preB = Span<u8>(stack: 1024)
        var stgB = Span<u8>(stack: 1024)
        var binB = Span<u8>(stack: 1024)
        var auxB = Span<u8>(stack: 1024)
        let preS: Str = DriverBundle.join4(name, "-", version, "", &preB)
        let stgP: Str = DriverBundle.join4(outDir, "/", preS, "", &stgB)
        let binP: Str = DriverBundle.join4(stgP, "/bin", "", "", &binB)
        DriverBundle.rmRf(stgP)
        guard DriverBundle.mkdirP(binP) == 0 else { return 1 }
        let bRc: i32 = DriverBundle.runTool(selfBin, "build", "-O3", "--auto", "-o", DriverBundle.join4(binP, "/", name, "", &auxB), entry, "", "", "")
        let tarP: Str = DriverBundle.join4(stgP, ".tar.gz", "", "", &auxB)
        let tRc: i32 = bRc == 0 ? DriverBundle.runTool("/usr/bin/tar", "-czf", tarP, "-C", outDir, "--", preS, "", "", "") : 2
        DriverBundle.rmRf(stgP)
        guard bRc == 0 && tRc == 0 else { return bRc != 0 ? 2 : 5 }
        DriverBundle.print3("al bundle (--tarball): ", tarP, "\n")
        0
    }

    /// Emits `<name>.wit`, `<name>.mjs`, and `<name>.component.wasm` (wrapping `coreWasm`) into `outDir`.
    pub static fun emitWasmBundleArtifacts(_ src: Span<u8>, _ coreWasm: Span<u8>, _ name: Str, _ outDir: Str) -> i32 {
        guard DriverBundle.mkdirP(outDir) == 0 else { return 1 }
        var pB = Span<u8>(stack: 1024)
        var buf = Span<u8>(heap: 1_048_576)
        defer { buf.deallocate() }
        var pos = Span<usize>(stack: 1)
        let _nw: u32 = WitComponentEmit.emitWitPackage(src, &buf, &pos)
        guard DriverFS.writeFile(DriverBundle.join4(outDir, "/", name, ".wit", &pB), buf, byteCount: pos[0]) else { return 4 }
        pos[0] = 0
        let _nj: u32 = WitComponentEmit.emitJsGlue(src, &buf, &pos)
        guard DriverFS.writeFile(DriverBundle.join4(outDir, "/", name, ".mjs", &pB), buf, byteCount: pos[0]) else { return 4 }
        let cLen: usize = WitComponentEmit.wrapCoreWasmAsComponent(coreWasm, &buf)
        guard cLen > 0 else { return 5 }
        DriverFS.writeFile(DriverBundle.join4(outDir, "/", name, ".component.wasm", &pB), buf, byteCount: cLen) ? 0 : 4
    }
    private static fun bundleWasm(_ selfBin: Str, _ entry: Str, _ name: Str, _ outDir: Str) -> i32 {
        guard DriverBundle.mkdirP(outDir) == 0 else { return 1 }
        var objB = Span<u8>(stack: 1024)
        var wasmB = Span<u8>(stack: 1024)
        let objP: Str = DriverBundle.join4(outDir, "/", name, ".wasm.o", &objB)
        let wasmP: Str = DriverBundle.join4(outDir, "/", name, ".wasm", &wasmB)
        guard DriverBundle.runTool(selfBin, "build", "--emit=obj", "-O3", "--auto", "--target", "wasm32", "-o", objP, entry) == 0 else { return 2 }
        let lRc: i32 = DriverBundle.runTool("/opt/homebrew/opt/lld/bin/wasm-ld", "--no-entry", "--export-all", "--allow-undefined", "-o", wasmP, objP, "", "", "")
        DriverBundle.rmRf(objP)
        guard lRc == 0 else { return 3 }
        var src = Span<u8>(heap: 1_048_576)
        var core = Span<u8>(heap: 8_388_608)
        defer { src.deallocate() }
        defer { core.deallocate() }
        let sN: usize = DriverFS.readFileInto(entry, &src, at: 0)
        let cN: usize = DriverFS.readFileInto(wasmP, &core, at: 0)
        guard sN != 0xFFFF_FFFF && cN != 0xFFFF_FFFF && cN >= 8 && DriverBundle.emitWasmBundleArtifacts(src[0..sN], core[0..cN], name, outDir) == 0 else { return 4 }
        DriverBundle.print3("al bundle (--wasm): ", wasmP, " + .wit + .mjs + .component.wasm\n")
        0
    }
    private static fun parseBundleKind(_ arg: Str) -> u32 { DriverFS.strEquals(arg, "--static-lib") ? 1 : (DriverFS.strEquals(arg, "--shared-lib") ? 2 : (DriverFS.strEquals(arg, "--xcframework") ? 3 : (DriverFS.strEquals(arg, "--app") ? 4 : (DriverFS.strEquals(arg, "--tarball") ? 5 : (DriverFS.strEquals(arg, "--wasm") ? 6 : 0))))) }
    private static fun parseBundleArgs(argc: i32, _ argvPtr: *u64, meta: inout Span<u64>) {
        meta[0] = 5
        meta[2] = "dist" as u64
        meta[3] = "" as u64
        meta[4] = "" as u64
        var i: i32 = 2
        while i < argc limit 256 {
            let a = argvPtr[i as usize] as Str
            let k: u32 = DriverBundle.parseBundleKind(a)
            if k > 0 { meta[0] = k as u64 }
            else if DriverFS.strEquals(a, "--spm") { meta[1] = 1 }
            else if DriverFS.strEquals(a, "-o") && i +% 1 < argc { meta[2] = argvPtr[(i +% 1) as usize]
                i +%= 2
                continue }
            else if DriverFS.strEquals(a, "--sign") && i +% 1 < argc { meta[3] = argvPtr[(i +% 1) as usize]
                i +%= 2
                continue }
            else if (a as *u8)[0] != '-' { meta[4] = a as u64 }
            i +%= 1
        }
    }
    private static fun dispatchBundleKind(kind: u32, withSpm: bool, _ selfBin: Str, _ entry: Str, _ name: Str, _ ver: Str, _ outDir: Str, _ signId: Str) -> i32 {
        if kind == 1 || kind == 2 { return DriverBundle.bundleLib(selfBin, entry, name, outDir, shared: kind == 2) }
        if kind == 3 { return DriverBundle.bundleXcframework(selfBin, entry, name, outDir, withSpm: withSpm) }
        if kind == 4 { return DriverBundle.bundleMacApp(selfBin, entry, name, ver, outDir, signId) }
        kind == 6 ? DriverBundle.bundleWasm(selfBin, entry, name, outDir) : DriverBundle.bundleTarball(selfBin, entry, name, ver, outDir)
    }

    private static fun printDone(_ prefix: Str, _ detail: Str, t0: u64) { DriverBundle.print3(prefix, detail, " (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n") }
    /// Dispatches `al bundle <--static-lib|--shared-lib|--xcframework [--spm]|--wasm|--app [--sign <id>]|--tarball> [-o dist] [entry.al]`.
    pub static fun runBundle(t0: u64, argc: i32, _ argv: Str) -> i32 {
        if DriverProject.hasHelpFlag(argc: argc, argv) { DriverFS.printStr("usage: al bundle <--static-lib|--shared-lib|--xcframework [--spm]|--wasm|--app [--sign <id>]|--tarball> [-o dist] [entry.al]\n")
            return 0 }
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverProject.resolveSelfBin(argv, &selfBuf)
        var pkgName = Span<u8>(stack: 256)
        var pkgVer = Span<u8>(stack: 128)
        var entryBuf = Span<u8>(stack: 1024)
        let _n: usize = DriverFS.copyStr("al_bundle", &pkgName, at: 0)
        let _v: usize = DriverFS.copyStr("0.1.0", &pkgVer, at: 0)
        let _e: usize = DriverFS.copyStr("src/main.al", &entryBuf, at: 0)
        let _m: bool = DriverProject.readManifest(&pkgName, &pkgVer, &entryBuf)
        var meta = Span<u64>(stack: 5)
        DriverBundle.parseBundleArgs(argc: argc, argv as *u64, &meta)
        let outDir = meta[2] as Str
        let entryOv = meta[4] as Str
        let entry: Str = DriverFS.strLength(entryOv) > 0 ? entryOv : entryBuf.ptr
        guard DriverProject.isValidPkgName(pkgName.ptr) && DriverProject.isValidVersion(pkgVer.ptr) && DriverProject.isSafePath(outDir, allowAbs: true) && DriverProject.isSafePath(entry, allowAbs: true) else { DriverFS.printStr("al bundle: invalid package name, version, entry, or output path\n")
            return 2 }
        let rc: i32 = DriverBundle.dispatchBundleKind(kind: meta[0] as u32, withSpm: meta[1] != 0, selfBin, entry, pkgName.ptr, pkgVer.ptr, outDir, meta[3] as Str)
        if rc == 0 { DriverBundle.printDone("al bundle:", " done", t0: t0) }
        rc
    }
    private static fun runRelease(t0: u64, argc: i32, _ argv: Str) -> i32 {
        if DriverProject.hasHelpFlag(argc: argc, argv) { DriverFS.printStr("usage: al release [--tarball|--app|--static-lib|--shared-lib|--xcframework] [-o dist]\n")
            return 0 }
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverProject.resolveSelfBin(argv, &selfBuf)
        let argvPtr = argv as *u64
        var pkgName = Span<u8>(stack: 256)
        var pkgVer = Span<u8>(stack: 128)
        var entry = Span<u8>(stack: 1024)
        guard DriverProject.readManifest(&pkgName, &pkgVer, &entry) && DriverProject.isValidPkgName(pkgName.ptr) && DriverProject.isValidVersion(pkgVer.ptr) && DriverProject.isSafePath(entry.ptr, allowAbs: false) else { DriverFS.printStr("al release: missing or invalid al.toml manifest\n")
            return 2 }
        guard DriverBundle.runTool3(selfBin, "lint", entry.ptr, "") == 0 && DriverBundle.runTool3(selfBin, "verify", "--auto", entry.ptr) == 0 && DriverBundle.runTool3(selfBin, "test", "--auto", entry.ptr) == 0 else { return 4 }
        var bArgs = Span<u64>(stack: 64)
        bArgs[0] = selfBin as u64
        bArgs[1] = "bundle" as u64
        var o: usize = 2
        var hasKind = false
        for i in 2..argc {
            if o >= 60 { break }
            let a = argvPtr[i as usize] as Str
            if DriverBundle.parseBundleKind(a) > 0 { hasKind = true }
            bArgs[o] = a as u64
            o +%= 1
        }
        if !hasKind { bArgs[o] = "--tarball" as u64 }
        let rc: i32 = DriverLlvmLink.spawnAndWait(selfBin, bArgs)
        if rc == 0 { DriverBundle.printDone("al release: ", pkgName.ptr, t0: t0) }
        rc
    }

    /// Handles `al new`, `al init`, `al clean`, `al bundle`, `al release`, `al doctor`, and zero-file `al build|run|test|verify|check|lint`.
    pub static fun tryStandalone(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        let docRc: i32 = DriverDoctor.tryStandalone(argc: argc, argv, cmd)
        if docRc >= 0 { return docRc }
        if DriverFS.strEquals(cmd, "bundle") { return DriverBundle.runBundle(t0: t0, argc: argc, argv) }
        DriverFS.strEquals(cmd, "release") ? DriverBundle.runRelease(t0: t0, argc: argc, argv) : DriverProject.tryStandalone(t0: t0, argc: argc, argv, cmd)
    }
}
test "DriverBundle parses [bundle.macos] keys and helpers/launch_daemons arrays cleanly" {
    let toml: Span<u8> = b"[package]\nname = \"keystone\"\n[bundle.macos]\nbundle_id = \"io.keystone.app\"\ndisplay_name = \"Keystone 2\"\nversion = \"2.0.1\"\nmin_macos = \"14.0\"\nentitlements = \"macos/K.entitlements\"\nhelpers = [\"build/helper\", \"build/scan\"]\nlaunch_daemons = [\"macos/k.plist\"]\n[other]\nbundle_id = \"wrong\"\n"
    var out = Span<u8>(stack: 256)
    expect(DriverBundle.readMacosKey(toml, "bundle_id", &out) == 15 && DriverFS.strEquals(out.ptr, "io.keystone.app") && DriverBundle.readMacosKey(toml, "display_name", &out) == 10 && DriverFS.strEquals(out.ptr, "Keystone 2"))
    expect(DriverBundle.readMacosKey(toml, "min_macos", &out) == 4 && DriverFS.strEquals(out.ptr, "14.0") && DriverBundle.readMacosKey(toml, "entitlements", &out) == 20 && DriverFS.strEquals(out.ptr, "macos/K.entitlements"))
    var arr = Span<u8>(stack: 1024)
    expect(DriverBundle.readMacosArray(toml, "helpers", &arr, maxItems: 4) == 2 && DriverFS.strEquals(arr.ptr, "build/helper") && DriverBundle.readMacosArray(toml, "launch_daemons", &arr, maxItems: 4) == 1 && DriverFS.strEquals(arr.ptr, "macos/k.plist"))
}
