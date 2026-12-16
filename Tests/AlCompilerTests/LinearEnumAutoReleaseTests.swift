internal import AlCheck
internal import AlLink
internal import AlParse
internal import Testing

@Suite("Linear Enum Automatic RAII Release")
struct LinearEnumAutoReleaseTests {
    private static let linearEnumSource = #"""
        mod test.linear_enum_auto_release

        pub linear enum Handle {
            case owned(u64)
            case empty

            pub consuming fun release() {
                switch self {
                    case .owned(let ptr) {
                        unsafe {
                            let n: u64 = UnsafeRawBuffer.load<u64>(ptr, at: 0)
                            UnsafeRawBuffer.store<u64>(ptr, at: 0, n +% 1)
                        }
                    }
                    case .empty {}
                }
            }
        }

        pub linear enum AsyncHandle {
            case owned(u64)
            case empty

            pub async consuming fun release() {
                switch self {
                    case .owned(let ptr) {
                        unsafe {
                            let n: u64 = UnsafeRawBuffer.load<u64>(ptr, at: 0)
                            UnsafeRawBuffer.store<u64>(ptr, at: 0, n +% 10)
                        }
                    }
                    case .empty {}
                }
            }
        }

        fun useSyncEnum(_ log: u64) {
            let _a: Handle = Handle.owned(log)
            let _b = Handle.owned(log)
            let c: Handle = Handle.owned(log)
            // Switching on owned linear enum consumes it (must NOT double-release!)
            switch c {
                case .owned(let p) {
                    unsafe {
                        let n: u64 = UnsafeRawBuffer.load<u64>(p, at: 0)
                        UnsafeRawBuffer.store<u64>(p, at: 0, n +% 100)
                    }
                }
                case .empty {}
            }
        }

        async fun useAsyncEnum(_ log: u64) {
            let _x: AsyncHandle = AsyncHandle.owned(log)
        }

        suite "linear enum auto-release" {
            test "sync and async linear enums auto-release and switch consumes without double-release" {
                let log: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 16) }
                defer { unsafe { UnsafeRawBuffer.free(log) } }
                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                useSyncEnum(log)
                await useAsyncEnum(log)
                // 100 (switch c) + 1 (_b) + 1 (_a) + 10 (async _x) = 112
                unsafe { UnsafeRawBuffer.load<u64>(log, at: 0) == 112 }
            }
        }
        """#

    private static let noReleaseSource = """
        mod test.linear_enum_no_release
        pub linear enum MustConsume { case tok }
        fun leak() {
            let _m: MustConsume = MustConsume.tok
        }
        """

    @Test("Linear enums with sync or async release(move self) auto-release cleanly without double-free on switch")
    func testLinearEnumAutoRelease() throws {
        let parsed = try Parser.parse(Self.linearEnumSource)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "check failed: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")

        let bad = Checker.check(try Parser.parse(Self.noReleaseSource))
        #expect(!bad.isValid, "linear enum without release(move self) must fail leak check")
        #expect(bad.diagnostics.contains { $0.message.contains("linear value") })
    }
}
