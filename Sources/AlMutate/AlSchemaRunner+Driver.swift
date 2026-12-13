/// Single-threaded C schema harness source & stdout parsers (zero pthreads in parent → POSIX-safe `fork()`).
extension AlSchemaRunner {
    static func buildSchemaDriverC(testCount: Int, hitSlots: Int) -> String {
        var decls = ""
        var table = ""
        for i in 0 ..< testCount {
            decls += "extern bool __al_test_\(i)(void);\n"
            table += "    __al_test_\(i),\n"
        }
        return driverPreamble(testCount: testCount, hitSlots: hitSlots, decls: decls, table: table)
            + driverRunnersAndMain()
    }

    private static func driverPreamble(testCount: Int, hitSlots: Int, decls: String, table: String) -> String {
        """
        #include <signal.h>
        #include <stdbool.h>
        #include <stdint.h>
        #include <stdio.h>
        #include <stdlib.h>
        #include <string.h>
        #include <sys/wait.h>
        #include <time.h>
        #include <unistd.h>

        #define AL_TEST_COUNT \(testCount)
        #define AL_HIT_SLOTS \(hitSlots)

        int32_t __al_active_mutant_id = 0;
        uint8_t __al_site_hit[AL_HIT_SLOTS];

        \(decls)
        typedef bool (*test_fn_t)(void);
        static test_fn_t g_tests[AL_TEST_COUNT] = {
        \(table)};

        static uint64_t now_us(void) {
            struct timespec ts;
            clock_gettime(CLOCK_MONOTONIC, &ts);
            return (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)(ts.tv_nsec / 1000L);
        }

        static int run_coverage_matrix(void) {
            __al_active_mutant_id = 0;
            for (int t = 0; t < AL_TEST_COUNT; t++) {
                memset(__al_site_hit, 0, sizeof(__al_site_hit));
                uint64_t t0 = now_us();
                bool ok = g_tests[t]();
                printf("BASETIME %d %llu\\n", t, (unsigned long long)(now_us() - t0));
                printf("BASE %d %s", t, ok ? "PASS" : "FAIL");
                for (int s = 1; s < AL_HIT_SLOTS; s++) {
                    if (__al_site_hit[s]) printf(" %d", s);
                }
                printf("\\n");
                fflush(stdout);
                if (!ok) return 1;
            }
            return 0;
        }

        """
    }

    private static func driverRunnersAndMain() -> String {
        driverMutantRunner() + driverMain()
    }

    private static func driverMutantRunner() -> String {
        """
                static void run_one_mutant(int32_t mid, const int *tests, int ntests, uint64_t timeout_us) {
                    uint64_t t0 = now_us();
                    pid_t pid = fork();
                    if (pid == 0) {
                        __al_active_mutant_id = mid;
                        for (int i = 0; i < ntests; i++) {
                            int idx = tests[i];
                            if (idx >= 0 && idx < AL_TEST_COUNT) {
                                if (!g_tests[idx]()) _exit(2);
                            }
                        }
                        _exit(0);
                    }
                    if (pid < 0) {
                        printf("RES %d CRASH 0 0\\n", mid);
                        return;
                    }
                    int status = 0;
                    while (1) {
                        pid_t r = waitpid(pid, &status, WNOHANG);
                        if (r == pid) break;
                        uint64_t elapsed = now_us() - t0;
                        if (elapsed >= timeout_us) {
                            kill(pid, SIGKILL);
                            waitpid(pid, &status, 0);
                            printf("RES %d TIMEOUT %llu 0\\n", mid, (unsigned long long)elapsed);
                            fflush(stdout);
                            return;
                        }
                        struct timespec sl = { 0, 1000000L };
                        nanosleep(&sl, NULL);
                    }
                    uint64_t elapsed = now_us() - t0;
                    if (WIFEXITED(status)) {
                        int code = WEXITSTATUS(status);
                        if (code == 0) printf("RES %d PASS %llu 0\\n", mid, (unsigned long long)elapsed);
                        else printf("RES %d FAIL %llu %d\\n", mid, (unsigned long long)elapsed, code);
                    } else if (WIFSIGNALED(status)) {
                        printf("RES %d CRASH %llu %d\\n", mid, (unsigned long long)elapsed, WTERMSIG(status));
                    } else {
                        printf("RES %d FAIL %llu 1\\n", mid, (unsigned long long)elapsed);
                    }
                    fflush(stdout);
                }

        """
    }

    private static func driverMain() -> String {
        """
        int main(int argc, char **argv) {
            setpgid(0, 0);
            uint64_t timeout_ms = 3000;
            bool cov_mode = false;
            const char *batch_path = NULL;
            for (int i = 1; i < argc; i++) {
                if (strcmp(argv[i], "--coverage-matrix") == 0) cov_mode = true;
                else if (strcmp(argv[i], "--batch") == 0 && i + 1 < argc) batch_path = argv[++i];
                else if (strcmp(argv[i], "--timeout-ms") == 0 && i + 1 < argc) timeout_ms = (uint64_t)strtoull(argv[++i], NULL, 10);
            }
            if (cov_mode) return run_coverage_matrix();
            if (!batch_path) return 2;
            FILE *f = fopen(batch_path, "r");
            if (!f) return 3;
            char line[4096];
            int test_ids[AL_TEST_COUNT > 0 ? AL_TEST_COUNT : 1];
            while (fgets(line, sizeof(line), f)) {
                char *sp = strchr(line, ' ');
                if (!sp) continue;
                *sp = '\\0';
                int32_t mid = (int32_t)atoi(line);
                char *rest = sp + 1;
                char *sp2 = strchr(rest, ' ');
                if (!sp2) continue;
                *sp2 = '\\0';
                uint64_t mutant_timeout_us = (uint64_t)strtoull(rest, NULL, 10);
                if (mutant_timeout_us == 0) mutant_timeout_us = timeout_ms * 1000ULL;
                int n = 0;
                char *tok = strtok(sp2 + 1, ",\\r\\n ");
                while (tok && n < AL_TEST_COUNT) {
                    test_ids[n++] = atoi(tok);
                    tok = strtok(NULL, ",\\r\\n ");
                }
                run_one_mutant(mid, test_ids, n, mutant_timeout_us);
            }
            fclose(f);
            return 0;
        }
        """
    }

    static func parseCoverageMatrix(stdout: String) -> (baselinePassed: Bool, matrix: [Int: [Int]]) {
        var ok = true
        var matrix: [Int: [Int]] = [:]
        for line in stdout.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count >= 3, parts[0] == "BASE", let testIdx = Int(parts[1]) else { continue }
            if parts[2] != "PASS" { ok = false }
            for rawSite in parts.dropFirst(3) {
                if let siteIdx = Int(rawSite) {
                    matrix[siteIdx, default: []].append(testIdx)
                }
            }
        }
        return (ok, matrix)
    }

    /// Per-test wall time of the unmutated run, in microseconds.
    static func parseBaselineTimes(stdout: String) -> [Int: UInt64] {
        var times: [Int: UInt64] = [:]
        for line in stdout.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count == 3, parts[0] == "BASETIME", let t = Int(parts[1]), let us = UInt64(parts[2]) else {
                continue
            }
            times[t] = us
        }
        return times
    }

    static func parseBatchResults(
        stdout: String,
        verdicts: inout [Int: AlSchemaRuntimeVerdict],
        elapsed: inout [Int: UInt64]
    ) {
        for line in stdout.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count >= 4, parts[0] == "RES", let mid = Int(parts[1]) else { continue }
            let kind = parts[2]
            let micros = UInt64(parts[3]) ?? 0
            let extra = parts.count >= 5 ? (Int32(parts[4]) ?? 0) : 0
            elapsed[mid] = micros
            switch kind {
                case "PASS": verdicts[mid] = .passed
                case "FAIL": verdicts[mid] = .failed(detail: "test assertion failed (exit \(extra))")
                case "CRASH": verdicts[mid] = .crashed(signal: extra)
                case "TIMEOUT": verdicts[mid] = .timeout
                default: verdicts[mid] = .failed(detail: String(kind))
            }
        }
    }
}
