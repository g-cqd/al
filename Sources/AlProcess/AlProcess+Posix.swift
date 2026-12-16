internal import Foundation

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#endif

#if os(macOS) || os(Linux)
    extension AlProcess {
        static func runPosixSpawn(
            executable: String,
            args: [String],
            timeoutSeconds: Int,
            captureStdout: Bool,
            captureStderr: Bool,
            limitBytes: Int
        ) -> Output {
            guard let pipes = openPipes(captureStdout: captureStdout, captureStderr: captureStderr) else {
                return Output(status: -1, stdout: "", stderr: "pipe() failed", timedOut: false)
            }
            let devNull = open("/dev/null", O_RDWR)
            var actions = makeFileActions(pipes: pipes, devNull: devNull)
            defer { posix_spawn_file_actions_destroy(&actions) }

            var attr = makeSpawnAttr()
            defer { posix_spawnattr_destroy(&attr) }

            let cArgs = ([executable] + args).map { strdup($0) } + [nil]
            let cEnv = buildScrubbedEnvPairs().map { strdup("\($0.0)=\($0.1)") } + [nil]
            defer {
                for ptr in cArgs where ptr != nil { free(ptr) }
                for ptr in cEnv where ptr != nil { free(ptr) }
            }

            var pid: pid_t = 0
            let spawnErr = posix_spawn(&pid, executable, &actions, &attr, cArgs, cEnv)
            closeIfOpen(devNull)
            closeIfOpen(pipes.outWrite)
            closeIfOpen(pipes.errWrite)

            guard spawnErr == 0 else {
                closeIfOpen(pipes.outRead)
                closeIfOpen(pipes.errRead)
                return Output(status: -1, stdout: "", stderr: "posix_spawn failed (\(spawnErr))", timedOut: false)
            }

            let drained = drainPipes(
                outFD: pipes.outRead,
                errFD: pipes.errRead,
                pid: pid,
                timeoutSeconds: timeoutSeconds,
                limitBytes: limitBytes
            )
            closeIfOpen(pipes.outRead)
            closeIfOpen(pipes.errRead)

            var rawStatus: Int32 = 0
            while waitpid(pid, &rawStatus, 0) < 0 && errno == EINTR {}
            reapProcessGroup(pgid: pid)

            if drained.timedOut {
                return Output(
                    status: -1,
                    stdout: String(decoding: drained.outBytes, as: UTF8.self),
                    stderr: "timed out after \(timeoutSeconds)s",
                    timedOut: true
                )
            }
            let exitCode: Int32 = ((rawStatus & 0x7f) == 0) ? ((rawStatus >> 8) & 0xff) : -(rawStatus & 0x7f)
            return Output(
                status: exitCode,
                stdout: String(decoding: drained.outBytes, as: UTF8.self),
                stderr: String(decoding: drained.errBytes, as: UTF8.self),
                timedOut: false
            )
        }

        private struct PipePair {
            let outRead: Int32
            let outWrite: Int32
            let errRead: Int32
            let errWrite: Int32
        }

        private static func openPipes(captureStdout: Bool, captureStderr: Bool) -> PipePair? {
            var outP: [Int32] = [-1, -1]
            var errP: [Int32] = [-1, -1]
            if captureStdout, pipe(&outP) != 0 { return nil }
            if captureStderr, pipe(&errP) != 0 {
                closeIfOpen(outP[0])
                closeIfOpen(outP[1])
                return nil
            }
            return PipePair(outRead: outP[0], outWrite: outP[1], errRead: errP[0], errWrite: errP[1])
        }

        #if canImport(Darwin)
            private typealias SpawnFileActions = posix_spawn_file_actions_t?
            private typealias SpawnAttr = posix_spawnattr_t?
            private static func emptyFileActions() -> SpawnFileActions { nil }
            private static func emptySpawnAttr() -> SpawnAttr { nil }
        #else
            private typealias SpawnFileActions = posix_spawn_file_actions_t
            private typealias SpawnAttr = posix_spawnattr_t
            private static func emptyFileActions() -> SpawnFileActions { posix_spawn_file_actions_t() }
            private static func emptySpawnAttr() -> SpawnAttr { posix_spawnattr_t() }
        #endif

        private static func makeFileActions(pipes: PipePair, devNull: Int32) -> SpawnFileActions {
            var actions = emptyFileActions()
            posix_spawn_file_actions_init(&actions)
            if devNull >= 0 { posix_spawn_file_actions_adddup2(&actions, devNull, STDIN_FILENO) }
            wireStream(
                readFD: pipes.outRead,
                writeFD: pipes.outWrite,
                targetFD: STDOUT_FILENO,
                devNull: devNull,
                into: &actions
            )
            wireStream(
                readFD: pipes.errRead,
                writeFD: pipes.errWrite,
                targetFD: STDERR_FILENO,
                devNull: devNull,
                into: &actions
            )
            if devNull >= 0 { posix_spawn_file_actions_addclose(&actions, devNull) }
            return actions
        }

        private static func wireStream(
            readFD: Int32,
            writeFD: Int32,
            targetFD: Int32,
            devNull: Int32,
            into actions: inout SpawnFileActions
        ) {
            if writeFD >= 0 {
                posix_spawn_file_actions_adddup2(&actions, writeFD, targetFD)
                posix_spawn_file_actions_addclose(&actions, readFD)
                posix_spawn_file_actions_addclose(&actions, writeFD)
            } else if devNull >= 0 {
                posix_spawn_file_actions_adddup2(&actions, devNull, targetFD)
            }
        }

        private static func makeSpawnAttr() -> SpawnAttr {
            var attr = emptySpawnAttr()
            posix_spawnattr_init(&attr)
            var flags: Int16 = Int16(POSIX_SPAWN_SETPGROUP)
            #if os(macOS)
                flags |= Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)
            #endif
            posix_spawnattr_setflags(&attr, flags)
            posix_spawnattr_setpgroup(&attr, 0)
            return attr
        }

        private static func closeIfOpen(_ fd: Int32) {
            if fd >= 0 { close(fd) }
        }

        private static func drainPipes(
            outFD: Int32,
            errFD: Int32,
            pid: pid_t,
            timeoutSeconds: Int,
            limitBytes: Int
        ) -> (outBytes: [UInt8], errBytes: [UInt8], timedOut: Bool) {
            setNonBlocking(outFD)
            setNonBlocking(errFD)
            let deadline = ContinuousClock.now + .seconds(timeoutSeconds)
            var outBuf: [UInt8] = []
            var errBuf: [UInt8] = []
            var outOpen = outFD >= 0
            var errOpen = errFD >= 0
            var scratch = [UInt8](repeating: 0, count: 8192)

            while outOpen || errOpen {
                let remaining = deadline - ContinuousClock.now
                if remaining <= .zero {
                    terminateGroup(pid)
                    return (outBuf, errBuf, true)
                }
                var pfds: [pollfd] = []
                if outOpen { pfds.append(pollfd(fd: outFD, events: Int16(POLLIN), revents: 0)) }
                if errOpen { pfds.append(pollfd(fd: errFD, events: Int16(POLLIN), revents: 0)) }
                let ms = pollTimeoutMillis(remaining)
                let ready = pfds.withUnsafeMutableBufferPointer { poll($0.baseAddress, nfds_t($0.count), ms) }
                if ready <= 0 { continue }
                for pfd in pfds where pfd.revents != 0 {
                    let count = read(pfd.fd, &scratch, scratch.count)
                    if count > 0 {
                        if pfd.fd == outFD {
                            appendBounded(&outBuf, from: scratch, count: count, limit: limitBytes)
                        } else {
                            appendBounded(&errBuf, from: scratch, count: count, limit: limitBytes)
                        }
                    } else if count == 0 || (count < 0 && errno != EAGAIN && errno != EINTR) {
                        if pfd.fd == outFD { outOpen = false } else { errOpen = false }
                    }
                }
            }
            return (outBuf, errBuf, false)
        }

        private static func setNonBlocking(_ fd: Int32) {
            if fd >= 0 { _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) }
        }

        private static func terminateGroup(_ pid: pid_t) {
            _ = kill(-pid, SIGTERM)
            _ = kill(pid, SIGTERM)
            usleep(50_000)
            _ = kill(-pid, SIGKILL)
            _ = kill(pid, SIGKILL)
        }

        private static func pollTimeoutMillis(_ remaining: Duration) -> Int32 {
            let secs = remaining.components.seconds
            let ms = Int32(clamping: secs * 1000 + remaining.components.attoseconds / 1_000_000_000_000_000)
            return max(1, min(200, ms))
        }

        private static func appendBounded(_ buf: inout [UInt8], from scratch: [UInt8], count: Int, limit: Int) {
            let take = min(count, max(0, limit - buf.count))
            if take > 0 { buf.append(contentsOf: scratch[0 ..< take]) }
        }
    }
#endif
