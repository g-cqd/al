internal import Foundation
internal import Synchronization

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#endif

extension AlTestRunner {
    private static let orcWorkerPathLock = Mutex<String?>(nil)

    /// Path to the `al` CLI executable for spawning crash-isolated persistent ORC JIT worker processes.
    /// Set by `AlCLI.main()` (remains `nil` inside `xctest`, where `lli` / AOT paths are used).
    public static var orcWorkerExecutablePath: String? {
        get { orcWorkerPathLock.withLock { $0 } }
        set { orcWorkerPathLock.withLock { $0 = newValue } }
    }

    /// Shuts down and reaps all idle persistent ORC JIT worker processes cleanly before CLI exit.
    public static func shutdownOrcWorkerPool() {
        #if os(macOS)
            OrcWorkerPool.shared.shutdownAll()
        #endif
    }

    #if os(macOS)
        /// Persistent crash-isolated worker loop executed by `al --internal-orc-worker <resultFD>`.
        /// Loads `libLLVM.dylib` ONCE, then executes LLVM IR test suites sequentially in fresh
        /// `LLVMOrcSession`s streamed over stdin, writing sentinel-tagged results to `resultFD`.
        public static func runOrcWorkerLoop(resultFD: Int32) -> Never {
            guard resultFD > 2, InProcessLLVM.isAvailable else { _exit(2) }
            _ = fcntl(resultFD, F_SETNOSIGPIPE, 1)
            while let header = readHeaderLine(fd: STDIN_FILENO) {
                let parts = header.split(separator: "\t", omittingEmptySubsequences: false)
                guard parts.count == 4,
                    let byteLen = Int(parts[0]), byteLen > 0, byteLen <= 64 * 1024 * 1024,
                    let slotOffset = Int(parts[2])
                else {
                    _exit(3)
                }
                let sentinel = String(parts[1])
                let origIndices = parts[3].split(separator: ",").compactMap { Int($0) }
                guard let irBytes = readExactBytes(fd: STDIN_FILENO, count: byteLen) else {
                    _exit(4)
                }
                let llvmIR = String(decoding: irBytes, as: UTF8.self)
                executeOrcWorkerJob(
                    llvmIR: llvmIR,
                    sentinel: sentinel,
                    slotOffset: slotOffset,
                    origIndices: origIndices,
                    resultFD: resultFD
                )
            }
            _exit(0)
        }

        private static func executeOrcWorkerJob(
            llvmIR: String,
            sentinel: String,
            slotOffset: Int,
            origIndices: [Int],
            resultFD: Int32
        ) {
            let session: LLVMOrcSession
            do {
                session = try LLVMOrcSession(llvmIR: llvmIR)
            } catch {
                writeAll(fd: resultFD, string: "\(sentinel) JIT_FALLBACK\n")
                return
            }
            defer {
                if let shutdownPtr = try? session.lookup("__al_tg_pool_shutdown") {
                    typealias ShutdownFn = @convention(c) () -> Void
                    unsafeBitCast(shutdownPtr, to: ShutdownFn.self)()
                }
            }

            typealias TestFn = @convention(c) () -> Bool
            typealias FailMsgFn = @convention(c) () -> UnsafePointer<CChar>?

            var testFns: [TestFn] = []
            testFns.reserveCapacity(origIndices.count)
            for origIdx in origIndices {
                guard let ptr = try? session.lookup("__al_test_\(origIdx)") else {
                    writeAll(fd: resultFD, string: "\(sentinel) JIT_FALLBACK\n")
                    return
                }
                testFns.append(unsafeBitCast(ptr, to: TestFn.self))
            }

            let failMsgFn: FailMsgFn? = (try? session.lookup("__al_test_failure_message"))
                .map { unsafeBitCast($0, to: FailMsgFn.self) }

            for (localIdx, fn) in testFns.enumerated() {
                let slotIdx = slotOffset + localIdx
                let t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                let passed = fn()
                let t1 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                let micros = t1 >= t0 ? (t1 - t0) / 1_000 : 0
                if passed {
                    writeAll(fd: resultFD, string: "\(sentinel) \(slotIdx) PASS \(micros)\n")
                } else {
                    let rawMsg = failMsgFn?().map { String(cString: $0) } ?? ""
                    let cleanMsg =
                        rawMsg
                        .replacingOccurrences(of: "\r", with: " ")
                        .replacingOccurrences(of: "\n", with: " ")
                        .trimmingCharacters(in: .whitespaces)
                    if cleanMsg.isEmpty {
                        writeAll(fd: resultFD, string: "\(sentinel) \(slotIdx) FAIL \(micros)\n")
                    } else {
                        writeAll(fd: resultFD, string: "\(sentinel) \(slotIdx) FAIL \(micros) \(cleanMsg)\n")
                    }
                }
            }
            writeAll(fd: resultFD, string: "\(sentinel) DONE\n")
        }

        static func tryRunViaOrcWorkerPool(
            executablePath: String,
            llvmIR: String,
            cases: [(origIndex: Int, item: FlattenedCase)],
            sentinel: String
        ) -> [AlTestOutcome]? {
            guard !llvmIR.contains("define i32 @main("),
                !llvmIR.contains("define void @main("),
                !llvmIR.contains("@fork(")
            else { return nil }

            var results: [Int: AlTestOutcome] = [:]
            var startSlot = 0
            while startSlot < cases.count {
                let slice = Array(cases[startSlot...])
                guard
                    let run = OrcWorkerPool.shared.runSlice(
                        executablePath: executablePath,
                        llvmIR: llvmIR,
                        origIndices: slice.map(\.origIndex),
                        slotOffset: startSlot,
                        sentinel: sentinel
                    )
                else { return nil }

                if run.needsFallback { return nil }
                let prefix = "\(sentinel) "
                for line in run.lines where line.hasPrefix(prefix) {
                    let parts = line.dropFirst(prefix.count).split(separator: " ", maxSplits: 3)
                    guard parts.count >= 3, let idx = Int(parts[0]), idx >= startSlot, idx < cases.count else {
                        continue
                    }
                    let item = cases[idx].item
                    let msgRaw =
                        parts.count >= 4 ? String(parts[3]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
                    results[idx] = AlTestOutcome(
                        name: item.displayName,
                        passed: parts[1] == "PASS",
                        isSerialized: item.isSerialized,
                        isAsync: item.isAsync,
                        isThrows: item.isThrows,
                        durationMicros: UInt64(parts[2]) ?? 0,
                        failureMessage: msgRaw.isEmpty ? nil : msgRaw
                    )
                }
                if run.completed && run.lines.count == slice.count { break }

                let crashedSlot = (startSlot ..< cases.count).first { results[$0] == nil } ?? startSlot
                let crashedItem = cases[crashedSlot].item
                let reason: String =
                    if run.terminationStatus < 0 {
                        "crashed with \(signalDescription(-run.terminationStatus))"
                    } else if run.terminationStatus > 128 {
                        "crashed with \(signalDescription(run.terminationStatus - 128))"
                    } else {
                        "exited abnormally (status \(run.terminationStatus))"
                    }
                results[crashedSlot] = AlTestOutcome(
                    name: crashedItem.displayName,
                    passed: false,
                    isSerialized: crashedItem.isSerialized,
                    isAsync: crashedItem.isAsync,
                    isThrows: crashedItem.isThrows,
                    durationMicros: 0,
                    failureMessage: reason
                )
                startSlot = crashedSlot + 1
            }

            return cases.enumerated()
                .map { idx, entry in
                    results[idx]
                        ?? AlTestOutcome(
                            name: entry.item.displayName,
                            passed: false,
                            isSerialized: entry.item.isSerialized,
                            isAsync: entry.item.isAsync,
                            isThrows: entry.item.isThrows
                        )
                }
        }

        private static func readHeaderLine(fd: Int32) -> String? {
            var buf: [UInt8] = []
            buf.reserveCapacity(128)
            var ch: UInt8 = 0
            while true {
                let n = read(fd, &ch, 1)
                if n == 0 { return buf.isEmpty ? nil : String(decoding: buf, as: UTF8.self) }
                if n < 0 {
                    if errno == EINTR { continue }
                    return nil
                }
                if ch == 0x0A { return String(decoding: buf, as: UTF8.self) }
                buf.append(ch)
                if buf.count > 65_536 { return nil }
            }
        }

        private static func readExactBytes(fd: Int32, count: Int) -> [UInt8]? {
            var buf = [UInt8](repeating: 0, count: count)
            var offset = 0
            while offset < count {
                let n = buf.withUnsafeMutableBytes { raw -> Int in
                    guard let base = raw.baseAddress else { return -1 }
                    return read(fd, base.advanced(by: offset), count - offset)
                }
                if n == 0 { return nil }
                if n < 0 {
                    if errno == EINTR { continue }
                    return nil
                }
                offset += n
            }
            return buf
        }

        @discardableResult
        static func writeAll(fd: Int32, string: String) -> Bool {
            let bytes = Array(string.utf8)
            return writeAll(fd: fd, bytes: bytes)
        }

        @discardableResult
        static func writeAll(fd: Int32, bytes: [UInt8]) -> Bool {
            var offset = 0
            while offset < bytes.count {
                let n = bytes.withUnsafeBytes { raw -> Int in
                    guard let base = raw.baseAddress else { return -1 }
                    return write(fd, base.advanced(by: offset), bytes.count - offset)
                }
                if n <= 0 {
                    if n < 0, errno == EINTR { continue }
                    return false
                }
                offset += n
            }
            return true
        }
    #endif
}

#if os(macOS)
    private final class OrcWorkerProcess {
        /// Serializes `pipe()` + `FD_CLOEXEC` + `posix_spawn()` so concurrent worker launches can never
        /// inherit each other's pipe descriptors (preventing EOF deadlocks on crashing tests).
        private static let spawnLock = NSLock()
        private static let childResultFD: Int32 = 3

        let pid: pid_t
        let stdinFD: Int32
        let resultFD: Int32
        private var closed = false

        init?(executablePath: String) {
            Self.spawnLock.lock()
            defer { Self.spawnLock.unlock() }

            var inPipe: [Int32] = [-1, -1]
            var resPipe: [Int32] = [-1, -1]
            guard pipe(&inPipe) == 0 else { return nil }
            guard pipe(&resPipe) == 0 else {
                close(inPipe[0])
                close(inPipe[1])
                return nil
            }
            // Mark ALL 4 pipe ends FD_CLOEXEC and disable SIGPIPE on write ends.
            _ = fcntl(inPipe[0], F_SETFD, FD_CLOEXEC)
            _ = fcntl(inPipe[1], F_SETFD, FD_CLOEXEC)
            _ = fcntl(resPipe[0], F_SETFD, FD_CLOEXEC)
            _ = fcntl(resPipe[1], F_SETFD, FD_CLOEXEC)
            _ = fcntl(inPipe[1], F_SETNOSIGPIPE, 1)
            _ = fcntl(resPipe[1], F_SETNOSIGPIPE, 1)

            let devNull = open("/dev/null", O_WRONLY | O_CLOEXEC)
            var actions: posix_spawn_file_actions_t?
            var attr: posix_spawnattr_t?
            posix_spawn_file_actions_init(&actions)
            posix_spawnattr_init(&attr)
            defer {
                posix_spawn_file_actions_destroy(&actions)
                posix_spawnattr_destroy(&attr)
                if devNull >= 0 { close(devNull) }
            }
            // Belt-and-suspenders: close EVERY FD by default except 0, 1, 2, and childResultFD (3).
            _ = posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))
            posix_spawn_file_actions_adddup2(&actions, inPipe[0], STDIN_FILENO)
            if devNull >= 0 {
                posix_spawn_file_actions_adddup2(&actions, devNull, STDOUT_FILENO)
                posix_spawn_file_actions_adddup2(&actions, devNull, STDERR_FILENO)
            }
            posix_spawn_file_actions_adddup2(&actions, resPipe[1], Self.childResultFD)

            let argvStrings = [executablePath, "--internal-orc-worker", "\(Self.childResultFD)"]
            var cArgs: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) }
            cArgs.append(nil)
            defer { for p in cArgs { if let p { free(p) } } }

            var childPID: pid_t = 0
            let rc = posix_spawn(&childPID, executablePath, &actions, &attr, &cArgs, environ)
            close(inPipe[0])
            close(resPipe[1])
            guard rc == 0 else {
                close(inPipe[1])
                close(resPipe[0])
                return nil
            }
            self.pid = childPID
            self.stdinFD = inPipe[1]
            self.resultFD = resPipe[0]
        }

        deinit {
            terminateAndReap()
        }

        func terminateAndReap() {
            guard !closed else { return }
            closed = true
            close(stdinFD)
            close(resultFD)
            var st: Int32 = 0
            _ = waitpid(pid, &st, 0)
        }

        func waitForCrashStatus() -> Int32 {
            guard !closed else { return 1 }
            closed = true
            close(stdinFD)
            close(resultFD)
            var st: Int32 = 0
            while waitpid(pid, &st, 0) < 0 {
                if errno != EINTR { return 1 }
            }
            let sig = st & 0x7f
            if sig != 0 { return -sig }
            return (st >> 8) & 0xff
        }

        func readResultLines(sentinel: String) -> (completed: Bool, needsFallback: Bool, lines: [String]) {
            let doneLine = "\(sentinel) DONE"
            let fallbackLine = "\(sentinel) JIT_FALLBACK"
            var lines: [String] = []
            var pending: [UInt8] = []
            var chunk = [UInt8](repeating: 0, count: 4096)
            while true {
                let n = chunk.withUnsafeMutableBytes { raw -> Int in
                    guard let base = raw.baseAddress else { return -1 }
                    return read(resultFD, base, 4096)
                }
                if n == 0 {
                    if !pending.isEmpty {
                        let tail = String(decoding: pending, as: UTF8.self)
                        if tail == doneLine { return (true, false, lines) }
                        if tail == fallbackLine { return (true, true, lines) }
                        lines.append(tail)
                    }
                    return (false, false, lines)
                }
                if n < 0 {
                    if errno == EINTR { continue }
                    return (false, false, lines)
                }
                for i in 0 ..< n {
                    let b = chunk[i]
                    if b == 0x0A {
                        let line = String(decoding: pending, as: UTF8.self)
                        pending.removeAll(keepingCapacity: true)
                        if line == doneLine { return (true, false, lines) }
                        if line == fallbackLine { return (true, true, lines) }
                        lines.append(line)
                    } else {
                        pending.append(b)
                    }
                }
            }
        }
    }

    private final class OrcWorkerPool: @unchecked Sendable {
        static let shared = OrcWorkerPool()
        private let maxWorkers = max(2, min(8, ProcessInfo.processInfo.activeProcessorCount))
        private let semaphore: DispatchSemaphore
        private let lock = NSLock()
        private var idleWorkers: [OrcWorkerProcess] = []

        private init() {
            self.semaphore = DispatchSemaphore(value: maxWorkers)
        }

        struct SliceRun {
            let completed: Bool
            let needsFallback: Bool
            let lines: [String]
            let terminationStatus: Int32
        }

        func runSlice(
            executablePath: String,
            llvmIR: String,
            origIndices: [Int],
            slotOffset: Int,
            sentinel: String
        ) -> SliceRun? {
            semaphore.wait()
            defer { semaphore.signal() }

            let irBytes = Array(llvmIR.utf8)
            let csv = origIndices.map(String.init).joined(separator: ",")
            let header = "\(irBytes.count)\t\(sentinel)\t\(slotOffset)\t\(csv)\n"

            // If a reused idle worker died between jobs, EPIPE fails writeAll cleanly (F_SETNOSIGPIPE);
            // retry once on a fresh worker before falling back.
            for attempt in 0 ..< 2 {
                let (worker, wasReused) = checkoutWorker(executablePath: executablePath, allowReuse: attempt == 0)
                guard let worker else { return nil }
                guard AlTestRunner.writeAll(fd: worker.stdinFD, string: header),
                    AlTestRunner.writeAll(fd: worker.stdinFD, bytes: irBytes)
                else {
                    _ = worker.waitForCrashStatus()
                    if wasReused { continue }
                    return nil
                }

                let (completed, needsFallback, lines) = worker.readResultLines(sentinel: sentinel)
                if completed {
                    returnWorker(worker)
                    return SliceRun(completed: true, needsFallback: needsFallback, lines: lines, terminationStatus: 0)
                }
                let status = worker.waitForCrashStatus()
                return SliceRun(completed: false, needsFallback: false, lines: lines, terminationStatus: status)
            }
            return nil
        }

        func shutdownAll() {
            lock.lock()
            let workers = idleWorkers
            idleWorkers.removeAll()
            lock.unlock()
            for w in workers {
                w.terminateAndReap()
            }
        }

        private func checkoutWorker(
            executablePath: String,
            allowReuse: Bool
        ) -> (worker: OrcWorkerProcess?, wasReused: Bool) {
            if allowReuse {
                lock.lock()
                let existing = idleWorkers.popLast()
                lock.unlock()
                if let existing { return (existing, true) }
            }
            return (OrcWorkerProcess(executablePath: executablePath), false)
        }

        private func returnWorker(_ worker: OrcWorkerProcess) {
            lock.lock()
            if idleWorkers.count < maxWorkers {
                idleWorkers.append(worker)
                lock.unlock()
            } else {
                lock.unlock()
                worker.terminateAndReap()
            }
        }
    }
#endif
