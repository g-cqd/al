extension AlTestRunner {
    private static let forkDriverHelpersC = """
        #include <signal.h>
        #include <stdbool.h>
        #include <stdint.h>
        #include <stdio.h>
        #include <stdlib.h>
        #include <string.h>
        #include <sys/wait.h>
        #include <time.h>
        #include <unistd.h>

        extern const char *__al_test_failure_message(void);
        typedef bool (*test_fn_t)(void);
        typedef struct {
            test_fn_t fn;
            bool serialized;
            int state;
            int detail;
            uint64_t micros;
            char msg[512];
        } test_slot_t;

        static uint64_t now_us(void) {
            struct timespec ts;
            clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
            return (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)(ts.tv_nsec / 1000L);
        }

        static void drain_pipe(int fd, char *dst, size_t cap) {
            if (fd < 0) return;
            size_t total = 0;
            while (total + 1 < cap) {
                ssize_t n = read(fd, dst + total, cap - 1 - total);
                if (n <= 0) break;
                total += (size_t)n;
            }
            dst[total] = '\\0';
            close(fd);
        }

        static void record_child_status(
            test_slot_t *slot, int st, uint64_t dt, bool timed_out, int timeout_ms, int msg_fd
        ) {
            slot->micros = dt;
            drain_pipe(msg_fd, slot->msg, sizeof(slot->msg));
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

        static pid_t spawn_test_child(test_fn_t fn, int *out_read_fd) {
            int pfd[2] = { -1, -1 };
            bool has_pipe = (pipe(pfd) == 0);
            fflush(stdout);
            fflush(stderr);
            pid_t pid = fork();
            if (pid == 0) {
                if (has_pipe) close(pfd[0]);
                bool ok = fn();
                if (!ok && has_pipe) {
                    const char *m = __al_test_failure_message();
                    if (m && m[0] != '\\0') {
                        size_t n = strnlen(m, 511);
                        ssize_t _w = write(pfd[1], m, n);
                        (void)_w;
                    }
                }
                if (has_pipe) close(pfd[1]);
                fflush(stdout);
                fflush(stderr);
                _exit(ok ? 0 : 1);
            }
            if (has_pipe) {
                close(pfd[1]);
                if (pid < 0) { close(pfd[0]); *out_read_fd = -1; } else { *out_read_fd = pfd[0]; }
            } else {
                *out_read_fd = -1;
            }
            return pid;
        }

        static void run_inline_fallback(test_slot_t *slot) {
            uint64_t t0 = now_us();
            bool ok = slot->fn();
            slot->state = ok ? 1 : 0;
            slot->micros = now_us() - t0;
            if (!ok) {
                const char *m = __al_test_failure_message();
                if (m) { strncpy(slot->msg, m, sizeof(slot->msg) - 1); slot->msg[sizeof(slot->msg) - 1] = '\\0'; }
            }
        }

        static void wait_one_child(pid_t pid, int msg_fd, test_slot_t *slot, int timeout_ms) {
            if (pid < 0) { run_inline_fallback(slot); return; }
            uint64_t t0 = now_us();
            uint64_t limit_us = (timeout_ms > 0) ? (uint64_t)timeout_ms * 1000ULL : 0ULL;
            struct timespec nap = { 0, 200000L };
            int st = 0;
            while (1) {
                pid_t r = waitpid(pid, &st, WNOHANG);
                uint64_t dt = now_us() - t0;
                if (r == pid) { record_child_status(slot, st, dt, false, timeout_ms, msg_fd); return; }
                if (limit_us > 0 && dt >= limit_us) {
                    kill(pid, SIGKILL);
                    waitpid(pid, &st, 0);
                    record_child_status(slot, st, dt, true, timeout_ms, msg_fd);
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
            int active_fd[8] = {-1,-1,-1,-1,-1,-1,-1,-1};
            uint64_t active_t0[8] = {0};
            int active = 0, cursor = 0;
            uint64_t limit_us = (timeout_ms > 0) ? (uint64_t)timeout_ms * 1000ULL : 0ULL;
            struct timespec nap = { 0, 200000L };
            while (cursor < total || active > 0) {
                while (active < max_w && cursor < total) {
                    if (slots[cursor].serialized) { cursor++; continue; }
                    int w = 0;
                    while (w < max_w && active_idx[w] >= 0) w++;
                    int rfd = -1;
                    pid_t pid = spawn_test_child(slots[cursor].fn, &rfd);
                    if (pid < 0) {
                        run_inline_fallback(&slots[cursor]);
                    } else {
                        active_pid[w] = pid; active_idx[w] = cursor; active_fd[w] = rfd;
                        active_t0[w] = now_us(); active++;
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
                        record_child_status(&slots[active_idx[w]], st, dt, false, timeout_ms, active_fd[w]);
                        active_idx[w] = -1; active_fd[w] = -1; active--; progressed = true;
                    } else if (limit_us > 0 && dt >= limit_us) {
                        kill(active_pid[w], SIGKILL); waitpid(active_pid[w], &st, 0);
                        record_child_status(&slots[active_idx[w]], st, dt, true, timeout_ms, active_fd[w]);
                        active_idx[w] = -1; active_fd[w] = -1; active--; progressed = true;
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
        #include <string.h>
        #include <time.h>

        extern const char *__al_test_failure_message(void);
        typedef bool (*test_fn_t)(void);
        typedef struct {
            test_fn_t fn;
            bool serialized;
            bool passed;
            uint64_t micros;
            char msg[512];
        } test_slot_t;

        static uint64_t now_us(void) {
            struct timespec ts;
            clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
            return (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)(ts.tv_nsec / 1000L);
        }

        static test_slot_t *g_slots = NULL;
        static int g_total = 0;
        static _Atomic int g_next = 0;

        static void run_slot(test_slot_t *slot) {
            uint64_t t0 = now_us();
            bool ok = slot->fn();
            slot->passed = ok;
            slot->micros = now_us() - t0;
            if (!ok) {
                const char *m = __al_test_failure_message();
                if (m) { strncpy(slot->msg, m, sizeof(slot->msg) - 1); slot->msg[sizeof(slot->msg) - 1] = '\\0'; }
            }
        }

        static void *pool_worker(void *arg) {
            (void)arg;
            while (1) {
                int idx = atomic_fetch_add(&g_next, 1);
                if (idx >= g_total) break;
                if (g_slots[idx].serialized) continue;
                run_slot(&g_slots[idx]);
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
            src += "        { __al_test_\(entry.origIndex), \(ser), 0, 0, 0, {0} },\n"
        }
        src += """
                };
                const int total = \(cases.count);
                run_parallel_fork_pool(slots, total, timeout_ms);
                for (int i = 0; i < total; ++i) {
                    if (slots[i].serialized) {
                        int rfd = -1;
                        pid_t pid = spawn_test_child(slots[i].fn, &rfd);
                        wait_one_child(pid, rfd, &slots[i], timeout_ms);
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
                    else if (slots[i].msg[0] != '\\0')
                        printf("\\n%s %d FAIL %llu %s\\n", sentinel, i, (unsigned long long)slots[i].micros, slots[i].msg);
                    else
                        printf("\\n%s %d FAIL %llu\\n", sentinel, i, (unsigned long long)slots[i].micros);
                }
                return 0;
            }
            """
        return src
    }

    /// Bounded `pthread` worker-pool driver used under `--sanitize=thread` (checks every `pthread_create` return value).
    static func buildTsanDriverC(
        cases: [(origIndex: Int, item: FlattenedCase)],
        forceSerialized: Bool = false
    ) -> String {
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
            let ser = (forceSerialized || entry.item.isSerialized) ? "true" : "false"
            src += "        { __al_test_\(entry.origIndex), \(ser), false, 0, {0} },\n"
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
                    if (slots[i].serialized) run_slot(&slots[i]);
                }
                fflush(stdout);
                for (int i = 0; i < g_total; ++i) {
                    if (slots[i].passed)
                        printf("\\n%s %d PASS %llu\\n", sentinel, i, (unsigned long long)slots[i].micros);
                    else if (slots[i].msg[0] != '\\0')
                        printf("\\n%s %d FAIL %llu %s\\n", sentinel, i, (unsigned long long)slots[i].micros, slots[i].msg);
                    else
                        printf("\\n%s %d FAIL %llu\\n", sentinel, i, (unsigned long long)slots[i].micros);
                }
                return 0;
            }
            """
        return src
    }
}
