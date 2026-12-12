# io/file.al · Source · al

> Syntax-highlighted source code for al.std.io.file (io/file.al) with line anchors and clickable API links.

[Retour](https://g-cqd.github.io/al/fr/api)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. io/file.al

SOURCE · al.std.io.file

## io/file.al

Linear POSIX file handles ([`File`](/fr/api/al-std-io-file/file)) with typed `throws(IoError)`, production [`PosixFileSystem`](/fr/api/al-std-io-file/posixfilesystem), and zero-disk [`InMemoryFileSystem`](/fr/api/al-std-io-file/inmemoryfilesystem).

[← Back to al.std.io.file API](https://g-cqd.github.io/al/fr/api/al-std-io-file) [View io/file.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al)

Jump to definition

[IoError :12](https://g-cqd.github.io/al/fr/api/source/io-file-al#L12) [FileSystem :21](https://g-cqd.github.io/al/fr/api/source/io-file-al#L21) [File :30](https://g-cqd.github.io/al/fr/api/source/io-file-al#L30) [PosixFileSystem :91](https://g-cqd.github.io/al/fr/api/source/io-file-al#L91) [InMemoryFileSystem :105](https://g-cqd.github.io/al/fr/api/source/io-file-al#L105)

1.

/// Linear POSIX file handles (`File`) with typed `throws(IoError)`, production `PosixFileSystem`, and zero-disk `InMemoryFileSystem`.

2.

mod al.std.io.file

3.
4.

/// Direct POSIX / Darwin `libSystem.B.dylib` file I/O syscalls (zero Swift runtime!).

5.

native fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32

6.

native fun write(_ fd: i32, _ buf: Str, _ len: usize) -> i64

7.

native fun read(_ fd: i32, mut buf: Span<u8>, _ len: usize) -> i64

8.

native fun close(_ fd: i32) -> i32

9.

native fun unlink(_ path: Str) -> i32

10.
11.

/// Typed error enum for POSIX & in-memory file system operations.

12.

pub enum IoError {

13.

    case open_failed

14.

    case write_failed

15.

    case read_failed

16.

    case permission_denied(i32)

17.

}

18.
19.

/// Protocol seam abstracting file I/O so code defaults to `PosixFileSystem` in production

20.

/// and injects `InMemoryFileSystem` (zero-disk + fault injection!) in tests.

21.

pub protocol FileSystem {

22.

    fun is_in_memory() -> bool

23.

    fun default_mode() -> u32

24.

    spec {

25.

        ensures result == 420

26.

    }

27.

}

28.
29.

/// Linear POSIX file descriptor handle — must be explicitly closed (`defer { file.release() }`).

30.

pub linear struct File {

31.

    let fd: i32

32.
33.

    /// Returns the underlying open POSIX file descriptor integer.

34.

    ///

35.

    /// @returns Host OS file descriptor (`>= 0`).

36.

    pub fun raw_fd(self) -> i32 { self.fd }

37.
38.

    /// Default safe POSIX file creation mode (`0644` = `rw-r--r--`).

39.

    pub fun default_mode() -> u32

40.

    spec {

41.

        ensures result == 420

42.

    } {

43.

        420

44.

    }

45.
46.

    /// Combined Darwin `open(2)` flags for atomic overwrite (`O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC`).

47.

    pub fun write_create_flags() -> i32 {

48.

        0x0001 | 0x0200 | 0x0400 | 0x01000000

49.

    }

50.
51.

    /// Combined Darwin `open(2)` flags for safe read-only (`O_RDONLY | O_CLOEXEC`).

52.

    pub fun read_only_flags() -> i32 {

53.

        0x0000 | 0x01000000

54.

    }

55.
56.

    /// Opens a file for atomic write/create, throwing `IoError.open_failed` on error.

57.

    pub fun create_write(path: Str) throws(IoError) -> File {

58.

        let fd: i32 = open(path, File.write_create_flags(), File.default_mode())

59.

        if fd < 0 { throw IoError.open_failed }

60.

        File(fd: fd)

61.

    }

62.
63.

    /// Opens an existing file read-only, throwing `IoError.open_failed` on error.

64.

    pub fun open_read(path: Str) throws(IoError) -> File {

65.

        let fd: i32 = open(path, File.read_only_flags(), 0)

66.

        if fd < 0 { throw IoError.open_failed }

67.

        File(fd: fd)

68.

    }

69.
70.

    /// Writes `len` bytes from `data`, throwing `IoError.write_failed` on short/failed write.

71.

    pub fun write_str(self, _ data: Str, len: usize) throws(IoError) -> i64 {

72.

        let n: i64 = write(self.fd, data, len)

73.

        if n != (len as i64) { throw IoError.write_failed }

74.

        n

75.

    }

76.
77.

    /// Reads up to `len` bytes into `buf`, throwing `IoError.read_failed` on syscall error.

78.

    pub fun read_into(self, mut buf: Span<u8>, len: usize) throws(IoError) -> i64 {

79.

        let n: i64 = read(self.fd, mut buf, len)

80.

        if n < 0 { throw IoError.read_failed }

81.

        n

82.

    }

83.
84.

    /// Consumes this linear `File` handle and closes the POSIX file descriptor.

85.

    pub fun release(move self) {

86.

        let _c: i32 = close(self.fd)

87.

    }

88.

}

89.
90.

/// Live Darwin / POSIX [[FileSystem]] backed directly by `open`/`write`/`read`/`close`/`unlink`.

91.

pub struct PosixFileSystem: FileSystem {

92.

    /// Returns `false` because [[PosixFileSystem]] writes directly to the host OS filesystem.

93.

    pub fun is_in_memory() -> bool { false }

94.
95.

    /// Default safe POSIX file mode (`0644` = `420`).

96.

    pub fun default_mode() -> u32

97.

    spec {

98.

        ensures result == 420

99.

    } {

100.

        File.default_mode()

101.

    }

102.

}

103.
104.

/// Zero-disk deterministic [[FileSystem]] test double with call counters and typed [[IoError]] fault injection.

105.

pub struct InMemoryFileSystem: FileSystem {

106.

    var open_count: u32

107.

    var bytes_written: usize

108.

    var injected_errno: i32

109.
110.

    /// Returns `true` because [[InMemoryFileSystem]] never touches host disk storage.

111.

    pub fun is_in_memory() -> bool { true }

112.
113.

    /// Default safe POSIX file mode (`0644` = `420`).

114.

    pub fun default_mode() -> u32

115.

    spec {

116.

        ensures result == 420

117.

    } {

118.

        File.default_mode()

119.

    }

120.
121.

    /// Creates a clean zero-disk [[InMemoryFileSystem]] test double.

122.

    ///

123.

    /// @returns Empty test double with zero writes and no injected fault.

124.

    pub fun create() -> InMemoryFileSystem {

125.

        InMemoryFileSystem(open_count: 0, bytes_written: 0, injected_errno: 0)

126.

    }

127.
128.

    /// Arms a one-shot POSIX `errno` fault thrown by the next [[InMemoryFileSystem.record_write]].

129.

    ///

130.

    /// @param errno_code POSIX `errno` integer to surface via `IoError.permission_denied`.

131.

    pub fun inject_failure(mut self, errno_code: i32) {

132.

        self.injected_errno = errno_code

133.

    }

134.
135.

    /// Records a simulated write of `byte_len` bytes, or throws `IoError.permission_denied` if armed.

136.

    ///

137.

    /// @param byte_len Simulated number of bytes written.

138.

    /// @throws IoError `permission_denied(errno_code)` when a fault was injected.

139.

    pub fun record_write(mut self, byte_len: usize) throws(IoError) {

140.

        if self.injected_errno != 0 {

141.

            let err: i32 = self.injected_errno

142.

            self.injected_errno = 0

143.

            throw IoError.permission_denied(err)

144.

        }

145.

        self.open_count += 1

146.

        self.bytes_written += byte_len

147.

    }

148.

}

149.
150.

suite "FileSystem Protocol (Linear File + Typed throws(IoError) & InMemoryFileSystem)" {

151.

    throws test "InMemoryFileSystem records writes and throws deterministic typed IoError without touching disk" {

152.

        var fs: InMemoryFileSystem = InMemoryFileSystem.create()

153.

        try fs.record_write(64)

154.

        fs.inject_failure(errno_code: 13) // EACCES

155.

        let caught_errno: i32 = do {

156.

            try fs.record_write(32)

157.

            0

158.

        } catch err {

159.

            switch err {

160.

                case .permission_denied(code) { code }

161.

                default { -1 }

162.

            }

163.

        }

164.

        try fs.record_write(16)

165.

        fs.open_count == 2 && fs.bytes_written == 80 && caught_errno == 13

166.

    }

167.
168.

    serialized throws test "Linear File writes & reads a real file via throws(IoError) + defer { f.release() }" {

169.

        let path: Str = "/tmp/al-pure-posix-io-test.txt"

170.

        defer { let _u: i32 = unlink(path) }

171.
172.

        let wf: File = try File.create_write(path: path)

173.

        defer { wf.release() }

174.

        let wrote: i64 = try wf.write_str("al-pure-posix", len: 13)

175.
176.

        let rf: File = try File.open_read(path: path)

177.

        defer { rf.release() }

178.

        var buf: Span<u8> = StackBuf.alloc(32)

179.

        let nread: i64 = try rf.read_into(mut buf, len: 13)

180.
181.

        let missing_caught: bool = do {

182.

            let bad: File = try File.open_read(path: "/nonexistent/al-path-should-fail")

183.

            defer { bad.release() }

184.

            false

185.

        } catch err {

186.

            switch err {

187.

                case .open_failed { true }

188.

                default { false }

189.

            }

190.

        }

191.
192.

        wrote == 13 && nread == 13 && buf[0] == 97 && buf[1] == 108 && buf[12] == 120 && missing_caught

193.

    }

194.

}

195.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
