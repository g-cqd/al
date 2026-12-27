# `$12 Server Challenge` — `al 0.64.0+w64` Reference Server (`kqueue` / Linux `epoll` / Linux `io_uring`)

Memory-safe, concurrency-safe, 100% `proven mod` implementation of `arjaythedev/twelve-dollar-server-challenge` (`SPEC.md`, **42/42** golden/functional tests passing on both 1w and 4w) built on `al 0.64.0+w64`'s `proven` standard library (`std/http/*`, `std/encoding/json/*`, `std/http/auth.al`, `std/net/reactor.al` linear `KqueueReactor`, `std/time/clock.al`) and public-API SQLite 3.54.1 (`SQLITE_THREADSAFE=2`, zero internal B-tree struct hacks).

## Quality & Formal Verification (`al 0.64.0+w64`)

- **Lint:** `al lint src` → **`7` files | `0` violations** (`ruleMask = 16383`, `<= 500L`/file, `CC <= 12`).
- **Static Check:** `al check --auto src/server/worker.al` → **`37` files | `731` funs, `1,121` calls, `0` errors** (`12.7 ms`).
- **Formal RUP Verification:** `al verify --auto src/server/worker.al` → **`37` files | `70` RUP-certified proofs, `0` errors** (`15.4 ms`, 100% `proven mod` with explicit `effects io.net, io.clock, no_alloc, no_recursion` contracts).
- **Pure-`al` Unit Tests:** `al test --auto --sanitize=all --check-leaks src/app/bytes.al src/app/jwt.al` → **PASS (`0` leaks)**.

## Build

### macOS (`kqueue` + `KqueueReactor`)
```bash
# 1. Compile SQLite 3.54.1 amalgamation with multi-thread mode (no global mutex across workers)
clang -O3 -DSQLITE_THREADSAFE=2 -DSQLITE_DEFAULT_MEMSTATUS=0 \
  -DSQLITE_OMIT_PROGRESS_CALLBACK -DSQLITE_OMIT_SHARED_CACHE -DSQLITE_MAX_EXPR_DEPTH=0 \
  -c sqlite3.c -o sqlite3.o

# 2. Compile the 100% proven `al` server object with canonical `al 0.64` CLI
al build --emit=obj -O3 --auto src/server/worker.al -o /tmp/twelve_al.o

# 3. Link with the multi-worker launcher and run
clang -O3 runner.c /tmp/twelve_al.o sqlite3.o -lpthread -o twelve-al
SQLITE_PATH=feed.db JWT_SECRET=twelve-dollar-challenge HOST=127.0.0.1 PORT=3000 ./twelve-al 4 1024
```

### Linux `aarch64-unknown-linux-musl` (`epoll` or `io_uring`)
`runner_linux.c` links against `CAemiIOURing.c` (`Aemi >= v0.1.13`, `IORING_SETUP_SINGLE_ISSUER | IORING_SETUP_DEFER_TASKRUN | IORING_REGISTER_RESTRICTIONS`) and supports `AL_BACKEND=epoll` (default) or `AL_BACKEND=io_uring` with per-worker `SO_REUSEPORT`.

## Live Observed Results (`al 0.64.0+w64`, 0% errors, 42/42 SPEC tests)

### macOS arm64 (`oha -c 128 -z 8s`, 128 keep-alive conns, fresh 238 MB seed DB, SQLite 3.54.1 `SQLITE_THREADSAFE=2`)
| Server | `/feed` req/s | `/feed` p50 | `/feed` p99 | `/posts/250k` req/s | `/posts/250k` p50 / p99 | RSS |
|---|---:|---:|---:|---:|---:|---:|
| **`twelve-al 0.64.0+w64` (1w, `proven mod`)** | **33,619** | **3.76 ms** | **4.12 ms** | **97,895** | **1.27 / 2.58 ms** | **6.8 MB** |
| **`twelve-al 0.64.0+w64` (4w, `proven mod`)** | **89,827** | **1.27 ms** | **2.93 ms** | **103,107** | **1.23 / 1.43 ms** | **9.7 MB** |
| *Prior `twelve-al` baseline (Dec 20, 2026, 1w)* | 33,215 | 3.88 ms | 4.32 ms | 81,026 | — | 6.7 MB |
| *Prior `twelve-al` baseline (Dec 20, 2026, 4w)* | 67,187 | 1.89 ms | 2.52 ms | 72,423 | — | 9.6 MB |
| *Reference `#120 cpp-uwebsockets-v2` (1w)* | 36,779 | 3.47 ms | 6.95 ms | 82,178 | — | 3.7 MB |

*(Deltas vs prior `twelve-al` baseline on identical macOS arm64 hardware: **+20.8% `/posts/250k` 1w** [`81,026 → 97,895` req/s], **+33.7% `/feed` 4w** [`67,187 → 89,827` req/s], **+42.4% `/posts/250k` 4w** [`72,423 → 103,107` req/s], while upgrading every single `.al` module to 100% `proven mod` with `70` RUP-certified proofs!)*

### Historical 2-VM Linux `7.3.9-0-virt` aarch64 Lab (Dec 20, 2026, `vmr guest switch`, 64 keep-alive conns, 238 MB seed DB)
| Server (Linux 7.3.9) | `/feed` req/s | `/feed` p50 | `/feed` p99 | CPU µs/req | `/posts/250k` req/s | RSS |
|---|---:|---:|---:|---:|---:|---:|
| **`twelve-al io_uring` (1w)** | **19,574 – 43,839** | **1.45 ms** | **2.44 ms** | 48.1 µs | **37,956 – 116,125** | 40.2 MB |
| **`#74 c-epoll-74` (1w)** | 15,858 – 42,579 | 1.51 ms | 1.72 ms | 45.9 µs | 90,454 – 127,368 | 3.4–7.1 MB |
| **`twelve-aemihttp ioUring` (1w)** | **28,696 – 31,673** | **1.96 ms** | **2.29 ms** | **36.8 – 38.7 µs** | **67,838 – 85,005** | 27.2–28.5 MB |
| **`twelve-aemihttp ioUring` (2w)** | **40,391** | **1.10 ms** | **4.06 ms** | 56.3 µs | **82,644** | 33.8 MB |
| **`twelve-al io_uring` (2w RP)** | **35,896** | **1.52 ms** | **5.21 ms** | — | **93,380** | 82.6 MB |
