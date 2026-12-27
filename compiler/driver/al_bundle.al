/// `al bundle` & `al release` Packaging & Distribution Driver (`compiler.driver.al_bundle`).
///
/// Produces production artifacts directly from `al.toml` (or an explicit entry `.al`):
/// - `al bundle --static-lib [-o dist]`   -> `lib<name>.a` + `include/<name>.h` + `module.modulemap`
/// - `al bundle --shared-lib [-o dist]`   -> `lib<name>.dylib`/`.so` + `include/<name>.h`
/// - `al bundle --xcframework [--spm] [-o dist]` -> `<name>.xcframework` (+ optional `Package.swift` & Swift 6 shim)
/// - `al bundle --wasm [-o dist]`         -> `<name>.wasm`, `<name>.wit`, `<name>.mjs`, `<name>.component.wasm`
/// - `al bundle --app [-o dist]`          -> macOS `<name>.app` bundle (`Contents/MacOS/<name>` + `Info.plist`)
/// - `al bundle --tarball [-o dist]`      -> `<name>-<version>.tar.gz` CLI distribution tarball
/// - `al release [--tarball|--app|...]`   -> lint + verify + test + bundle
mod compiler.driver.al_bundle

use compiler.driver.al_doctor
use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_project
use compiler.emit.bindgen_emit
use compiler.emit.wit_component

/// Production artifact packager for static libs, shared libs, Apple XCFrameworks, macOS `.app`s, and CLI tarballs.
pub struct DriverBundle {
    private static fun appendCStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let p = s as *u8
        var i: usize = 0
        while p[i] != 0 limit 4096 {
            if pos[0] +% 1 < out.count {
                out[pos[0]] = p[i]
                pos[0] +%= 1
            }
            i +%= 1
        }
        if pos[0] < out.count { out[pos[0]] = 0 }
    }
    private static fun appendXmlEscaped(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let p = s as *u8
        var i: usize = 0
        while p[i] != 0 limit 512 {
            let b: u8 = p[i]
            if b == '&' { DriverBundle.appendCStr("&amp;", &out, &pos) }
            else if b == '<' { DriverBundle.appendCStr("&lt;", &out, &pos) }
            else if b == '>' { DriverBundle.appendCStr("&gt;", &out, &pos) }
            else if b == '"' { DriverBundle.appendCStr("&quot;", &out, &pos) }
            else if pos[0] +% 1 < out.count { out[pos[0]] = b
                pos[0] +%= 1 }
            i +%= 1
        }
        if pos[0] < out.count { out[pos[0]] = 0 }
    }
    private static fun writeJoined(_ a: Str, _ b: Str, _ c: Str, dst: inout Span<u8>) -> usize {
        var pos = Span<usize>(stack: 1)
        DriverBundle.appendCStr(a, &dst, &pos)
        DriverBundle.appendCStr(b, &dst, &pos)
        DriverBundle.appendCStr(c, &dst, &pos)
        pos[0]
    }
    private static fun runTool3(_ exe: Str, _ a1: Str, _ a2: Str, _ a3: Str) -> i32 {
        var args = Span<u64>(stack: 6)
        args[0] = exe as u64
        args[1] = a1 as u64
        args[2] = a2 as u64
        args[3] = DriverFS.strLength(a3) > 0 ? (a3 as u64) : 0
        args[4] = 0
        DriverLlvmLink.spawnAndWait(exe, args)
    }
    private static fun runTool6(_ exe: Str, _ a1: Str, _ a2: Str, _ a3: Str, _ a4: Str, _ a5: Str, _ a6: Str) -> i32 {
        var args = Span<u64>(stack: 9)
        args[0] = exe as u64
        args[1] = a1 as u64
        args[2] = a2 as u64
        args[3] = a3 as u64
        args[4] = a4 as u64
        args[5] = a5 as u64
        args[6] = DriverFS.strLength(a6) > 0 ? (a6 as u64) : 0
        args[7] = 0
        DriverLlvmLink.spawnAndWait(exe, args)
    }
    private static fun mkdirP(_ dir: Str) -> i32 { DriverBundle.runTool3("/bin/mkdir", "-p", "--", dir) }
    private static fun rmRf(_ path: Str) { let _r: i32 = DriverBundle.runTool3("/bin/rm", "-rf", "--", path) }
    private static fun print3(_ a: Str, _ b: Str, _ c: Str) { DriverFS.printStr(a)
        DriverFS.printStr(b)
        DriverFS.printStr(c) }
    private static fun runTool7(_ exe: Str, _ a1: Str, _ a2: Str, _ a3: Str, _ a4: Str, _ a5: Str, _ a6: Str, _ a7: Str) -> i32 {
        var args = Span<u64>(stack: 10)
        args[0] = exe as u64
        args[1] = a1 as u64
        args[2] = a2 as u64
        args[3] = a3 as u64
        args[4] = a4 as u64
        args[5] = a5 as u64
        args[6] = a6 as u64
        args[7] = a7 as u64
        DriverLlvmLink.spawnAndWait(exe, args)
    }
    private static fun runBuildObj(_ selfBin: Str, _ target: Str, _ entry: Str, _ outObj: Str) -> i32 {
        var args = Span<u64>(stack: 12)
        args[0] = selfBin as u64
        args[1] = "build" as u64
        args[2] = "--emit=obj" as u64
        args[3] = "-O3" as u64
        args[4] = "--auto" as u64
        args[5] = "--target" as u64
        args[6] = target as u64
        args[7] = "-o" as u64
        args[8] = outObj as u64
        args[9] = entry as u64
        DriverLlvmLink.spawnAndWait(selfBin, args)
    }
    private static fun putXcfLib(xArgs: inout Span<u64>, at: usize, _ lib: Str, _ inc: Str) {
        xArgs[at] = "-library" as u64
        xArgs[at +% 1] = lib as u64
        xArgs[at +% 2] = "-headers" as u64
        xArgs[at +% 3] = inc as u64
    }
    private static fun cIdentByte(_ c: u8) -> u8 { ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_') ? c : '_' }
    private static fun appendCIdent(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let p: *u8 = s
        let len: usize = DriverFS.strLength(s)
        if len > 0 && p[0] >= '0' && p[0] <= '9' && pos[0] < out.count { out[pos[0]] = '_'
            pos[0] +%= 1 }
        for i in 0..len {
            if pos[0] >= out.count { break }
            out[pos[0]] = DriverBundle.cIdentByte(p[i])
            pos[0] +%= 1
        }
    }
    private static fun emitHeaderAndModulemap(_ selfBin: Str, _ entry: Str, _ incDir: Str, _ name: Str) -> i32 {
        guard DriverBundle.mkdirP(incDir) == 0 else { return 1 }
        var hdrPath = Span<u8>(stack: 512)
        var hdrFull = Span<u8>(stack: 512)
        var mmPath = Span<u8>(stack: 512)
        var mmBuf = Span<u8>(stack: 512)
        var mp = Span<usize>(stack: 1)
        let _h: usize = DriverBundle.writeJoined(incDir, "/", name, &hdrPath)
        let _hf: usize = DriverBundle.writeJoined(hdrPath.ptr, ".h", "", &hdrFull)
        guard DriverBundle.runTool6(selfBin, "ffi", "bindgen", "--c-header", entry, "-o", hdrFull.ptr) == 0 else { return 1 }
        let _mp: usize = DriverBundle.writeJoined(incDir, "/module.modulemap", "", &mmPath)
        DriverBundle.appendCStr("module ", &mmBuf, &mp)
        DriverBundle.appendCIdent(name, &mmBuf, &mp)
        DriverBundle.appendCStr(" {\n    header \"", &mmBuf, &mp)
        DriverBundle.appendCStr(name, &mmBuf, &mp)
        DriverBundle.appendCStr(".h\"\n    export *\n}\n", &mmBuf, &mp)
        DriverFS.writeFile(mmPath.ptr, mmBuf, byteCount: mp[0]) ? 0 : 1
    }
    private static fun bundleStaticLib(_ selfBin: Str, _ entry: Str, _ name: Str, _ outDir: Str) -> i32 {
        guard DriverBundle.mkdirP(outDir) == 0 else { return 1 }
        var objPre = Span<u8>(stack: 512)
        var objFull = Span<u8>(stack: 512)
        var libPre = Span<u8>(stack: 512)
        var libFull = Span<u8>(stack: 512)
        var incDir = Span<u8>(stack: 512)
        let _o: usize = DriverBundle.writeJoined(outDir, "/.al_tmp_", name, &objPre)
        let _of: usize = DriverBundle.writeJoined(objPre.ptr, ".o", "", &objFull)
        let _l: usize = DriverBundle.writeJoined(outDir, "/lib", name, &libPre)
        let _lf: usize = DriverBundle.writeJoined(libPre.ptr, ".a", "", &libFull)
        let _id: usize = DriverBundle.writeJoined(outDir, "/include", "", &incDir)
        guard DriverBundle.runTool7(selfBin, "build", "--emit=obj", "-O3", "--auto", "-o", objFull.ptr, entry) == 0 else { return 2 }
        DriverBundle.rmRf(libFull.ptr)
        let arRc: i32 = DriverBundle.runTool3("/usr/bin/ar", "rcs", libFull.ptr, objFull.ptr)
        DriverBundle.rmRf(objFull.ptr)
        guard arRc == 0 else { return 3 }
        guard DriverBundle.emitHeaderAndModulemap(selfBin, entry, incDir.ptr, name) == 0 else { return 4 }
        DriverBundle.print3("al bundle (--static-lib): ", libFull.ptr, " + ")
        DriverBundle.print3(incDir.ptr, "\n", "")
        0
    }
    private static fun bundleSharedLib(_ selfBin: Str, _ entry: Str, _ name: Str, _ outDir: Str) -> i32 {
        guard DriverBundle.mkdirP(outDir) == 0 else { return 1 }
        var libPre = Span<u8>(stack: 512)
        var libFull = Span<u8>(stack: 512)
        var incDir = Span<u8>(stack: 512)
        let _lp: usize = DriverBundle.writeJoined(outDir, "/lib", name, &libPre)
        let _lf: usize = DriverBundle.writeJoined(libPre.ptr, Target.os == .linux ? ".so" : ".dylib", "", &libFull)
        let _id: usize = DriverBundle.writeJoined(outDir, "/include", "", &incDir)
        guard DriverBundle.runTool7(selfBin, "build", "-O3", "--auto", "--shared", "-o", libFull.ptr, entry) == 0 else { return 2 }
        guard DriverBundle.emitHeaderAndModulemap(selfBin, entry, incDir.ptr, name) == 0 else { return 4 }
        DriverBundle.print3("al bundle (--shared-lib): ", libFull.ptr, "\n")
        0
    }
    private static fun buildArchArchive(
        _ selfBin: Str, _ target: Str, _ entry: Str, _ stageDir: Str, _ sliceTag: Str, libOut: inout Span<u8>
    ) -> i32 {
        var objBase = Span<u8>(stack: 512)
        var objPath = Span<u8>(stack: 512)
        let _ob: usize = DriverBundle.writeJoined(stageDir, "/", sliceTag, &objBase)
        let _op: usize = DriverBundle.writeJoined(objBase.ptr, ".o", "", &objPath)
        let _lp: usize = DriverBundle.writeJoined(objBase.ptr, ".a", "", &libOut)
        guard DriverBundle.runBuildObj(selfBin, target, entry, objPath.ptr) == 0 else { return 2 }
        DriverBundle.rmRf(libOut.ptr)
        let rc: i32 = DriverBundle.runTool3("/usr/bin/ar", "rcs", libOut.ptr, objPath.ptr)
        DriverBundle.rmRf(objPath.ptr)
        rc
    }

    /// Emits a ready-to-import Swift 6 `Package.swift` wrapping `<name>.xcframework` + deduplicated Swift bridge target.
    pub static fun emitSpmManifest(_ name: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        var modId = Span<u8>(stack: 128)
        var mp = Span<usize>(stack: 1)
        DriverBundle.appendCIdent(name, &modId, &mp)
        if mp[0] < modId.count { modId[mp[0]] = 0 }
        DriverBundle.appendCStr("// swift-tools-version: 6.0\n// Auto-generated by al bundle --xcframework --spm\nimport PackageDescription\n\nlet package = Package(\n    name: \"", &out, &pos)
        DriverBundle.appendCStr(modId.ptr, &out, &pos)
        DriverBundle.appendCStr("\",\n    platforms: [.macOS(.v13), .iOS(.v16)],\n    products: [\n        .library(name: \"", &out, &pos)
        DriverBundle.appendCStr(modId.ptr, &out, &pos)
        DriverBundle.appendCStr("Swift\", targets: [\"", &out, &pos)
        DriverBundle.appendCStr(modId.ptr, &out, &pos)
        DriverBundle.appendCStr("Swift\"])\n    ],\n    targets: [\n        .binaryTarget(name: \"", &out, &pos)
        DriverBundle.appendCStr(modId.ptr, &out, &pos)
        DriverBundle.appendCStr("\", path: \"", &out, &pos)
        DriverBundle.appendCStr(name, &out, &pos)
        DriverBundle.appendCStr(".xcframework\"),\n        .target(name: \"", &out, &pos)
        DriverBundle.appendCStr(modId.ptr, &out, &pos)
        DriverBundle.appendCStr("Swift\", dependencies: [\"", &out, &pos)
        DriverBundle.appendCStr(modId.ptr, &out, &pos)
        DriverBundle.appendCStr("\"], path: \"Sources/", &out, &pos)
        DriverBundle.appendCStr(modId.ptr, &out, &pos)
        DriverBundle.appendCStr("Swift\")\n    ]\n)\n", &out, &pos)
    }
    private static fun emitSpmFiles(_ entry: Str, _ name: Str, _ outDir: Str) -> i32 {
        var modId = Span<u8>(stack: 128)
        var mp = Span<usize>(stack: 1)
        DriverBundle.appendCIdent(name, &modId, &mp)
        if mp[0] < modId.count { modId[mp[0]] = 0 }
        var pkgPath = Span<u8>(stack: 512)
        var srcDir = Span<u8>(stack: 512)
        var swDir = Span<u8>(stack: 512)
        var fileP = Span<u8>(stack: 512)
        let _pp: usize = DriverBundle.writeJoined(outDir, "/Package.swift", "", &pkgPath)
        let _sd: usize = DriverBundle.writeJoined(outDir, "/Sources/", modId.ptr, &srcDir)
        let _sd2: usize = DriverBundle.writeJoined(srcDir.ptr, "Swift", "", &swDir)
        guard DriverBundle.mkdirP(swDir.ptr) == 0 else { return 1 }
        var buf = Span<u8>(stack: 4096)
        var pos = Span<usize>(stack: 1)
        DriverBundle.emitSpmManifest(name, &buf, &pos)
        guard DriverFS.writeFile(pkgPath.ptr, buf, byteCount: pos[0]) else { return 4 }
        pos[0] = 0
        BindgenEmit.emitSwiftRuntime(&buf, &pos)
        let _rf: usize = DriverBundle.writeJoined(swDir.ptr, "/AlRuntime.swift", "", &fileP)
        guard DriverFS.writeFile(fileP.ptr, buf, byteCount: pos[0]) else { return 4 }
        var swPre = Span<u8>(stack: 512)
        let _sp1: usize = DriverBundle.writeJoined(swDir.ptr, "/", modId.ptr, &swPre)
        let _sp2: usize = DriverBundle.writeJoined(swPre.ptr, "Swift.swift", "", &fileP)
        var src = Span<u8>(heap: 262_144)
        defer { src.deallocate() }
        let nBytes: usize = DriverFS.readFileInto(entry, &src, at: 0)
        guard nBytes != 0xFFFF_FFFF && nBytes > 0 else { return 4 }
        var swBuf = Span<u8>(heap: 262_144)
        defer { swBuf.deallocate() }
        var swPos = Span<usize>(stack: 1)
        DriverBundle.appendCStr("import ", &swBuf, &swPos)
        DriverBundle.appendCStr(modId.ptr, &swBuf, &swPos)
        if swPos[0] < swBuf.count { swBuf[swPos[0]] = 10
            swPos[0] +%= 1 }
        let _nf: u32 = BindgenEmit.emitSwiftBridgeWithOptions(src[0..nBytes], includeRuntime: false, &swBuf, &swPos)
        DriverFS.writeFile(fileP.ptr, swBuf, byteCount: swPos[0]) ? 0 : 4
    }
    private static fun bundleXcframework(_ selfBin: Str, _ entry: Str, _ name: Str, _ outDir: Str, withSpm: bool) -> i32 {
        guard DriverBundle.mkdirP(outDir) == 0 else { return 1 }
        var stageDir = Span<u8>(stack: 512)
        var incDir = Span<u8>(stack: 512)
        let _sd: usize = DriverBundle.writeJoined(outDir, "/.al_xcf_stage", "", &stageDir)
        let _id: usize = DriverBundle.writeJoined(stageDir.ptr, "/include", "", &incDir)
        DriverBundle.rmRf(stageDir.ptr)
        guard DriverBundle.emitHeaderAndModulemap(selfBin, entry, incDir.ptr, name) == 0 else { DriverBundle.rmRf(stageDir.ptr)
            return 4 }
        var macLib = Span<u8>(stack: 512)
        var iosLib = Span<u8>(stack: 512)
        var simLib = Span<u8>(stack: 512)
        let okA: bool = DriverBundle.buildArchArchive(selfBin, "arm64", entry, stageDir.ptr, "macos", &macLib) == 0
            && DriverBundle.buildArchArchive(selfBin, "arm64-ios", entry, stageDir.ptr, "ios", &iosLib) == 0
            && DriverBundle.buildArchArchive(selfBin, "arm64-iossim", entry, stageDir.ptr, "iossim", &simLib) == 0
        guard okA else { DriverBundle.rmRf(stageDir.ptr)
            return 2 }
        var xcfPre = Span<u8>(stack: 512)
        var xcfFull = Span<u8>(stack: 512)
        let _xp: usize = DriverBundle.writeJoined(outDir, "/", name, &xcfPre)
        let _xf: usize = DriverBundle.writeJoined(xcfPre.ptr, ".xcframework", "", &xcfFull)
        DriverBundle.rmRf(xcfFull.ptr)
        var xArgs = Span<u64>(stack: 18)
        xArgs[0] = "/usr/bin/xcodebuild" as u64
        xArgs[1] = "-create-xcframework" as u64
        DriverBundle.putXcfLib(&xArgs, at: 2, macLib.ptr, incDir.ptr)
        DriverBundle.putXcfLib(&xArgs, at: 6, iosLib.ptr, incDir.ptr)
        DriverBundle.putXcfLib(&xArgs, at: 10, simLib.ptr, incDir.ptr)
        xArgs[14] = "-output" as u64
        xArgs[15] = xcfFull.ptr as u64
        let xRc: i32 = DriverLlvmLink.spawnAndWait("/usr/bin/xcodebuild", xArgs)
        DriverBundle.rmRf(stageDir.ptr)
        guard xRc == 0 else { return 5 }
        if withSpm { guard DriverBundle.emitSpmFiles(entry, name, outDir) == 0 else { return 4 } }
        DriverBundle.print3(withSpm ? "al bundle (--xcframework --spm): " : "al bundle (--xcframework): ", xcfFull.ptr, "\n")
        0
    }
    private static fun writeAppPlist(_ plistPath: Str, _ name: Str, _ version: Str) -> bool {
        var buf = Span<u8>(stack: 1024)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverBundle.appendCStr("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\"><dict>\n", &buf, &pos)
        DriverBundle.appendCStr("  <key>CFBundleName</key><string>", &buf, &pos)
        DriverBundle.appendXmlEscaped(name, &buf, &pos)
        DriverBundle.appendCStr("</string>\n  <key>CFBundleExecutable</key><string>", &buf, &pos)
        DriverBundle.appendXmlEscaped(name, &buf, &pos)
        DriverBundle.appendCStr("</string>\n  <key>CFBundleIdentifier</key><string>dev.al.", &buf, &pos)
        DriverBundle.appendXmlEscaped(name, &buf, &pos)
        DriverBundle.appendCStr("</string>\n  <key>CFBundleShortVersionString</key><string>", &buf, &pos)
        DriverBundle.appendXmlEscaped(version, &buf, &pos)
        DriverBundle.appendCStr("</string>\n  <key>CFBundlePackageType</key><string>APPL</string>\n</dict></plist>\n", &buf, &pos)
        DriverFS.writeFile(plistPath, buf, byteCount: pos[0])
    }
    private static fun bundleMacApp(_ selfBin: Str, _ entry: Str, _ name: Str, _ version: Str, _ outDir: Str) -> i32 {
        var appPre = Span<u8>(stack: 512)
        var appDir = Span<u8>(stack: 512)
        var macosDir = Span<u8>(stack: 512)
        var exePath = Span<u8>(stack: 512)
        var plistPath = Span<u8>(stack: 512)
        let _ap: usize = DriverBundle.writeJoined(outDir, "/", name, &appPre)
        let _ad: usize = DriverBundle.writeJoined(appPre.ptr, ".app", "", &appDir)
        let _md: usize = DriverBundle.writeJoined(appDir.ptr, "/Contents/MacOS", "", &macosDir)
        let _ep: usize = DriverBundle.writeJoined(macosDir.ptr, "/", name, &exePath)
        let _pp: usize = DriverBundle.writeJoined(appDir.ptr, "/Contents/Info.plist", "", &plistPath)
        guard DriverBundle.mkdirP(macosDir.ptr) == 0 else { return 1 }
        guard DriverBundle.runTool6(selfBin, "build", "-O3", "--auto", "-o", exePath.ptr, entry) == 0 else { return 2 }
        guard DriverBundle.writeAppPlist(plistPath.ptr, name, version) else { return 4 }
        DriverBundle.print3("al bundle (--app): ", appDir.ptr, "\n")
        0
    }
    private static fun bundleTarball(_ selfBin: Str, _ entry: Str, _ name: Str, _ version: Str, _ outDir: Str) -> i32 {
        var stagePre = Span<u8>(stack: 512)
        var stageDir = Span<u8>(stack: 512)
        var binDir = Span<u8>(stack: 512)
        var exePath = Span<u8>(stack: 512)
        var tarPath = Span<u8>(stack: 512)
        let _sp: usize = DriverBundle.writeJoined(name, "-", version, &stagePre)
        let _sd: usize = DriverBundle.writeJoined(outDir, "/", stagePre.ptr, &stageDir)
        let _bd: usize = DriverBundle.writeJoined(stageDir.ptr, "/bin", "", &binDir)
        let _ep: usize = DriverBundle.writeJoined(binDir.ptr, "/", name, &exePath)
        let _tp: usize = DriverBundle.writeJoined(stageDir.ptr, ".tar.gz", "", &tarPath)
        DriverBundle.rmRf(stageDir.ptr)
        guard DriverBundle.mkdirP(binDir.ptr) == 0 else { return 1 }
        if DriverBundle.runTool6(selfBin, "build", "-O3", "--auto", "-o", exePath.ptr, entry) != 0 { DriverBundle.rmRf(stageDir.ptr)
            return 2 }
        let tRc: i32 = DriverBundle.runTool6("/usr/bin/tar", "-czf", tarPath.ptr, "-C", outDir, "--", stagePre.ptr)
        DriverBundle.rmRf(stageDir.ptr)
        guard tRc == 0 else { return 5 }
        DriverBundle.print3("al bundle (--tarball): ", tarPath.ptr, "\n")
        0
    }

    /// Emits `<name>.wit`, `<name>.mjs`, and `<name>.component.wasm` (wrapping `coreWasm`) into `outDir`.
    pub static fun emitWasmBundleArtifacts(_ src: Span<u8>, _ coreWasm: Span<u8>, _ name: Str, _ outDir: Str) -> i32 {
        guard DriverBundle.mkdirP(outDir) == 0 else { return 1 }
        var pPre = Span<u8>(stack: 512)
        var path = Span<u8>(stack: 512)
        let _p0: usize = DriverBundle.writeJoined(outDir, "/", name, &pPre)
        var buf = Span<u8>(heap: 262_144)
        defer { buf.deallocate() }
        var pos = Span<usize>(stack: 1)
        let _nw: u32 = WitComponentEmit.emitWitPackage(src, &buf, &pos)
        let _pw: usize = DriverBundle.writeJoined(pPre.ptr, ".wit", "", &path)
        guard DriverFS.writeFile(path.ptr, buf, byteCount: pos[0]) else { return 4 }
        pos[0] = 0
        let _nj: u32 = WitComponentEmit.emitJsGlue(src, &buf, &pos)
        let _pj: usize = DriverBundle.writeJoined(pPre.ptr, ".mjs", "", &path)
        guard DriverFS.writeFile(path.ptr, buf, byteCount: pos[0]) else { return 4 }
        let cLen: usize = WitComponentEmit.wrapCoreWasmAsComponent(coreWasm, &buf)
        guard cLen > 0 else { return 5 }
        let _pc: usize = DriverBundle.writeJoined(pPre.ptr, ".component.wasm", "", &path)
        DriverFS.writeFile(path.ptr, buf, byteCount: cLen) ? 0 : 4
    }
    private static fun bundleWasm(_ selfBin: Str, _ entry: Str, _ name: Str, _ outDir: Str) -> i32 {
        guard DriverBundle.mkdirP(outDir) == 0 else { return 1 }
        var pre = Span<u8>(stack: 512)
        var objP = Span<u8>(stack: 512)
        var wasmP = Span<u8>(stack: 512)
        let _p0: usize = DriverBundle.writeJoined(outDir, "/", name, &pre)
        let _po: usize = DriverBundle.writeJoined(pre.ptr, ".wasm.o", "", &objP)
        let _pw: usize = DriverBundle.writeJoined(pre.ptr, ".wasm", "", &wasmP)
        guard DriverBundle.runBuildObj(selfBin, "wasm32", entry, objP.ptr) == 0 else { return 2 }
        let lRc: i32 = DriverBundle.runTool6("/opt/homebrew/opt/lld/bin/wasm-ld", "--no-entry", "--export-all", "--allow-undefined", "-o", wasmP.ptr, objP.ptr)
        DriverBundle.rmRf(objP.ptr)
        guard lRc == 0 else { return 3 }
        var src = Span<u8>(heap: 262_144)
        var core = Span<u8>(heap: 2_097_152)
        defer { src.deallocate()
            core.deallocate() }
        let sN: usize = DriverFS.readFileInto(entry, &src, at: 0)
        let cN: usize = DriverFS.readFileInto(wasmP.ptr, &core, at: 0)
        guard sN != 0xFFFF_FFFF && cN != 0xFFFF_FFFF && cN >= 8 else { return 4 }
        guard DriverBundle.emitWasmBundleArtifacts(src[0..sN], core[0..cN], name, outDir) == 0 else { return 4 }
        DriverBundle.print3("al bundle (--wasm): ", wasmP.ptr, " + .wit + .mjs + .component.wasm\n")
        0
    }
    private static fun parseBundleKind(_ arg: Str) -> u32 {
        DriverFS.strEquals(arg, "--static-lib") ? 1 : (DriverFS.strEquals(arg, "--shared-lib") ? 2 : (DriverFS.strEquals(arg, "--xcframework") ? 3 : (DriverFS.strEquals(arg, "--app") ? 4 : (DriverFS.strEquals(arg, "--tarball") ? 5 : (DriverFS.strEquals(arg, "--wasm") ? 6 : 0)))))
    }
    private static fun dispatchBundleKind(kind: u32, withSpm: bool, _ selfBin: Str, _ entry: Str, _ name: Str, _ ver: Str, _ outDir: Str) -> i32 {
        switch kind {
            case 1 { DriverBundle.bundleStaticLib(selfBin, entry, name, outDir) }
            case 2 { DriverBundle.bundleSharedLib(selfBin, entry, name, outDir) }
            case 3 { DriverBundle.bundleXcframework(selfBin, entry, name, outDir, withSpm: withSpm) }
            case 4 { DriverBundle.bundleMacApp(selfBin, entry, name, ver, outDir) }
            case 6 { DriverBundle.bundleWasm(selfBin, entry, name, outDir) }
            default { DriverBundle.bundleTarball(selfBin, entry, name, ver, outDir) }
        }
    }
    private static fun validateBundleInputs(_ name: Str, _ ver: Str, _ outDir: Str, _ entry: Str) -> bool { DriverProject.isValidPkgName(name) && DriverProject.isValidVersion(ver) && DriverProject.isSafePath(outDir, allowAbs: true) && DriverProject.isSafePath(entry, allowAbs: true) }

    /// Dispatches `al bundle <--static-lib|--shared-lib|--xcframework [--spm]|--app|--tarball> [-o dist] [entry.al]`.
    pub static fun runBundle(t0: u64, argc: i32, _ argv: Str) -> i32 {
        if DriverProject.hasHelpFlag(argc: argc, argv) { DriverFS.printStr("usage: al bundle <--static-lib|--shared-lib|--xcframework [--spm]|--wasm|--app|--tarball> [-o dist] [entry.al]\n")
            return 0 }
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverProject.resolveSelfBin(argv, &selfBuf)
        let argvPtr = argv as *u64
        var pkgName = Span<u8>(stack: 128)
        var pkgVer = Span<u8>(stack: 64)
        var entryBuf = Span<u8>(stack: 256)
        if !DriverProject.readManifest(&pkgName, &pkgVer, &entryBuf) {
            let _n: usize = DriverFS.copyStr("al_bundle", &pkgName, at: 0)
            let _v: usize = DriverFS.copyStr("0.1.0", &pkgVer, at: 0)
            let _e: usize = DriverFS.copyStr("src/main.al", &entryBuf, at: 0) }
        var kind: u32 = 5
        var withSpm = false
        var outDir: Str = "dist"
        var entryOverride: Str = ""
        var i: i32 = 2
        while i < argc limit 64 {
            let a = argvPtr[i as usize] as Str
            let k: u32 = DriverBundle.parseBundleKind(a)
            if k > 0 { kind = k }
            else if DriverFS.strEquals(a, "--spm") { withSpm = true }
            else if DriverFS.strEquals(a, "-o") && i +% 1 < argc {
                outDir = argvPtr[(i +% 1) as usize] as Str
                i +%= 2
                continue
            } else if (a as *u8)[0] != '-' { entryOverride = a }
            i +%= 1
        }
        let entry: Str = DriverFS.strLength(entryOverride) > 0 ? entryOverride : entryBuf.ptr
        guard DriverBundle.validateBundleInputs(pkgName.ptr, pkgVer.ptr, outDir, entry) else { DriverFS.printStr("al bundle: invalid package name, version, entry, or output path\n")
            return 2 }
        let rc: i32 = DriverBundle.dispatchBundleKind(kind: kind, withSpm: withSpm, selfBin, entry, pkgName.ptr, pkgVer.ptr, outDir)
        if rc == 0 { DriverFS.printStr("al bundle: done (")
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n") }
        rc
    }
    private static fun runRelease(t0: u64, argc: i32, _ argv: Str) -> i32 {
        if DriverProject.hasHelpFlag(argc: argc, argv) { DriverFS.printStr("usage: al release [--tarball|--app|--static-lib|--shared-lib|--xcframework] [-o dist]\n")
            return 0 }
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverProject.resolveSelfBin(argv, &selfBuf)
        let argvPtr = argv as *u64
        var pkgName = Span<u8>(stack: 128)
        var pkgVer = Span<u8>(stack: 64)
        var entry = Span<u8>(stack: 256)
        guard DriverProject.readManifest(&pkgName, &pkgVer, &entry) else { DriverFS.printStr("al release: no al.toml manifest found in cwd\n")
            return 2 }
        guard DriverProject.isValidPkgName(pkgName.ptr) && DriverProject.isValidVersion(pkgVer.ptr) && DriverProject.isSafePath(entry.ptr, allowAbs: false) else { DriverFS.printStr("al release: invalid package name, version, or entry in al.toml\n")
            return 2 }
        guard DriverBundle.runTool3(selfBin, "lint", entry.ptr, "") == 0 else { return 4 }
        guard DriverBundle.runTool3(selfBin, "verify", "--auto", entry.ptr) == 0 else { return 4 }
        guard DriverBundle.runTool3(selfBin, "test", "--auto", entry.ptr) == 0 else { return 4 }
        var bArgs = Span<u64>(stack: 16)
        bArgs[0] = selfBin as u64
        bArgs[1] = "bundle" as u64
        var o: usize = 2
        var hasKind = false
        for i in 2..argc {
            if o >= 13 { break }
            let a = argvPtr[i as usize] as Str
            if DriverBundle.parseBundleKind(a) > 0 { hasKind = true }
            bArgs[o] = a as u64
            o +%= 1
        }
        if !hasKind { bArgs[o] = "--tarball" as u64
            o +%= 1 }
        bArgs[o] = 0
        let rc: i32 = DriverLlvmLink.spawnAndWait(selfBin, bArgs)
        if rc == 0 { DriverBundle.print3("al release: ", pkgName.ptr, " v")
            DriverBundle.print3(pkgVer.ptr, " verified & packaged (", "")
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n") }
        rc
    }

    /// Handles `al new`, `al init`, `al clean`, `al bundle`, `al release`, `al doctor`, and zero-file `al build|run|test|verify|check|lint`.
    pub static fun tryStandalone(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        let docRc: i32 = DriverDoctor.tryStandalone(argc: argc, argv, cmd)
        if docRc >= 0 { return docRc }
        if DriverFS.strEquals(cmd, "bundle") { return DriverBundle.runBundle(t0: t0, argc: argc, argv) }
        if DriverFS.strEquals(cmd, "release") { return DriverBundle.runRelease(t0: t0, argc: argc, argv) }
        DriverProject.tryStandalone(t0: t0, argc: argc, argv, cmd)
    }
}
