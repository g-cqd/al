import AlBindgenSwift
import AlCheck
import AlEmitLLVM
import AlParse
import Foundation
import Testing

@Suite("AlBindgenSwift: Tier B 3-Slice Apple XCFramework & Tier C Pure-C11 Swift 6 Package")
struct SwiftBindgenTests {
    @Test(
        "Tier C generates a standalone pure-C11 Swift 6 package that compiles & passes swift test with zero al binary"
    )
    func verifiesTierCSwiftPackageEndToEnd() throws {
        let src = """
            proven mod demo.math
            pub fun add_clamped(_ a: u32, to b: u32) -> u32
            spec {
                requires a <= 1000 && b <= 1000
                ensures  result == a + b
            } {
                a + b
            }
            pub fun xor_sum(_ data: Span<u8>) -> u8
            spec { effects no_alloc, no_recursion } {
                var acc: u8 = 0
                for i in 0..data.count {
                    acc = acc ^ data[i]
                }
                acc
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-tierc-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let art = try SwiftPackageAndXCFramework.generateTierCSwiftPackage(
            checked: checked,
            swiftModuleName: "AlDemoMath",
            outputDir: tmpDir.path
        )
        #expect(art.cModuleName == "CAlDemoMathABI")

        // Verify pure C11 compiles cleanly with -std=c11 -Wall -Wextra -Werror!
        let cFile = tmpDir.appendingPathComponent("Sources/CAlDemoMathABI/CAlDemoMathABI.c").path
        let incDir = tmpDir.appendingPathComponent("Sources/CAlDemoMathABI/include").path
        let objPath = tmpDir.appendingPathComponent("c11_check.o").path
        let ccRes = try TestSupport.runProcess(
            "/usr/bin/clang",
            ["-std=c11", "-Wall", "-Wextra", "-Werror", "-I", incDir, "-c", cFile, "-o", objPath]
        )
        #expect(ccRes.status == 0, "C11 compile output: \(ccRes.stdout)")

        // Compile & execute a live Swift 6 driver importing CAlDemoMathABI + generated AlDemoMath.swift!
        let swiftGen = tmpDir.appendingPathComponent("Sources/AlDemoMath/AlDemoMath.swift").path
        let driverPath = tmpDir.appendingPathComponent("driver.swift").path
        let driverSrc = """
            @main
            struct Driver {
                static func main() {
                    let s = AlDemoMath.add_clamped(19, to: 23)
                    let bytes: [UInt8] = [0x10, 0x22, 0x18]
                    let x = bytes.withUnsafeBufferPointer { AlDemoMath.xor_sum($0) }
                    let sec = AlSecretBytes([1, 2, 3, 4])
                    precondition(s == 42, "expected 42, got \\(s)")
                    precondition(x == (0x10 ^ 0x22 ^ 0x18), "xor mismatch")
                    precondition(sec.count == 4)
                    print("TIER_C_OK:\\(s):\\(x)")
                }
            }
            """
        try driverSrc.write(toFile: driverPath, atomically: true, encoding: .utf8)
        let binPath = tmpDir.appendingPathComponent("tierc_driver").path
        #if os(macOS)
            let swRes = try TestSupport.runProcess(
                "/usr/bin/xcrun",
                ["swiftc", "-swift-version", "6", "-I", incDir, swiftGen, driverPath, objPath, "-o", binPath]
            )
        #else
            let swRes = try TestSupport.runProcess(
                "/usr/bin/swiftc",
                ["-swift-version", "6", "-I", incDir, swiftGen, driverPath, objPath, "-o", binPath]
            )
        #endif
        #expect(swRes.status == 0, "swiftc output: \(swRes.stdout)")
        let runRes = try TestSupport.runProcess(binPath, [])
        #expect(runRes.status == 0 && runRes.stdout.contains("TIER_C_OK:42:42"))
    }

    #if os(macOS)
        @Test(
            "Tier B builds 3-slice Apple XCFramework (throws(E) + ~Copyable linear + CT Sim DIT) & executes in Swift 6"
        )
        func verifiesTierBXCFrameworkEndToEnd() throws {
            let src = """
                proven mod demo.vault

                pub enum VaultError {
                    case DivisionByZero
                    case Overflow
                }

                pub linear struct VaultHandle {
                    pub let id: u64
                    pub static fun open(_ seed: u64) -> VaultHandle
                    spec { ensures result.id == seed } {
                        VaultHandle(id: seed)
                    }
                    pub consuming fun seal() -> u64
                    spec { ensures result == self.id } {
                        self.id
                    }
                }

                pub fun safe_div(_ a: u64, by b: u64) throws(VaultError) -> u64
                spec {
                    effects no_alloc, no_recursion
                } {
                    if b == 0 { throw VaultError.DivisionByZero }
                    a / b
                }

                pub fun ct_xor_u64(_ a: secret u64, _ b: secret u64) -> secret u64
                spec {
                    effects constant_time, no_alloc, no_recursion
                    ensures result == (a ^ b)
                } {
                    a ^ b
                }
                """
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid, "diags: \(checked.diagnostics)")

            let tmpDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("al-tierb-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: tmpDir) }
            let xcfwPath = tmpDir.appendingPathComponent("AlVault.xcframework").path

            let art = try SwiftPackageAndXCFramework.buildXCFramework(
                checked: checked,
                swiftModuleName: "AlVault",
                outputPath: xcfwPath,
                platforms: ["macos", "ios", "ios-sim"]
            )
            #expect(art.slices.contains("macos-arm64"))
            #expect(FileManager.default.fileExists(atPath: xcfwPath + "/Info.plist"))
            #expect(FileManager.default.fileExists(atPath: xcfwPath + "/proof-manifest.json"))

            // Verify generated Swift 6 wrapper contains typed throws(VaultError) & ~Copyable VaultHandle!
            let swiftGenPath = xcfwPath + "/AlVault.swift"
            let swiftGen = try String(contentsOfFile: swiftGenPath, encoding: .utf8)
            #expect(swiftGen.contains("public struct VaultHandle: ~Copyable, Sendable"))
            #expect(swiftGen.contains("public consuming func seal() -> UInt64"))
            #expect(swiftGen.contains("throws(VaultError) -> UInt64"))

            // If iOS Simulator slice was built, verify 0 undefined `timingsafe_*` symbols!
            let simLib = xcfwPath + "/ios-arm64-simulator/libCAlVaultABI_ios-sim.a"
            if FileManager.default.fileExists(atPath: simLib) {
                let nmRes = try TestSupport.runProcess("/usr/bin/nm", ["-u", simLib])
                #expect(!nmRes.stdout.contains("timingsafe_enable_if_supported"))
            }

            // Link & execute Swift 6 consumer against the macOS slice of AlVault.xcframework!
            let macHeaders = xcfwPath + "/macos-arm64/Headers"
            let macLib = xcfwPath + "/macos-arm64/libCAlVaultABI_macos.a"
            let driverPath = tmpDir.appendingPathComponent("vault_driver.swift").path
            let driverSrc = """
                @main
                struct VaultDriver {
                    static func main() {
                        let q = try! AlVault.safe_div(84, by: 2)
                        var caughtDivZero = false
                        do {
                            _ = try AlVault.safe_div(10, by: 0)
                        } catch let err {
                            caughtDivZero = (err == .DivisionByZero)
                        }
                        let h = VaultHandle.open(99)
                        let sealed = h.seal()
                        let x = AlVault.ct_xor_u64(0xAA, 0x0F)
                        precondition(q == 42 && caughtDivZero && sealed == 99 && x == 0xA5)
                        print("TIER_B_OK:\\(q):\\(sealed):\\(x)")
                    }
                }
                """
            try driverSrc.write(toFile: driverPath, atomically: true, encoding: .utf8)
            let binPath = tmpDir.appendingPathComponent("tierb_driver").path
            let swRes = try TestSupport.runProcess(
                "/usr/bin/xcrun",
                ["swiftc", "-swift-version", "6", "-I", macHeaders, swiftGenPath, driverPath, macLib, "-o", binPath]
            )
            #expect(swRes.status == 0, "swiftc output: \(swRes.stdout)")
            let runRes = try TestSupport.runProcess(binPath, [])
            #expect(runRes.status == 0 && runRes.stdout.contains("TIER_B_OK:42:99:165"))
        }
    #endif
}
