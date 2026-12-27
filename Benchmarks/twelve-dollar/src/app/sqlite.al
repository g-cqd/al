/// Thin zero-overhead SQLite3 FFI wrapper over public `libsqlite3` (`proven`, zero heap allocations).
proven mod src.app.sqlite

extern "C" {
    fun sqlite3_open_v2(_ path: Span<u8>, db: inout Span<u64>, _ flags: i32, _ vfs: u64) -> i32
    fun sqlite3_busy_timeout(_ db: u64, _ ms: i32) -> i32
    fun sqlite3_exec(_ db: u64, _ sql: Span<u8>, _ callback: u64, _ arg: u64, _ errmsg: u64) -> i32
    fun sqlite3_prepare_v3(_ db: u64, _ sql: Span<u8>, _ n: i32, _ flags: u32, stmt: inout Span<u64>, _ tail: u64) -> i32
    fun sqlite3_bind_int64(_ stmt: u64, _ index: i32, _ value: i64) -> i32
    fun sqlite3_bind_text(_ stmt: u64, _ index: i32, _ text: Span<u8>, _ n: i32, _ destructor: i64) -> i32
    fun sqlite3_step(_ stmt: u64) -> i32
    fun sqlite3_reset(_ stmt: u64) -> i32
    fun sqlite3_column_int64(_ stmt: u64, _ col: i32) -> i64
    fun sqlite3_column_text(_ stmt: u64, _ col: i32) -> Str
    fun sqlite3_column_bytes(_ stmt: u64, _ col: i32) -> i32
    fun sqlite3_changes(_ db: u64) -> i32
    fun memcpy(dst: inout Span<u8>, _ src: Str, _ n: usize) -> Str
}

/// Thin SQLite3 wrapper over public `libsqlite3` (handles are raw pointers as `u64`, zero heap alloc).
pub struct Sqlite {
    pub static var rowCode: i32 spec { effects no_alloc, no_recursion; ensures result == 100 } { 100 }
    pub static var doneCode: i32 spec { effects no_alloc, no_recursion; ensures result == 101 } { 101 }

    /// Opens `path` (NUL-terminated) read/write, no-mutex, WAL + synchronous=NORMAL. Returns the handle or `0`.
    pub static fun open(_ path: Span<u8>, exclusive: bool) -> u64
    spec { effects no_alloc, no_recursion } {
        var h = Span<u64>(stack: 1)
        h[0] = 0
        let rc: i32 = sqlite3_open_v2(path, &h, 0x8002, 0)
        if rc != 0 || h[0] == 0 {
            return 0
        }
        let _t: i32 = sqlite3_busy_timeout(h[0], 5000)
        if exclusive {
            let _ex: i32 = sqlite3_exec(h[0], b"PRAGMA locking_mode=EXCLUSIVE;\0", 0, 0, 0)
        }
        let pragma: Span<u8> = b"PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA cache_size=-65536; PRAGMA mmap_size=268435456; PRAGMA temp_store=MEMORY; PRAGMA journal_size_limit=67108864; PRAGMA wal_autocheckpoint=0;\0"
        let _e: i32 = sqlite3_exec(h[0], pragma, 0, 0, 0)
        h[0]
    }

    /// Prepares a persistent statement from a NUL-terminated SQL string; returns `0` on failure.
    pub static fun prepare(_ db: u64, _ sql: Span<u8>) -> u64
    spec { effects no_alloc, no_recursion } {
        var s = Span<u64>(stack: 1)
        s[0] = 0
        let rc: i32 = sqlite3_prepare_v3(db, sql, -1, 1, &s, 0)
        rc == 0 ? s[0] : 0
    }

    pub static fun bindInt(_ stmt: u64, index: i32, _ v: i64)
    spec { effects no_alloc, no_recursion } {
        let _r: i32 = sqlite3_bind_int64(stmt, index, v)
    }

    /// Binds `buf[0..n)` as TEXT (`SQLITE_TRANSIENT` copy).
    pub static fun bindText(_ stmt: u64, index: i32, _ buf: Span<u8>, n: usize)
    spec { effects no_alloc, no_recursion } {
        let _r: i32 = sqlite3_bind_text(stmt, index, buf, n as i32, -1)
    }

    pub static fun step(_ stmt: u64) -> i32
    spec { effects no_alloc, no_recursion } { sqlite3_step(stmt) }

    pub static fun reset(_ stmt: u64)
    spec { effects no_alloc, no_recursion } { let _r: i32 = sqlite3_reset(stmt) }

    pub static fun columnInt(_ stmt: u64, col: i32) -> i64
    spec { effects no_alloc, no_recursion } { sqlite3_column_int64(stmt, col) }

    pub static fun changes(_ db: u64) -> i32
    spec { effects no_alloc, no_recursion } { sqlite3_changes(db) }

    /// Returns the raw byte count of TEXT/BLOB column `col`.
    pub static fun columnBytes(_ stmt: u64, col: i32) -> usize
    spec { effects no_alloc, no_recursion } {
        let n: i32 = sqlite3_column_bytes(stmt, col)
        n > 0 ? (n as usize) : 0
    }

    /// Copies TEXT/BLOB column `col` directly into `dst[at..)` (clamped to remaining capacity); returns bytes written.
    pub static fun columnCopyInto(_ stmt: u64, col: i32, dst: inout Span<u8>, at offset: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let p: Str = sqlite3_column_text(stmt, col)
        let n: i32 = sqlite3_column_bytes(stmt, col)
        if (p as u64) == 0 || n <= 0 || offset >= dst.count {
            return 0
        }
        var len = n as usize
        if len > dst.count - offset {
            len = dst.count - offset
        }
        var slice: Span<u8> = dst[offset..(offset +% len)]
        let _c: Str = memcpy(&slice, p, len)
        len
    }

    /// Copies TEXT column `col` into `dst` (clamped to `dst.count`); returns its length.
    pub static fun columnText(_ stmt: u64, col: i32, dst: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        Sqlite.columnCopyInto(stmt, col: col, &dst, at: 0)
    }
}

test "Sqlite constants match SQLITE_ROW and SQLITE_DONE" {
    expect(Sqlite.rowCode == 100 && Sqlite.doneCode == 101)
}
