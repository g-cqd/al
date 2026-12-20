# `$12 Server Challenge` — `al` Reference Server (`kqueue` / Linux `epoll` / Linux `io_uring`)

Memory-safe, concurrency-safe implementation of `arjaythedev/twelve-dollar-server-challenge` (`SPEC.md`, 42/42 golden/functional tests passing) built on `al`'s `proven` standard library (`std/http/*`, `std/text/json*`, `std/http/auth.al`, `std/net/io_uring.al`) and public-API SQLite 3.54 (`SQLITE_THREADSAFE=2`, zero internal B-tree struct hacks).

## Build

### macOS (`kqueue`)
```bash
al build src/server/worker.al --std-path ../../std --target llvm -o /tmp/twelve_al.ll
clang -O3 -flto -Wno-override-module /tmp/twelve_al.ll runner.c sqlite3.o -lpthread -o twelve-al
SQLITE_PATH=feed.db JWT_SECRET=twelve-dollar-challenge HOST=127.0.0.1 PORT=3000 ./twelve-al 4 1024
```

### Linux `aarch64-unknown-linux-musl` (`epoll` or `io_uring`)
`runner_linux.c` links against `CAemiIOURing.c` (`Aemi >= v0.1.13`, `IORING_SETUP_SINGLE_ISSUER | IORING_SETUP_DEFER_TASKRUN | IORING_REGISTER_RESTRICTIONS`) and supports `AL_BACKEND=epoll` (default) or `AL_BACKEND=io_uring` with per-worker `SO_REUSEPORT`.

## Observed Head-to-Head Results (Dec 20, 2026, 0% errors)

### macOS arm64 (`oha`, 128 keep-alive conns, fresh 238 MB seed DB)
| Server | `/feed` req/s | `/feed` p50 | `/feed` p99 | CPU µs/req | `/posts/250k` req/s | RSS |
|---|---:|---:|---:|---:|---:|---:|
| **`#120 cpp-uwebsockets-v2` (1w)** | 36,779 | 3.47 ms | 6.95 ms | 27.0 µs | 82,178 | 3.7 MB |
| **`twelve-al` (1w, MT-safe SQLite)** | **33,215** | 3.88 ms | **4.32 ms** | **30.0 µs** | **81,026** | 6.7 MB |
| **`twelve-al` (4w)** | **67,187** | **1.89 ms** | **2.52 ms** | — | 72,423 | 9.6 MB |
| **`twelve-aemihttp` (4w, `SyncHTTPResponder`)** | 50,052 – 57,914 | 2.17 ms | 2.91 ms | 64.2 µs | 68,083 | 14.1 MB |

### 2-VM Linux `7.3.9-0-virt` aarch64 Lab (`vmr guest switch`, 64 keep-alive conns, 238 MB seed DB)
| Server (Linux 7.3.9) | `/feed` req/s | `/feed` p50 | `/feed` p99 | CPU µs/req | `/posts/250k` req/s | RSS |
|---|---:|---:|---:|---:|---:|---:|
| **`twelve-al io_uring` (1w)** | **19,574 – 43,839** | **1.45 ms** | **2.44 ms** | 48.1 µs | **37,956 – 116,125** | 40.2 MB |
| **`#74 c-epoll-74` (1w)** | 15,858 – 42,579 | 1.51 ms | 1.72 ms | 45.9 µs | 90,454 – 127,368 | 3.4–7.1 MB |
| **`twelve-aemihttp ioUring` (1w)** | **28,696 – 31,673** | 1.96 ms | **2.29 ms** | **36.8 – 38.7 µs** | **67,838 – 85,005** | 27.2–28.5 MB |
| **`twelve-aemihttp ioUring` (2w)** | **40,391** | **1.10 ms** | **4.06 ms** | 56.3 µs | **82,644** | 33.8 MB |
| **`twelve-al io_uring` (2w RP)** | **35,896** | 1.52 ms | 5.21 ms | — | **93,380** | 82.6 MB |
