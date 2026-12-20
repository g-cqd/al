// Linux aarch64-musl launcher + dual epoll / CAemiIOURing reactor shim for twelve-dollar/al-app.
// Compiles cleanly against LLVM IR emitted by `al build src/server/worker.al --target llvm-linux`.
//
// Env:
//   SQLITE_PATH   (default feed.db)
//   JWT_SECRET    (default twelve-dollar-challenge)
//   HOST          (default 127.0.0.1)
//   PORT          (default 3000)
//   AL_BACKEND    "epoll" (default) or "io_uring" (SINGLE_ISSUER | DEFER_TASKRUN | RESTRICT_OPS)
// Argv: [workers=1] [slots_per_worker=1024 (max 16384)]
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <signal.h>
#include <errno.h>
#include <unistd.h>
#include <fcntl.h>
#include <pthread.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/epoll.h>
#include "CAemiIOURing.h"

extern int sqlite3_initialize(void);

extern uint64_t al_twelve_run_worker(
    int32_t ingress_fd, uint32_t mode_flags, uint64_t slots,
    uint32_t *drain_ptr, uint64_t drain_len,
    uint8_t *rx_ptr, uint64_t rx_len, uint8_t *tx_ptr, uint64_t tx_len,
    const uint8_t *db_ptr, uint64_t db_len, const uint8_t *secret_ptr, uint64_t secret_len);

// Matches std/net/reactor.al 32-byte kevent layout
struct al_kevent {
    uint64_t ident;
    int16_t  filter;
    uint16_t flags;
    uint32_t fflags;
    int64_t  data;
    uint64_t udata;
};

#define AL_EVFILT_READ  (-1)
#define AL_EVFILT_WRITE (-2)
#define AL_EV_ADD       0x0001
#define AL_EV_DELETE    0x0002
#define AL_EV_ENABLE    0x0004
#define AL_EV_DISABLE   0x0008
#define AL_EV_EOF       0x8000
#define AL_EV_ERROR     0x4000

#define MAX_TRACKED_FD  262144

typedef struct {
    uint64_t udata;
    uint32_t mask;       // EPOLLIN | EPOLLOUT
    uint32_t generation; // for io_uring stale-completion filtering
    uint8_t  registered;
    uint8_t  armed;
} fd_entry_t;

typedef struct {
    int use_uring;
    int epfd;
    aemi_uring ring;
    fd_entry_t *fds;
    uint32_t next_gen;
    struct epoll_event ep_events[256];
} linux_reactor_t;

static int g_use_uring = 0;
static linux_reactor_t *g_reactors[64];
static pthread_mutex_t g_reactor_mu = PTHREAD_MUTEX_INITIALIZER;

static inline uint64_t pack_tag(uint32_t gen, int fd) {
    return ((uint64_t)gen << 32) | (uint32_t)fd;
}

static void uring_sync_fd(linux_reactor_t *r, int fd) {
    if (fd < 0 || fd >= MAX_TRACKED_FD) return;
    fd_entry_t *e = &r->fds[fd];
    if (e->armed) {
        if (e->mask == 0) {
            (void)aemi_uring_prep_cancel(&r->ring, pack_tag(e->generation, fd), UINT64_MAX - 1);
            e->armed = 0;
            return;
        }
        // Mask changed: cancel old poll and issue new generation
        (void)aemi_uring_prep_cancel(&r->ring, pack_tag(e->generation, fd), UINT64_MAX - 1);
        e->armed = 0;
    }
    if (e->mask != 0) {
        e->generation = ++r->next_gen;
        if (aemi_uring_prep_poll(&r->ring, fd, e->mask, pack_tag(e->generation, fd)) == 0) {
            e->armed = 1;
        }
    }
}

static void epoll_sync_fd(linux_reactor_t *r, int fd) {
    if (fd < 0 || fd >= MAX_TRACKED_FD) return;
    fd_entry_t *e = &r->fds[fd];
    if (e->mask == 0) {
        if (e->registered) {
            (void)epoll_ctl(r->epfd, EPOLL_CTL_DEL, fd, NULL);
            e->registered = 0;
        }
        return;
    }
    struct epoll_event ev;
    ev.events = e->mask;
    ev.data.u64 = (uint64_t)(uint32_t)fd;
    int op = e->registered ? EPOLL_CTL_MOD : EPOLL_CTL_ADD;
    if (epoll_ctl(r->epfd, op, fd, &ev) == 0) {
        e->registered = 1;
    } else if (op == EPOLL_CTL_MOD && errno == ENOENT) {
        if (epoll_ctl(r->epfd, EPOLL_CTL_ADD, fd, &ev) == 0) e->registered = 1;
    } else if (op == EPOLL_CTL_ADD && errno == EEXIST) {
        if (epoll_ctl(r->epfd, EPOLL_CTL_MOD, fd, &ev) == 0) e->registered = 1;
    }
}

// Symbols imported directly by al std/net/reactor.al (`native fun kqueue/kevent`)
int kqueue(void) {
    linux_reactor_t *r = calloc(1, sizeof *r);
    if (!r) return -1;
    r->fds = calloc(MAX_TRACKED_FD, sizeof(fd_entry_t));
    if (!r->fds) { free(r); return -1; }
    r->use_uring = g_use_uring;
    r->epfd = -1;
    if (r->use_uring) {
        uint32_t opts = AEMI_URING_OPT_SINGLE_ISSUER | AEMI_URING_OPT_DEFER_TASKRUN | AEMI_URING_OPT_RESTRICT_OPS;
        if (aemi_uring_open_with_options(&r->ring, 4096, opts) != 0) {
            free(r->fds); free(r); return -1;
        }
    } else {
        r->epfd = epoll_create1(EPOLL_CLOEXEC);
        if (r->epfd < 0) { free(r->fds); free(r); return -1; }
    }
    pthread_mutex_lock(&g_reactor_mu);
    int handle = -1;
    for (int i = 1; i < 64; i++) {
        if (!g_reactors[i]) { g_reactors[i] = r; handle = i; break; }
    }
    pthread_mutex_unlock(&g_reactor_mu);
    if (handle < 0) {
        if (r->use_uring) aemi_uring_close(&r->ring); else close(r->epfd);
        free(r->fds); free(r); return -1;
    }
    return handle;
}

int kevent(int kq, const struct al_kevent *changelist, int nchanges,
           struct al_kevent *eventlist, int nevents, const struct timespec *timeout) {
    if (kq <= 0 || kq >= 64 || !g_reactors[kq]) { errno = EBADF; return -1; }
    linux_reactor_t *r = g_reactors[kq];

    for (int i = 0; i < nchanges; i++) {
        int fd = (int)(changelist[i].ident & 0x7FFFFFFFULL);
        if (fd < 0 || fd >= MAX_TRACKED_FD) continue;
        fd_entry_t *e = &r->fds[fd];
        uint32_t bit = (changelist[i].filter == AL_EVFILT_WRITE) ? EPOLLOUT : EPOLLIN;
        uint16_t fl = changelist[i].flags;
        uint32_t prev = e->mask;
        if (fl & (AL_EV_DELETE | AL_EV_DISABLE)) {
            e->mask &= ~bit;
        } else if (fl & (AL_EV_ADD | AL_EV_ENABLE)) {
            e->mask |= bit;
            if (changelist[i].udata != 0) e->udata = changelist[i].udata;
        }
        if (e->mask != prev || (r->use_uring && e->mask != 0 && !e->armed)) {
            if (r->use_uring) uring_sync_fd(r, fd); else epoll_sync_fd(r, fd);
        }
    }

    if (nevents <= 0 || !eventlist) {
        if (r->use_uring) {
            uint32_t p = aemi_uring_take_pending(&r->ring);
            if (p > 0) (void)aemi_uring_enter(&r->ring, p, 0);
        }
        return 0;
    }

    int out = 0;
    if (r->use_uring) {
        uint32_t pend = aemi_uring_take_pending(&r->ring);
        int rc = aemi_uring_enter(&r->ring, pend, 1);
        if (rc < 0 && rc != -EINTR) return 0;
        uint32_t ready = aemi_uring_cq_ready(&r->ring);
        if (ready == 0) {
            (void)aemi_uring_flush_overflow(&r->ring);
            ready = aemi_uring_cq_ready(&r->ring);
        }
        uint32_t take = ready;
        if ((int)take > nevents) take = (uint32_t)nevents;
        for (uint32_t i = 0; i < take; i++) {
            struct aemi_uring_cqe cqe = aemi_uring_cqe_at(&r->ring, i);
            if (cqe.user_data >= UINT64_MAX - 1) continue;
            int fd = (int)(uint32_t)(cqe.user_data & 0xFFFFFFFFULL);
            uint32_t gen = (uint32_t)(cqe.user_data >> 32);
            if (fd < 0 || fd >= MAX_TRACKED_FD) continue;
            fd_entry_t *e = &r->fds[fd];
            if (!e->armed || e->generation != gen) continue;
            e->armed = 0;
            uint32_t evm = (cqe.res >= 0) ? (uint32_t)cqe.res : EPOLLERR;
            // Re-arm POLL_ADD immediately if fd still wants events (edge-safe level poll)
            if (e->mask != 0 && (evm & (EPOLLERR | EPOLLHUP)) == 0) {
                e->generation = ++r->next_gen;
                if (aemi_uring_prep_poll(&r->ring, fd, e->mask, pack_tag(e->generation, fd)) == 0) {
                    e->armed = 1;
                }
            }
            uint16_t kflags = 0;
            if (evm & (EPOLLHUP | EPOLLRDHUP)) kflags |= AL_EV_EOF;
            if (evm & EPOLLERR) kflags |= AL_EV_ERROR;
            if ((evm & (EPOLLIN | EPOLLHUP | EPOLLERR)) && out < nevents) {
                eventlist[out].ident = (uint64_t)(uint32_t)fd;
                eventlist[out].filter = AL_EVFILT_READ;
                eventlist[out].flags = kflags;
                eventlist[out].fflags = 0;
                eventlist[out].data = 1;
                eventlist[out].udata = e->udata;
                out++;
            }
            if ((evm & EPOLLOUT) && (e->mask & EPOLLOUT) && out < nevents) {
                eventlist[out].ident = (uint64_t)(uint32_t)fd;
                eventlist[out].filter = AL_EVFILT_WRITE;
                eventlist[out].flags = kflags;
                eventlist[out].fflags = 0;
                eventlist[out].data = 1;
                eventlist[out].udata = e->udata;
                out++;
            }
        }
        aemi_uring_cq_advance(&r->ring, take);
        return out;
    }

    int ms = timeout ? (int)(timeout->tv_sec * 1000 + timeout->tv_nsec / 1000000) : -1;
    int cap = nevents > 256 ? 256 : nevents;
    int n = epoll_wait(r->epfd, r->ep_events, cap, ms);
    if (n <= 0) return n;
    for (int i = 0; i < n && out < nevents; i++) {
        int fd = (int)r->ep_events[i].data.u64;
        if (fd < 0 || fd >= MAX_TRACKED_FD) continue;
        fd_entry_t *e = &r->fds[fd];
        uint32_t evm = r->ep_events[i].events;
        uint16_t kflags = 0;
        if (evm & (EPOLLHUP | EPOLLRDHUP)) kflags |= AL_EV_EOF;
        if (evm & EPOLLERR) kflags |= AL_EV_ERROR;
        if ((evm & (EPOLLIN | EPOLLHUP | EPOLLERR)) && out < nevents) {
            eventlist[out].ident = (uint64_t)(uint32_t)fd;
            eventlist[out].filter = AL_EVFILT_READ;
            eventlist[out].flags = kflags;
            eventlist[out].fflags = 0;
            eventlist[out].data = 1;
            eventlist[out].udata = e->udata;
            out++;
        }
        if ((evm & EPOLLOUT) && (e->mask & EPOLLOUT) && out < nevents) {
            eventlist[out].ident = (uint64_t)(uint32_t)fd;
            eventlist[out].filter = AL_EVFILT_WRITE;
            eventlist[out].flags = kflags;
            eventlist[out].fflags = 0;
            eventlist[out].data = 1;
            eventlist[out].udata = e->udata;
            out++;
        }
    }
    return out;
}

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

typedef struct { int32_t fd; uint32_t mode; uint64_t slots; } worker_arg_t;

static int open_listener(const char *host, uint16_t port) {
    int v6 = strchr(host, ':') != NULL;
    int lfd = socket(v6 ? AF_INET6 : AF_INET, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (lfd < 0) return -1;
    int yes = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
    setsockopt(lfd, SOL_SOCKET, SO_REUSEPORT, &yes, sizeof yes);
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
    sqlite3_initialize();
    struct sigaction sa; memset(&sa, 0, sizeof sa); sa.sa_handler = on_term; sigemptyset(&sa.sa_mask);
    sigaction(SIGTERM, &sa, NULL); sigaction(SIGINT, &sa, NULL);

    g_db = getenv("SQLITE_PATH"); g_secret = getenv("JWT_SECRET");
    if (!g_db) g_db = "feed.db";
    if (!g_secret) g_secret = "twelve-dollar-challenge";
    const char *host = getenv("HOST"); if (!host) host = "127.0.0.1";
    const char *portS = getenv("PORT"); uint16_t port = portS ? (uint16_t)atoi(portS) : 3000;
    const char *be = getenv("AL_BACKEND");
    if (be && strcmp(be, "io_uring") == 0) g_use_uring = 1;

    int workers = argc > 1 ? atoi(argv[1]) : 1;
    uint64_t slots = argc > 2 ? (uint64_t)atoi(argv[2]) : 1024;
    if (workers < 1) workers = 1; if (workers > 64) workers = 64;
    if (slots < 1) slots = 1; if (slots > 16384) slots = 16384;

    if (workers == 1) {
        int lfd = open_listener(host, port);
        if (lfd < 0) { perror("bind/listen"); return 1; }
        g_lfds[0] = lfd; g_nlfds = 1;
        fprintf(stderr, "twelve-al-linux: listening on %s:%u backend=%s workers=1 slots=%llu\n",
                host, port, g_use_uring ? "io_uring" : "epoll", (unsigned long long)slots);
        worker_arg_t arg = { lfd, 10001, slots };
        worker_thread_fn(&arg);
        return 0;
    }

    pthread_t *th = calloc((size_t)workers, sizeof(pthread_t));
    worker_arg_t *args = calloc((size_t)workers, sizeof(worker_arg_t));
    pthread_attr_t attr; pthread_attr_init(&attr); pthread_attr_setstacksize(&attr, 4 * 1024 * 1024);
    for (int i = 0; i < workers; ++i) {
        int lfd = open_listener(host, port);
        if (lfd < 0) { perror("SO_REUSEPORT bind/listen"); return 1; }
        g_lfds[g_nlfds++] = lfd;
        args[i].fd = lfd; args[i].mode = 10002; args[i].slots = slots;
        pthread_create(&th[i], &attr, worker_thread_fn, &args[i]);
    }
    fprintf(stderr, "twelve-al-linux: listening on %s:%u backend=%s workers=%d (SO_REUSEPORT) slots/worker=%llu\n",
            host, port, g_use_uring ? "io_uring" : "epoll", workers, (unsigned long long)slots);
    for (int i = 0; i < workers; ++i) pthread_join(th[i], NULL);
    return 0;
}
