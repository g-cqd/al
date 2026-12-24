/// `al bundle` Packaging & Distribution Driver (`compiler.driver.al_bundle`).
///
/// Produces production artifacts directly from `al.toml` (or an explicit entry `.al`):
/// - `al bundle --static-lib [-o dist/]`   -> `lib<name>.a` + `<name>.h` + `module.modulemap`
/// - `al bundle --shared-lib [-o dist/]`   -> `lib<name>.dylib`/`.so` + `<name>.h`
/// - `al bundle --xcframework [-o dist/]`  -> `<name>.xcframework` (macOS arm64 + iOS arm64 + iOS Simulator arm64) with auto-generated C11 header & modulemap
/// - `al bundle --app [-o dist/]`          -> macOS `<name>.app` bundle (`Contents/MacOS/<name>` + `Contents/Info.plist`)
/// - `al bundle --tarball [-o dist/]`      -> `<name>-<version>.tar.gz` CLI distribution tarball
mod compiler.driver.al_bundle

use compiler.driver.al_doctor
use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_project

native fun mkdir(_ path: Str, _ mode: i32) -> i32

/// Production artifact packager for static libs, shared libs, Apple XCFrameworks, macOS `.app`s, and CLI tarballs.
pub struct DriverBundle {
    private static fun appendCStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let p = s as *u8
        var i: usize = 0
        for p[i] != 0 limit 4096 {
            if pos[0] +% 1 < out.count {
                out[pos[0]] = p[i]
                pos[0] +%= 1
            }
            i +%= 1
        }
        if pos[0] < out.count {
            out[pos[0]] = 0
        }
    }

    private static fun writeJoined(_ a: Str, _ b: Str, _ c: Str, dst: inout Span<u8>) -> usize {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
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
        var n: usize = 3
        if DriverFS.strLength(a3) > 0 {
            args[n] = a3 as u64
            n +%= 1
        }
        args[n] = 0
        DriverLlvmLink.spawnAndWait(exe, args)
    }

    private static fun runTool5(_ exe: Str, _ a1: Str, _ a2: Str, _ a3: Str, _ a4: Str, _ a5: Str) -> i32 {
        var args = Span<u64>(stack: 8)
        args[0] = exe as u64
        args[1] = a1 as u64
        args[2] = a2 as u64
        args[3] = a3 as u64
        args[4] = a4 as u64
        args[5] = a5 as u64
        args[6] = 0
        DriverLlvmLink.spawnAndWait(exe, args)
    }

    private static fun runBuildObj(_ selfBin: Str, _ target: Str, _ entry: Str, _ outObj: Str) -> i32 {
        var args = Span<u64>(stack: 10)
        args[0] = selfBin as u64
        args[1] = "build-obj" as u64
        args[2] = "-O3" as u64
        args[3] = "--auto" as u64
        args[4] = "--target" as u64
        args[5] = target as u64
        args[6] = "-o" as u64
        args[7] = outObj as u64
        args[8] = entry as u64
        args[9] = 0
        DriverLlvmLink.spawnAndWait(selfBin, args)
    }

    private static fun emitHeaderAndModulemap(_ selfBin: Str, _ entry: Str, _ incDir: Str, _ name: Str) -> i32 {
        let _m: i32 = mkdir(incDir, 493)
        var hdrPath = Span<u8>(stack: 512)
        let _h: usize = DriverBundle.writeJoined(incDir, "/", name, &hdrPath)
        var hdrFull = Span<u8>(stack: 512)
        let _hf: usize = DriverBundle.writeJoined(hdrPath.ptr, ".h", "", &hdrFull)
        let rc: i32 = DriverBundle.runTool5(selfBin, "bindgen", "--c-header", entry, "-o", hdrFull.ptr)
        guard rc == 0 else { return rc }

        var mmPath = Span<u8>(stack: 512)
        let _mp: usize = DriverBundle.writeJoined(incDir, "/module.modulemap", "", &mmPath)
        var mmBuf = Span<u8>(stack: 512)
        var mp = Span<usize>(stack: 1)
        mp[0] = 0
        DriverBundle.appendCStr("module ", &mmBuf, &mp)
        DriverBundle.appendCStr(name, &mmBuf, &mp)
        DriverBundle.appendCStr(" {\n    header \"", &mmBuf, &mp)
        DriverBundle.appendCStr(name, &mmBuf, &mp)
        DriverBundle.appendCStr(".h\"\n    export *\n}\n", &mmBuf, &mp)
        DriverFS.writeFile(mmPath.ptr, mmBuf, byteCount: mp[0]) ? 0 : 1
    }

    private static fun bundleStaticLib(_ selfBin: Str, _ entry: Str, _ name: Str, _ outDir: Str) -> i32 {
        let _m: i32 = mkdir(outDir, 493)
        var objPath = Span<u8>(stack: 512)
        var libPath = Span<u8>(stack: 512)
        var incDir = Span<u8>(stack: 512)
        let _o: usize = DriverBundle.writeJoined(outDir, "/", name, &objPath)
        var objFull = Span<u8>(stack: 512)
        let _of: usize = DriverBundle.writeJoined(objPath.ptr, ".o", "", &objFull)
        let _l: usize = DriverBundle.writeJoined(outDir, "/lib", name, &libPath)
        var libFull = Span<u8>(stack: 512)
        let _lf: usize = DriverBundle.writeJoined(libPath.ptr, ".a", "", &libFull)
        let _id: usize = DriverBundle.writeJoined(outDir, "/include", "", &incDir)

        var bArgs = Span<u64>(stack: 8)
        bArgs[0] = selfBin as u64
        bArgs[1] = "build-obj" as u64
        bArgs[2] = "-O3" as u64
        bArgs[3] = "--auto" as u64
        bArgs[4] = "-o" as u64
        bArgs[5] = objFull.ptr as u64
        bArgs[6] = entry as u64
        bArgs[7] = 0
        guard DriverLlvmLink.spawnAndWait(selfBin, bArgs) == 0 else { return 2 }
        let _rm: i32 = DriverBundle.runTool3("/bin/rm", "-f", libFull.ptr, "")
        guard DriverBundle.runTool3("/usr/bin/ar", "rcs", libFull.ptr, objFull.ptr) == 0 else { return 3 }
        guard DriverBundle.emitHeaderAndModulemap(selfBin, entry, incDir.ptr, name) == 0 else { return 4 }
        DriverFS.printStr("al bundle (--static-lib): ")
        DriverFS.printStr(libFull.ptr)
        DriverFS.printStr(" + ")
        DriverFS.printStr(incDir.ptr)
        DriverFS.printStr("\n")
        0
    }

    private static fun bundleSharedLib(_ selfBin: Str, _ entry: Str, _ name: Str, _ outDir: Str) -> i32 {
        let _m: i32 = mkdir(outDir, 493)
        var libPre = Span<u8>(stack: 512)
        let _lp: usize = DriverBundle.writeJoined(outDir, "/lib", name, &libPre)
        var libFull = Span<u8>(stack: 512)
        let ext: Str = Target.os == .linux ? ".so" : ".dylib"
        let _lf: usize = DriverBundle.writeJoined(libPre.ptr, ext, "", &libFull)
        var incDir = Span<u8>(stack: 512)
        let _id: usize = DriverBundle.writeJoined(outDir, "/include", "", &incDir)

        var bArgs = Span<u64>(stack: 10)
        bArgs[0] = selfBin as u64
        bArgs[1] = "build" as u64
        bArgs[2] = "-O3" as u64
        bArgs[3] = "--auto" as u64
        bArgs[4] = "--shared" as u64
        bArgs[5] = "-o" as u64
        bArgs[6] = libFull.ptr as u64
        bArgs[7] = entry as u64
        bArgs[8] = 0
        guard DriverLlvmLink.spawnAndWait(selfBin, bArgs) == 0 else { return 2 }
        guard DriverBundle.emitHeaderAndModulemap(selfBin, entry, incDir.ptr, name) == 0 else { return 4 }
        DriverFS.printStr("al bundle (--shared-lib): ")
        DriverFS.printStr(libFull.ptr)
        DriverFS.printStr("\n")
        0
    }

    private static fun buildArchArchive(
        _ selfBin: Str, _ target: Str, _ entry: Str, _ outDir: Str, _ sliceTag: Str, libOut: inout Span<u8>
    ) -> i32 {
        var objBase = Span<u8>(stack: 512)
        let _ob: usize = DriverBundle.writeJoined(outDir, "/.xcf_", sliceTag, &objBase)
        var objPath = Span<u8>(stack: 512)
        let _op: usize = DriverBundle.writeJoined(objBase.ptr, ".o", "", &objPath)
        let _lp: usize = DriverBundle.writeJoined(objBase.ptr, ".a", "", &libOut)
        guard DriverBundle.runBuildObj(selfBin, target, entry, objPath.ptr) == 0 else { return 2 }
        let _rm: i32 = DriverBundle.runTool3("/bin/rm", "-f", libOut.ptr, "")
        DriverBundle.runTool3("/usr/bin/ar", "rcs", libOut.ptr, objPath.ptr)
    }

    private static fun bundleXcframework(_ selfBin: Str, _ entry: Str, _ name: Str, _ outDir: Str) -> i32 {
        let _m: i32 = mkdir(outDir, 493)
        var incDir = Span<u8>(stack: 512)
        let _id: usize = DriverBundle.writeJoined(outDir, "/include", "", &incDir)
        guard DriverBundle.emitHeaderAndModulemap(selfBin, entry, incDir.ptr, name) == 0 else { return 4 }

        var macLib = Span<u8>(stack: 512)
        var iosLib = Span<u8>(stack: 512)
        var simLib = Span<u8>(stack: 512)
        guard DriverBundle.buildArchArchive(selfBin, "arm64", entry, outDir, "macos", &macLib) == 0 else { return 2 }
        guard DriverBundle.buildArchArchive(selfBin, "arm64-ios", entry, outDir, "ios", &iosLib) == 0 else { return 2 }
        guard DriverBundle.buildArchArchive(selfBin, "arm64-iossim", entry, outDir, "iossim", &simLib) == 0 else { return 2 }

        var xcfPre = Span<u8>(stack: 512)
        let _xp: usize = DriverBundle.writeJoined(outDir, "/", name, &xcfPre)
        var xcfFull = Span<u8>(stack: 512)
        let _xf: usize = DriverBundle.writeJoined(xcfPre.ptr, ".xcframework", "", &xcfFull)
        let _rmXcf: i32 = DriverBundle.runTool3("/bin/rm", "-rf", xcfFull.ptr, "")

        var xArgs = Span<u64>(stack: 20)
        xArgs[0] = "/usr/bin/xcodebuild" as u64
        xArgs[1] = "-create-xcframework" as u64
        xArgs[2] = "-library" as u64
        xArgs[3] = macLib.ptr as u64
        xArgs[4] = "-headers" as u64
        xArgs[5] = incDir.ptr as u64
        xArgs[6] = "-library" as u64
        xArgs[7] = iosLib.ptr as u64
        xArgs[8] = "-headers" as u64
        xArgs[9] = incDir.ptr as u64
        xArgs[10] = "-library" as u64
        xArgs[11] = simLib.ptr as u64
        xArgs[12] = "-headers" as u64
        xArgs[13] = incDir.ptr as u64
        xArgs[14] = "-output" as u64
        xArgs[15] = xcfFull.ptr as u64
        xArgs[16] = 0
        guard DriverLlvmLink.spawnAndWait("/usr/bin/xcodebuild", xArgs) == 0 else { return 5 }
        DriverFS.printStr("al bundle (--xcframework): ")
        DriverFS.printStr(xcfFull.ptr)
        DriverFS.printStr("\n")
        0
    }

    private static fun writeAppPlist(_ plistPath: Str, _ name: Str, _ version: Str) -> bool {
        var buf = Span<u8>(stack: 1024)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverBundle.appendCStr("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\"><dict>\n", &buf, &pos)
        DriverBundle.appendCStr("  <key>CFBundleName</key><string>", &buf, &pos)
        DriverBundle.appendCStr(name, &buf, &pos)
        DriverBundle.appendCStr("</string>\n  <key>CFBundleExecutable</key><string>", &buf, &pos)
        DriverBundle.appendCStr(name, &buf, &pos)
        DriverBundle.appendCStr("</string>\n  <key>CFBundleIdentifier</key><string>dev.al.", &buf, &pos)
        DriverBundle.appendCStr(name, &buf, &pos)
        DriverBundle.appendCStr("</string>\n  <key>CFBundleShortVersionString</key><string>", &buf, &pos)
        DriverBundle.appendCStr(version, &buf, &pos)
        DriverBundle.appendCStr("</string>\n  <key>CFBundlePackageType</key><string>APPL</string>\n</dict></plist>\n", &buf, &pos)
        DriverFS.writeFile(plistPath, buf, byteCount: pos[0])
    }

    private static fun bundleMacApp(_ selfBin: Str, _ entry: Str, _ name: Str, _ version: Str, _ outDir: Str) -> i32 {
        let _m0: i32 = mkdir(outDir, 493)
        var appPre = Span<u8>(stack: 512)
        let _ap: usize = DriverBundle.writeJoined(outDir, "/", name, &appPre)
        var appDir = Span<u8>(stack: 512)
        let _ad: usize = DriverBundle.writeJoined(appPre.ptr, ".app", "", &appDir)
        var contentsDir = Span<u8>(stack: 512)
        let _cd: usize = DriverBundle.writeJoined(appDir.ptr, "/Contents", "", &contentsDir)
        var macosDir = Span<u8>(stack: 512)
        let _md: usize = DriverBundle.writeJoined(contentsDir.ptr, "/MacOS", "", &macosDir)
        var exePath = Span<u8>(stack: 512)
        let _ep: usize = DriverBundle.writeJoined(macosDir.ptr, "/", name, &exePath)
        var plistPath = Span<u8>(stack: 512)
        let _pp: usize = DriverBundle.writeJoined(contentsDir.ptr, "/Info.plist", "", &plistPath)

        let _m1: i32 = mkdir(appDir.ptr, 493)
        let _m2: i32 = mkdir(contentsDir.ptr, 493)
        let _m3: i32 = mkdir(macosDir.ptr, 493)
        var bArgs = Span<u64>(stack: 8)
        bArgs[0] = selfBin as u64
        bArgs[1] = "build" as u64
        bArgs[2] = "-O3" as u64
        bArgs[3] = "--auto" as u64
        bArgs[4] = "-o" as u64
        bArgs[5] = exePath.ptr as u64
        bArgs[6] = entry as u64
        bArgs[7] = 0
        guard DriverLlvmLink.spawnAndWait(selfBin, bArgs) == 0 else { return 2 }
        guard DriverBundle.writeAppPlist(plistPath.ptr, name, version) else { return 4 }
        DriverFS.printStr("al bundle (--app): ")
        DriverFS.printStr(appDir.ptr)
        DriverFS.printStr("\n")
        0
    }

    private static fun bundleTarball(_ selfBin: Str, _ entry: Str, _ name: Str, _ version: Str, _ outDir: Str) -> i32 {
        let _m0: i32 = mkdir(outDir, 493)
        var stagePre = Span<u8>(stack: 512)
        let _sp: usize = DriverBundle.writeJoined(name, "-", version, &stagePre)
        var stageDir = Span<u8>(stack: 512)
        let _sd: usize = DriverBundle.writeJoined(outDir, "/", stagePre.ptr, &stageDir)
        var binDir = Span<u8>(stack: 512)
        let _bd: usize = DriverBundle.writeJoined(stageDir.ptr, "/bin", "", &binDir)
        var exePath = Span<u8>(stack: 512)
        let _ep: usize = DriverBundle.writeJoined(binDir.ptr, "/", name, &exePath)
        var tarPath = Span<u8>(stack: 512)
        let _tp: usize = DriverBundle.writeJoined(stageDir.ptr, ".tar.gz", "", &tarPath)

        let _m1: i32 = mkdir(stageDir.ptr, 493)
        let _m2: i32 = mkdir(binDir.ptr, 493)
        var bArgs = Span<u64>(stack: 8)
        bArgs[0] = selfBin as u64
        bArgs[1] = "build" as u64
        bArgs[2] = "-O3" as u64
        bArgs[3] = "--auto" as u64
        bArgs[4] = "-o" as u64
        bArgs[5] = exePath.ptr as u64
        bArgs[6] = entry as u64
        bArgs[7] = 0
        guard DriverLlvmLink.spawnAndWait(selfBin, bArgs) == 0 else { return 2 }
        guard DriverBundle.runTool5("/usr/bin/tar", "-czf", tarPath.ptr, "-C", outDir, stagePre.ptr) == 0 else { return 5 }
        DriverFS.printStr("al bundle (--tarball): ")
        DriverFS.printStr(tarPath.ptr)
        DriverFS.printStr("\n")
        0
    }

    private static fun parseBundleKind(_ arg: Str) -> u32 {
        if DriverFS.strEquals(arg, "--static-lib") { return 1 }
        if DriverFS.strEquals(arg, "--shared-lib") { return 2 }
        if DriverFS.strEquals(arg, "--xcframework") { return 3 }
        if DriverFS.strEquals(arg, "--app") { return 4 }
        if DriverFS.strEquals(arg, "--tarball") { return 5 }
        0
    }

    private static fun runRelease(t0: u64, argc: i32, _ argv: Str) -> i32 {
        let argvPtr = argv as *u64
        let selfBin = argvPtr[0] as Str
        var pkgName = Span<u8>(stack: 128)
        var pkgVer = Span<u8>(stack: 64)
        var entry = Span<u8>(stack: 256)
        guard DriverProject.readManifest(&pkgName, &pkgVer, &entry) else {
            DriverFS.printStr("al release: no al.toml manifest found in cwd\n")
            return 2
        }
        guard DriverBundle.runTool3(selfBin, "lint", entry.ptr, "") == 0 else { return 4 }
        guard DriverBundle.runTool3(selfBin, "verify", "--auto", entry.ptr) == 0 else { return 4 }
        guard DriverBundle.runTool3(selfBin, "test", "--auto", entry.ptr) == 0 else { return 4 }
        var bArgs = Span<u64>(stack: 16)
        bArgs[0] = selfBin as u64
        bArgs[1] = "bundle" as u64
        var o: usize = 2
        var hasKind: bool = false
        for i in 2..argc {
            if o >= 13 { break }
            let a = argvPtr[i as usize] as Str
            if DriverBundle.parseBundleKind(a) > 0 { hasKind = true }
            bArgs[o] = a as u64
            o +%= 1
        }
        if !hasKind {
            bArgs[o] = "--tarball" as u64
            o +%= 1
        }
        bArgs[o] = 0
        let rc: i32 = DriverLlvmLink.spawnAndWait(selfBin, bArgs)
        if rc == 0 {
            DriverFS.printStr("al release: ")
            DriverFS.printStr(pkgName.ptr)
            DriverFS.printStr(" v")
            DriverFS.printStr(pkgVer.ptr)
            DriverFS.printStr(" verified & packaged (")
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n")
        }
        rc
    }

    /// Handles `al new`, `al init`, `al clean`, `al bundle`, `al release`, `al doctor`, and zero-file `al build|run|test|verify|check|lint`.
    pub static fun tryStandalone(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        let docRc: i32 = DriverDoctor.tryStandalone(cmd)
        if docRc >= 0 { return docRc }
        if DriverFS.strEquals(cmd, "bundle") {
            return DriverBundle.runBundle(t0: t0, argc: argc, argv)
        }
        if DriverFS.strEquals(cmd, "release") {
            return DriverBundle.runRelease(t0: t0, argc: argc, argv)
        }
        DriverProject.tryStandalone(t0: t0, argc: argc, argv, cmd)
    }
    pub static fun runBundle(t0: u64, argc: i32, _ argv: Str) -> i32 {
        let argvPtr = argv as *u64
        let selfBin = argvPtr[0] as Str
        var pkgName = Span<u8>(stack: 128)
        var pkgVer = Span<u8>(stack: 64)
        var entryBuf = Span<u8>(stack: 256)
        let hasMan: bool = DriverProject.readManifest(&pkgName, &pkgVer, &entryBuf)
        if !hasMan {
            let _n: usize = DriverFS.copyStr("al_bundle", &pkgName, at: 0)
            let _v: usize = DriverFS.copyStr("0.1.0", &pkgVer, at: 0)
            let _e: usize = DriverFS.copyStr("src/main.al", &entryBuf, at: 0)
        }
        var kind: u32 = 5
        var outDir: Str = "dist"
        var entryOverride: Str = ""
        var i: i32 = 2
        for i < argc limit 64 {
            let a = argvPtr[i as usize] as Str
            let k: u32 = DriverBundle.parseBundleKind(a)
            if k > 0 {
                kind = k
            } else if DriverFS.strEquals(a, "-o") && i +% 1 < argc {
                outDir = argvPtr[(i +% 1) as usize] as Str
                i +%= 2
                continue
            } else if (a as *u8)[0] != '-' {
                entryOverride = a
            }
            i +%= 1
        }
        let entry: Str = DriverFS.strLength(entryOverride) > 0 ? entryOverride : entryBuf.ptr
        var rc: i32 = 1
        switch kind {
            case 1 { rc = DriverBundle.bundleStaticLib(selfBin, entry, pkgName.ptr, outDir) }
            case 2 { rc = DriverBundle.bundleSharedLib(selfBin, entry, pkgName.ptr, outDir) }
            case 3 { rc = DriverBundle.bundleXcframework(selfBin, entry, pkgName.ptr, outDir) }
            case 4 { rc = DriverBundle.bundleMacApp(selfBin, entry, pkgName.ptr, pkgVer.ptr, outDir) }
            default { rc = DriverBundle.bundleTarball(selfBin, entry, pkgName.ptr, pkgVer.ptr, outDir) }
        }
        if rc == 0 {
            DriverFS.printStr("al bundle: done (")
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n")
        }
        rc
    }
}
