mod al.bootstrap.driver

/// Direct POSIX file I/O syscalls (`libSystem.B.dylib` / `libc`) for pure-`al` self-hosted compilation.
native fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
native fun lseek(_ fd: i32, _ offset: i64, _ whence: i32) -> i64
native fun read(_ fd: i32, mut buf: Span<u8>, _ len: usize) -> i64
native fun write(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64
native fun close(_ fd: i32) -> i32

/// Pure-`al` end-to-end self-hosted compiler driver (`SelfHostDriver`).
///
/// Reads `.al` source files directly via POSIX syscalls (`open`/`lseek`/`read`/`close`),
/// executes the full self-hosted compiler pipeline (`al_lex_tokenize` → `al_parse_file` →
/// `al_check_module` → `al_lint_module` → `al_emit_arm64_module` → `al_emit_macho_object` /
/// `al_emit_elf64_object`), and writes linkable `.o` binaries directly to disk with zero C I/O glue.
pub struct SelfHostDriver {
    /// Packs self-hosted check & lint results into one `u64` status word:
    /// `[ tok_count: 32 | lint_mask: 8 | check_err: 8 | parse_err: 8 | io_err: 8 ]`.
    pub fun pack_status(
        tok_count: usize, lint_mask: u64, check_err: u64, parse_err: u64, io_err: u64
    ) -> u64
    spec {
        ensures ((result >> 32) & 0xFFFFFFFF) == ((tok_count as u64) & 0xFFFFFFFF)
        ensures (result & 0xFF) == (io_err & 0xFF)
    } {
        let a: u64 = ((tok_count as u64) << 32) | ((lint_mask & 0xFF) << 24)
        let b: u64 = ((check_err & 0xFF) << 16) | ((parse_err & 0xFF) << 8) | (io_err & 0xFF)
        a | b
    }

    private fun read_exact(_ fd: i32, mut dst: Span<u8>) -> bool {
        let got: i64 = read(fd, mut dst, dst.count)
        got == (dst.count as i64)
    }

    private fun write_all(_ path: Str, _ data: Span<u8>, len: usize) -> i64 {
        // Darwin O_WRONLY | O_CREAT | O_TRUNC = 0x0001 | 0x0200 | 0x0400 = 0x0601
        let fd: i32 = open(path, 0x0601, 420)
        if fd < 0 { return -1 }
        let wrote: i64 = write(fd, data, len)
        let _c: i32 = close(fd)
        wrote
    }

    /// Reads `path` via POSIX syscalls, then runs self-hosted lex + parse + check + lint.
    pub fun check_and_lint_file(_ path: Str) -> u64 {
        let fd: i32 = open(path, 0, 0)
        if fd < 0 {
            return SelfHostDriver.pack_status(tok_count: 0, lint_mask: 0, check_err: 0, parse_err: 0, io_err: 1)
        }
        let fsz: i64 = lseek(fd, 0, 2)
        let _r: i64 = lseek(fd, 0, 0)
        if fsz <= 0 || fsz > 1_048_576 {
            let _c: i32 = close(fd)
            return SelfHostDriver.pack_status(tok_count: 0, lint_mask: 0, check_err: 0, parse_err: 0, io_err: 2)
        }
        let slen: usize = fsz as usize
        var src: Span<u8> = HeapBuf.alloc(slen)
        defer { HeapBuf.free(src) }
        let ok: bool = SelfHostDriver.read_exact(fd, mut src)
        let _c: i32 = close(fd)
        if !ok {
            return SelfHostDriver.pack_status(tok_count: 0, lint_mask: 0, check_err: 0, parse_err: 0, io_err: 3)
        }

        var raw_toks: Span<u64> = HeapBuf.alloc_u64(slen + 16)
        defer { HeapBuf.free(raw_toks) }
        var scratch: Span<u8> = StackBuf.alloc(8)
        let tcnt: usize = al_lex_tokenize(src, mut raw_toks, mut scratch)
        let tcap: usize = tcnt > 0 ? tcnt : 1
        var toks: Span<u64> = HeapBuf.alloc_u64(tcap)
        var nodes: Span<u64> = HeapBuf.alloc_u64(tcap + 16)
        defer { HeapBuf.free(toks); HeapBuf.free(nodes) }
        for i in 0..tcnt { toks[i] = raw_toks[i] }

        var meta: Span<u64> = StackBuf.alloc_u64(8)
        var divf: Span<u8> = StackBuf.alloc(8)
        let parse_err: u64 = al_parse_file(src, toks, mut nodes, mut meta)
        let check_err: u64 = al_check_module(src, toks, meta, mut divf)
        let lint_mask: u64 = al_lint_module(src, toks)
        SelfHostDriver.pack_status(
            tok_count: tcnt, lint_mask: lint_mask, check_err: check_err, parse_err: parse_err, io_err: 0
        )
    }

    private fun emit_from_source(_ src: Span<u8>, out out_path: Str, format fmt: u32) -> i64 {
        var raw_toks: Span<u64> = HeapBuf.alloc_u64(src.count + 16)
        defer { HeapBuf.free(raw_toks) }
        var scratch: Span<u8> = StackBuf.alloc(8)
        let tcnt: usize = al_lex_tokenize(src, mut raw_toks, mut scratch)
        let tcap: usize = tcnt > 0 ? tcnt : 1
        var toks: Span<u64> = HeapBuf.alloc_u64(tcap)
        var nodes: Span<u64> = HeapBuf.alloc_u64(tcap + 16)
        var code: Span<u8> = HeapBuf.alloc(65536)
        var obj: Span<u8> = HeapBuf.alloc(65536)
        var dir: Span<u64> = HeapBuf.alloc_u64(1024)
        defer {
            HeapBuf.free(toks); HeapBuf.free(nodes)
            HeapBuf.free(code); HeapBuf.free(obj); HeapBuf.free(dir)
        }
        for i in 0..tcnt { toks[i] = raw_toks[i] }

        var meta: Span<u64> = StackBuf.alloc_u64(8)
        if al_parse_file(src, toks, mut nodes, mut meta) != 0 { return -4 }
        let text_len: usize = al_emit_arm64_module(src, toks, nodes, meta, mut code, mut dir)
        if text_len == 0 { return -5 }
        let obj_len: usize = fmt == 0 ? al_emit_macho_object(src, toks, code, text_len: text_len, dir, mut obj) : al_emit_elf64_object(src, toks, code, text_len: text_len, dir, machine: 183, mut obj)
        if obj_len == 0 { return -6 }
        SelfHostDriver.write_all(out_path, obj, len: obj_len)
    }

    /// Compiles `in_path` directly to a Mach-O (`fmt == 0`) or ELF64 (`fmt == 1`) `.o` file at `out_path`.
    pub fun compile_to_object(_ in_path: Str, out out_path: Str, format fmt: u32) -> i64 {
        let fd: i32 = open(in_path, 0, 0)
        if fd < 0 { return -1 }
        let fsz: i64 = lseek(fd, 0, 2)
        let _r: i64 = lseek(fd, 0, 0)
        if fsz <= 0 || fsz > 1_048_576 {
            let _c: i32 = close(fd)
            return -2
        }
        var src: Span<u8> = HeapBuf.alloc(fsz as usize)
        defer { HeapBuf.free(src) }
        let ok: bool = SelfHostDriver.read_exact(fd, mut src)
        let _c: i32 = close(fd)
        if !ok { return -3 }
        SelfHostDriver.emit_from_source(src, out: out_path, format: fmt)
    }
}

/// Top-level C-ABI bootstrap entry point: pure-`al` POSIX file read + lex + parse + check + lint.
pub fun al1_check_and_lint_file(_ path: Str) -> u64 {
    SelfHostDriver.check_and_lint_file(path)
}

/// Top-level C-ABI bootstrap entry point: pure-`al` `.al` → Mach-O/ELF64 `.o` compiler.
pub fun al1_compile_to_object(_ in_path: Str, out out_path: Str, format fmt: u32) -> i64 {
    SelfHostDriver.compile_to_object(in_path, out: out_path, format: fmt)
}
