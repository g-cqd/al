// Multi-worker launcher for the $12-challenge al app (src/server/worker.al on al std/http).
// - On Linux (or 1 worker on macOS): per-worker SO_REUSEPORT non-blocking listeners (kernel-balanced).
// - On macOS with workers > 1: shared accept + round-robin SOCK_DGRAM handoff (macOS SO_REUSEPORT
//   routes all loopback connects to a single listener socket unless distributed).
//   env: SQLITE_PATH, JWT_SECRET, HOST (default 127.0.0.1), PORT (default 3000)
//   argv: [workers=1] [slots_per_worker=256 (max 16384)]
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <signal.h>
#include <unistd.h>
#include <fcntl.h>
#include <pthread.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>

extern uint64_t al_twelve_run_worker(
    int32_t ingress_fd, uint32_t mode_flags, uint64_t slots,
    uint32_t *drain_ptr, uint64_t drain_len,
    uint8_t *rx_ptr, uint64_t rx_len, uint8_t *tx_ptr, uint64_t tx_len,
    const uint8_t *db_ptr, uint64_t db_len, const uint8_t *secret_ptr, uint64_t secret_len);

static volatile uint32_t g_drain = 0;
static int g_lfds[128];
static int g_nlfds = 0;
static const char *g_db, *g_secret;

static void on_term(int sig) {
    (void)sig;
    g_drain = 1;
    for (int i = 0; i < g_nlfds; ++i) {
        if (g_lfds[i] >= 0) { close(g_lfds[i]); g_lfds[i] = -1; }
    }
}

// mode_flags encoding passed in header_timeout_ms:
//   10000 = handoff socketpair, shared DB
//   10001 = direct SO_REUSEPORT accept, exclusive DB (1 worker)
//   10002 = direct SO_REUSEPORT accept, shared DB (Linux multi-worker)
typedef struct { int32_t fd; uint32_t mode; uint64_t slots; } worker_arg_t;

static int open_listener(const char *host, uint16_t port, int nonblock, int reuseport) {
    int v6 = strchr(host, ':') != NULL;
    int lfd = socket(v6 ? AF_INET6 : AF_INET, SOCK_STREAM, 0);
    if (lfd < 0) return -1;
    int yes = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
    if (reuseport) setsockopt(lfd, SOL_SOCKET, SO_REUSEPORT, &yes, sizeof yes);
#ifdef SO_NOSIGPIPE
    setsockopt(lfd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof yes);
#endif
    if (nonblock) {
        int fl = fcntl(lfd, F_GETFL, 0);
        if (fl >= 0) fcntl(lfd, F_SETFL, fl | O_NONBLOCK);
    }
    int rc;
    if (v6) {
        int no = 0;
        setsockopt(lfd, IPPROTO_IPV6, IPV6_V6ONLY, &no, sizeof no);
        struct sockaddr_in6 s6; memset(&s6, 0, sizeof s6);
        s6.sin6_family = AF_INET6; s6.sin6_port = htons(port); inet_pton(AF_INET6, host, &s6.sin6_addr);
        rc = bind(lfd, (struct sockaddr *)&s6, sizeof s6);
    } else {
        struct sockaddr_in sin; memset(&sin, 0, sizeof sin);
        sin.sin_family = AF_INET; sin.sin_port = htons(port); inet_pton(AF_INET, host, &sin.sin_addr);
        rc = bind(lfd, (struct sockaddr *)&sin, sizeof sin);
    }
    if (rc != 0 || listen(lfd, 4096) != 0) { close(lfd); return -1; }
    return lfd;
}

static void *worker_thread_fn(void *p) {
    worker_arg_t *a = (worker_arg_t *)p;
    size_t rx_sz = (size_t)a->slots * 8192ULL, tx_sz = (size_t)a->slots * 16384ULL;
    uint8_t *rx = calloc(1, rx_sz), *tx = calloc(1, tx_sz);
    uint64_t r = al_twelve_run_worker(a->fd, a->mode, a->slots, (uint32_t *)&g_drain, 1, rx, rx_sz, tx, tx_sz,
                                      (const uint8_t *)g_db, strlen(g_db) + 1, (const uint8_t *)g_secret, strlen(g_secret));
    if (r == 0) { fprintf(stderr, "worker failed to start (db open / prepare error)\n"); _exit(2); }
    free(rx); free(tx);
    return NULL;
}

int main(int argc, char **argv) {
    signal(SIGPIPE, SIG_IGN);
    struct sigaction sa; memset(&sa, 0, sizeof sa); sa.sa_handler = on_term; sigemptyset(&sa.sa_mask);
    sigaction(SIGTERM, &sa, NULL); sigaction(SIGINT, &sa, NULL);

    g_db = getenv("SQLITE_PATH"); g_secret = getenv("JWT_SECRET");
    if (!g_db) g_db = "feed.db";
    if (!g_secret) g_secret = "twelve-dollar-challenge";
    const char *host = getenv("HOST"); if (!host) host = "127.0.0.1";
    const char *portS = getenv("PORT"); uint16_t port = portS ? (uint16_t)atoi(portS) : 3000;
    int workers = argc > 1 ? atoi(argv[1]) : 1;
    uint64_t slots = argc > 2 ? (uint64_t)atoi(argv[2]) : 256;
    if (workers < 1) workers = 1; if (workers > 128) workers = 128;
    if (slots < 1) slots = 1; if (slots > 16384) slots = 16384;

    if (workers == 1) {
        int lfd = open_listener(host, port, 1, 1);
        if (lfd < 0) { perror("bind/listen"); return 1; }
        g_lfds[0] = lfd; g_nlfds = 1;
        fprintf(stderr, "twelve-al: listening on %s:%u workers=1 (direct) slots=%llu\n", host, port, (unsigned long long)slots);
        worker_arg_t arg = { lfd, 10001, slots };
        worker_thread_fn(&arg);
        return 0;
    }

#ifdef __linux__
    pthread_t *th = calloc((size_t)workers, sizeof(pthread_t));
    worker_arg_t *args = calloc((size_t)workers, sizeof(worker_arg_t));
    pthread_attr_t attr; pthread_attr_init(&attr); pthread_attr_setstacksize(&attr, 4 * 1024 * 1024);
    for (int i = 0; i < workers; ++i) {
        int lfd = open_listener(host, port, 1, 1);
        if (lfd < 0) { perror("SO_REUSEPORT bind/listen"); return 1; }
        g_lfds[g_nlfds++] = lfd;
        args[i].fd = lfd; args[i].mode = 10002; args[i].slots = slots;
        pthread_create(&th[i], &attr, worker_thread_fn, &args[i]);
    }
    fprintf(stderr, "twelve-al: listening on %s:%u workers=%d (SO_REUSEPORT) slots/worker=%llu\n", host, port, workers, (unsigned long long)slots);
    for (int i = 0; i < workers; ++i) pthread_join(th[i], NULL);
#else
    int lfd = open_listener(host, port, 0, 0);
    if (lfd < 0) { perror("bind/listen"); return 1; }
    g_lfds[0] = lfd; g_nlfds = 1;
    int *pipes_w = calloc((size_t)workers, sizeof(int));
    pthread_t *th = calloc((size_t)workers, sizeof(pthread_t));
    worker_arg_t *args = calloc((size_t)workers, sizeof(worker_arg_t));
    pthread_attr_t attr; pthread_attr_init(&attr); pthread_attr_setstacksize(&attr, 4 * 1024 * 1024);
    for (int i = 0; i < workers; ++i) {
        int sv[2];
        if (socketpair(AF_UNIX, SOCK_DGRAM, 0, sv) != 0) { perror("socketpair"); return 1; }
        int bufsz = 262144;
        setsockopt(sv[1], SOL_SOCKET, SO_SNDBUF, &bufsz, sizeof bufsz);
        setsockopt(sv[0], SOL_SOCKET, SO_RCVBUF, &bufsz, sizeof bufsz);
        pipes_w[i] = sv[1]; args[i].fd = sv[0]; args[i].mode = 10000; args[i].slots = slots;
        pthread_create(&th[i], &attr, worker_thread_fn, &args[i]);
    }
    fprintf(stderr, "twelve-al: listening on %s:%u workers=%d (rr-handoff) slots/worker=%llu\n", host, port, workers, (unsigned long long)slots);
    unsigned rr = 0;
    while (!g_drain) {
        int32_t cfd = accept(lfd, NULL, NULL);
        if (cfd < 0) { if (g_drain) break; continue; }
        int w = (int)(rr++ % (unsigned)workers);
        if (send(pipes_w[w], &cfd, sizeof cfd, MSG_DONTWAIT) != (ssize_t)sizeof cfd) close(cfd);
    }
    for (int i = 0; i < workers; ++i) pthread_join(th[i], NULL);
#endif
    return 0;
}
