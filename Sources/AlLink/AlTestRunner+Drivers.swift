extension AlTestRunner {
    private static let forkDriverHelpersC = """
        #include <signal.h>
        #include <stdbool.h>
        #include <stdint.h>
        #include <stdio.h>
        #include <stdlib.h>
        #include <sys/wait.h>
        #include <time.h>
        #include <unistd.h>

        typedef bool (*test_fn_t)(void);
        typedef struct {
            test_fn_t fn;
            bool serialized;
            int state;
            int detail;
            uint64_t micros;
        } test_slot_t;

        static uint64_t now_us(void) {
            struct timespec ts;
            clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
            return (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)(ts.tv_nsec / 1000L);
        }

        static void record_child_status(test_slot_t *slot, int st, uint64_t dt, bool timed_out, int timeout_ms) {
            slot->micros = dt;
            if (timed_out) { slot->state = 3; slot->detail = timeout_ms; return; }
            if (WIFEXITED(st)) {
                slot->state = (WEXITSTATUS(st) == 0) ? 1 : 0;
                slot->detail = WEXITSTATUS(st);
            } else if (WIFSIGNALED(st)) {
                slot->state = 2;
                slot->detail = WTERMSIG(st);
            } else {
                slot->state = 0;
                slot->detail = 0;
            }
        }

        static pid_t spawn_test_child(test_fn_t fn) {
            fflush(stdout);
            fflush(stderr);
            pid_t pid = fork();
            if (pid == 0) {
                bool ok = fn();
                fflush(stdout);
                fflush(stderr);
                _exit(ok ? 0 : 1);
            }
            return pid;
        }

        static void wait_one_child(pid_t pid, test_slot_t *slot, int timeout_ms) {
            if (pid < 0) {
                uint64_t t0 = now_us();
                slot->state = slot->fn() ? 1 : 0;
                slot->micros = now_us() - t0;
                return;
            }
            uint64_t t0 = now_us();
            uint64_t limit_us = (timeout_ms > 0) ? (uint64_t)timeout_ms * 1000ULL : 0ULL;
            struct timespec nap = { 0, 200000L };
            int st = 0;
            while (1) {
                pid_t r = waitpid(pid, &st, WNOHANG);
                uint64_t dt = now_us() - t0;
                if (r == pid) { record_child_status(slot, st, dt, false, timeout_ms); return; }
                if (limit_us > 0 && dt >= limit_us) {
                    kill(pid, SIGKILL);
                    waitpid(pid, &st, 0);
                    record_child_status(slot, st, dt, true, timeout_ms);
                    return;
                }
                nanosleep(&nap, NULL);
            }
        }

        static void run_parallel_fork_pool(test_slot_t *slots, int total, int timeout_ms) {
            long ncpu = sysconf(_SC_NPROCESSORS_ONLN);
            int max_w = (ncpu > 1 && ncpu <= 8) ? (int)ncpu : ((ncpu > 8) ? 8 : 1);
            pid_t active_pid[8] = {0};
            int active_idx[8] = {-1,-1,-1,-1,-1,-1,-1,-1};
            uint64_t active_t0[8] = {0};
            int active = 0, cursor = 0;
            uint64_t limit_us = (timeout_ms > 0) ? (uint64_t)timeout_ms * 1000ULL : 0ULL;
            struct timespec nap = { 0, 200000L };
            while (cursor < total || active > 0) {
                while (active < max_w && cursor < total) {
                    if (slots[cursor].serialized) { cursor++; continue; }
                    int w = 0;
                    while (w < max_w && active_idx[w] >= 0) w++;
                    pid_t pid = spawn_test_child(slots[cursor].fn);
                    if (pid < 0) {
                        uint64_t t0 = now_us();
                        slots[cursor].state = slots[cursor].fn() ? 1 : 0;
                        slots[cursor].micros = now_us() - t0;
                    } else {
                        active_pid[w] = pid; active_idx[w] = cursor; active_t0[w] = now_us(); active++;
                    }
                    cursor++;
                }
                if (active == 0) break;
                bool progressed = false;
                for (int w = 0; w < max_w; ++w) {
                    if (active_idx[w] < 0) continue;
                    int st = 0;
                    pid_t r = waitpid(active_pid[w], &st, WNOHANG);
                    uint64_t dt = now_us() - active_t0[w];
                    if (r == active_pid[w]) {
                        record_child_status(&slots[active_idx[w]], st, dt, false, timeout_ms);
                        active_idx[w] = -1; active--; progressed = true;
                    } else if (limit_us > 0 && dt >= limit_us) {
                        kill(active_pid[w], SIGKILL); waitpid(active_pid[w], &st, 0);
                        record_child_status(&slots[active_idx[w]], st, dt, true, timeout_ms);
                        active_idx[w] = -1; active--; progressed = true;
                    }
                }
                if (!progressed) nanosleep(&nap, NULL);
            }
        }

        """

    private static let tsanDriverHelpersC = """
        #include <pthread.h>
        #include <stdatomic.h>
        #include <stdbool.h>
        #include <stdint.h>
        #include <stdio.h>
        #include <time.h>

        typedef bool (*test_fn_t)(void);
        typedef struct {
            test_fn_t fn;
            bool serialized;
            bool passed;
            uint64_t micros;
        } test_slot_t;

        static uint64_t now_us(void) {
            struct timespec ts;
            clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
            return (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)(ts.tv_nsec / 1000L);
        }

        static test_slot_t *g_slots = NULL;
        static int g_total = 0;
        static _Atomic int g_next = 0;

        static void *pool_worker(void *arg) {
            (void)arg;
            while (1) {
                int idx = atomic_fetch_add(&g_next, 1);
                if (idx >= g_total) break;
                if (g_slots[idx].serialized) continue;
                uint64_t t0 = now_us();
                g_slots[idx].passed = g_slots[idx].fn();
                g_slots[idx].micros = now_us() - t0;
            }
            return NULL;
        }

        """

    /// Fork-isolated parallel AOT test driver (single-threaded parent -> zero fork-after-pthread UB).
    static func buildForkDriverC(cases: [(origIndex: Int, item: FlattenedCase)]) -> String {
        var src = forkDriverHelpersC
        for entry in cases {
            src += "extern bool __al_test_\(entry.origIndex)(void);\n"
        }
        src += """
            int main(int argc, char **argv) {
                const char *sentinel = (argc >= 2) ? argv[1] : "__AL_TEST__";
                int timeout_ms = (argc >= 3) ? atoi(argv[2]) : 30000;
                test_slot_t slots[\(cases.count)] = {
            """
        for entry in cases {
            let ser = entry.item.isSerialized ? "true" : "false"
            src += "        { __al_test_\(entry.origIndex), \(ser), 0, 0, 0 },\n"
        }
        src += """
                };
                const int total = \(cases.count);
                run_parallel_fork_pool(slots, total, timeout_ms);
                for (int i = 0; i < total; ++i) {
                    if (slots[i].serialized) {
                        wait_one_child(spawn_test_child(slots[i].fn), &slots[i], timeout_ms);
                    }
                }
                fflush(stdout);
                for (int i = 0; i < total; ++i) {
                    if (slots[i].state == 1)
                        printf("\\n%s %d PASS %llu\\n", sentinel, i, (unsigned long long)slots[i].micros);
                    else if (slots[i].state == 2)
                        printf("\\n%s %d CRASH %llu %d\\n", sentinel, i, (unsigned long long)slots[i].micros, slots[i].detail);
                    else if (slots[i].state == 3)
                        printf("\\n%s %d TIMEOUT %llu %d\\n", sentinel, i, (unsigned long long)slots[i].micros, slots[i].detail);
                    else
                        printf("\\n%s %d FAIL %llu\\n", sentinel, i, (unsigned long long)slots[i].micros);
                }
                return 0;
            }
            """
        return src
    }

    /// Bounded `pthread` worker-pool driver used under `--sanitize=thread` (checks every `pthread_create` return value).
    static func buildTsanDriverC(cases: [(origIndex: Int, item: FlattenedCase)]) -> String {
        var src = tsanDriverHelpersC
        for entry in cases {
            src += "extern bool __al_test_\(entry.origIndex)(void);\n"
        }
        src += """
            int main(int argc, char **argv) {
                const char *sentinel = (argc >= 2) ? argv[1] : "__AL_TEST__";
                test_slot_t slots[\(cases.count)] = {
            """
        for entry in cases {
            let ser = entry.item.isSerialized ? "true" : "false"
            src += "        { __al_test_\(entry.origIndex), \(ser), false, 0 },\n"
        }
        src += """
                };
                g_slots = slots;
                g_total = \(cases.count);
                pthread_t workers[8];
                bool spawned[8] = {0};
                int n_workers = (g_total < 8) ? g_total : 8;
                for (int w = 0; w < n_workers; ++w) {
                    if (pthread_create(&workers[w], NULL, pool_worker, NULL) == 0) spawned[w] = true;
                }
                pool_worker(NULL);
                for (int w = 0; w < n_workers; ++w) {
                    if (spawned[w]) pthread_join(workers[w], NULL);
                }
                for (int i = 0; i < g_total; ++i) {
                    if (slots[i].serialized) {
                        uint64_t t0 = now_us();
                        slots[i].passed = slots[i].fn();
                        slots[i].micros = now_us() - t0;
                    }
                }
                fflush(stdout);
                for (int i = 0; i < g_total; ++i) {
                    printf("\\n%s %d %s %llu\\n", sentinel, i, slots[i].passed ? "PASS" : "FAIL", (unsigned long long)slots[i].micros);
                }
                return 0;
            }
            """
        return src
    }
}
