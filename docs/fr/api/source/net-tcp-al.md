# net/tcp.al · Source · al

> Syntax-highlighted source code for al.std.net.tcp (net/tcp.al) with line anchors and clickable API links.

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
3. net/tcp.al

SOURCE · al.std.net.tcp

## net/tcp.al

Pure-`al` POSIX BSD TCP sockets ([`TcpListener`](/fr/api/al-std-net-tcp/tcplistener), [`TcpStream`](/fr/api/al-std-net-tcp/tcpstream)) with Darwin `kqueue(2)` readiness, typed `throws(NetError)`, and [`FakeTransport`](/fr/api/al-std-net-tcp/faketransport).

[← Back to al.std.net.tcp API](https://g-cqd.github.io/al/fr/api/al-std-net-tcp) [View net/tcp.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al)

Jump to definition

[NetError :27](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L27) [SocketTransport :41](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L41) [TcpStream :53](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L53) [TcpListener :117](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L117) [Tcp :180](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L180) [FakeTransport :248](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L248)

1.

/// Pure-`al` POSIX BSD TCP sockets (`TcpListener`, `TcpStream`) with Darwin `kqueue(2)` readiness, typed `throws(NetError)`, and `FakeTransport`.

2.

mod al.std.net.tcp

3.
4.

/// Direct POSIX / Darwin `libSystem.B.dylib` native OS syscalls (zero Swift bridge, zero C wrapper!).

5.

native fun socket(_ domain: i32, _ kind: i32, _ proto: i32) -> i32

6.

native fun setsockopt(_ fd: i32, _ level: i32, _ opt: i32, _ val: Span<u32>, _ len: u32) -> i32

7.

native fun bind(_ fd: i32, _ addr: Span<u8>, _ len: u32) -> i32

8.

native fun listen(_ fd: i32, _ backlog: i32) -> i32

9.

native fun getsockname(_ fd: i32, mut addr: Span<u8>, mut len: Span<u32>) -> i32

10.

native fun accept(_ fd: i32, mut addr: Span<u8>, mut len: Span<u32>) -> i32

11.

native fun connect(_ fd: i32, _ addr: Span<u8>, _ len: u32) -> i32

12.

native fun send(_ fd: i32, _ buf: Str, _ len: usize, _ flags: i32) -> i64

13.

native fun recv(_ fd: i32, mut buf: Span<u8>, _ len: usize, _ flags: i32) -> i64

14.

native fun kqueue() -> i32

15.

native fun kevent(

16.

    _ kq: i32,

17.

    _ changelist: Span<u8>,

18.

    _ nchanges: i32,

19.

    mut eventlist: Span<u8>,

20.

    _ nevents: i32,

21.

    _ timeout: Span<u8>

22.

) -> i32

23.

native fun close(_ fd: i32) -> i32

24.

native fun getpid() -> i32

25.
26.

/// Typed error domain for POSIX TCP socket, listener, and Darwin `kqueue` operations.

27.

pub enum NetError {

28.

    case socket_failed

29.

    case bind_failed

30.

    case listen_failed

31.

    case connect_failed

32.

    case kqueue_failed

33.

    case accept_failed

34.

    case send_failed

35.

    case recv_failed

36.

}

37.
38.

/// Protocol seam separating real OS sockets ([[Tcp]]) from deterministic in-memory

39.

/// fault-injectable network test doubles ([[FakeTransport]]).

40.

/// `FormalSAT` enforces the backlog safety law (`1 <= result <= 4096`) on every conforming transport!

41.

pub protocol SocketTransport {

42.

    fun is_fake() -> bool

43.

    fun clamp_backlog(_ requested: i32) -> i32

44.

    spec {

45.

        ensures result >= 1 && result <= 4096

46.

    }

47.

}

48.
49.

/// Linear POSIX TCP connection stream — must be explicitly released (`defer { stream.release() }`).

50.

///

51.

/// Declared `linear` so `AlCheck` proves at compile time that every open socket descriptor

52.

/// is closed on both normal return and `throw` paths with zero descriptor leaks.

53.

pub linear struct TcpStream {

54.

    let fd: i32

55.

    let peer_port: u16

56.
57.

    /// Returns the underlying open POSIX socket file descriptor.

58.

    pub fun raw_fd(self) -> i32 { self.fd }

59.
60.

    /// Returns the remote peer TCP port number in host byte order.

61.

    pub fun port(self) -> u16 { self.peer_port }

62.
63.

    /// Connects a new linear [[TcpStream]] to `127.0.0.1:port`.

64.

    ///

65.

    /// @param port Loopback TCP port number to connect to.

66.

    /// @returns Connected linear [[TcpStream]].

67.

    /// @throws NetError `socket_failed` or `connect_failed`.

68.

    /// @see TcpListener.bind_loopback

69.

    pub fun connect_loopback(port: u16) throws(NetError) -> TcpStream {

70.

        let fd: i32 = socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())

71.

        if fd < 0 { throw NetError.socket_failed }

72.

        var target: Span<u8> = StackBuf.alloc(16)

73.

        Tcp.encode_loopback_sockaddr(mut target, port: port)

74.

        if connect(fd, target, 16) != 0 {

75.

            let _c: i32 = close(fd)

76.

            throw NetError.connect_failed

77.

        }

78.

        TcpStream(fd: fd, peer_port: port)

79.

    }

80.
81.

    /// Waits via Darwin `kqueue(2)` for incoming data on this stream (1-second timeout).

82.

    pub fun wait_readable(self) throws(NetError) -> bool {

83.

        try Tcp.wait_readable_fd(self.fd)

84.

    }

85.
86.

    /// Sends `len` bytes from `data` over this TCP stream.

87.

    ///

88.

    /// @param data UTF-8 string bytes to send.

89.

    /// @param len Number of bytes to transmit.

90.

    /// @returns Number of bytes written (`== len`).

91.

    /// @throws NetError `send_failed` on short or failed transmit.

92.

    pub fun send_str(self, _ data: Str, len: usize) throws(NetError) -> i64 {

93.

        let n: i64 = send(self.fd, data, len, 0)

94.

        if n != (len as i64) { throw NetError.send_failed }

95.

        n

96.

    }

97.
98.

    /// Receives up to `len` bytes into `buf`.

99.

    ///

100.

    /// @param buf Destination mutable byte buffer.

101.

    /// @param len Maximum number of bytes to read.

102.

    /// @returns Number of bytes received (`>= 0`).

103.

    /// @throws NetError `recv_failed` when `recv(2)` returns `< 0`.

104.

    pub fun recv_into(self, mut buf: Span<u8>, len: usize) throws(NetError) -> i64 {

105.

        let n: i64 = recv(self.fd, mut buf, len, 0)

106.

        if n < 0 { throw NetError.recv_failed }

107.

        n

108.

    }

109.
110.

    /// Consumes this linear [[TcpStream]] and closes the underlying POSIX socket descriptor.

111.

    pub fun release(move self) {

112.

        let _c: i32 = close(self.fd)

113.

    }

114.

}

115.
116.

/// Linear POSIX TCP listening socket bound to a local IPv4 address and port.

117.

pub linear struct TcpListener {

118.

    let fd: i32

119.

    let local_port: u16

120.
121.

    /// Returns the underlying open POSIX listening socket file descriptor.

122.

    pub fun raw_fd(self) -> i32 { self.fd }

123.
124.

    /// Returns the bound local TCP port number in host byte order.

125.

    pub fun port(self) -> u16 { self.local_port }

126.
127.

    /// Binds and listens on `127.0.0.1:port` (`port == 0` assigns an ephemeral OS port).

128.

    ///

129.

    /// @param port Requested port (`0` for ephemeral assignment).

130.

    /// @param backlog Desired listen queue depth (clamped to `[1, 4096]`).

131.

    /// @returns Bound linear [[TcpListener]].

132.

    /// @throws NetError `socket_failed`, `bind_failed`, or `listen_failed`.

133.

    /// @see TcpStream.connect_loopback

134.

    pub fun bind_loopback(port: u16, backlog: i32) throws(NetError) -> TcpListener {

135.

        let fd: i32 = socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())

136.

        if fd < 0 { throw NetError.socket_failed }

137.

        var yes: Span<u32> = StackBuf.alloc_u32(1)

138.

        yes[0] = 1

139.

        let _s: i32 = setsockopt(fd, Tcp.sol_socket(), Tcp.so_reuseaddr(), yes, 4)

140.
141.

        var addr: Span<u8> = StackBuf.alloc(16)

142.

        Tcp.encode_loopback_sockaddr(mut addr, port: port)

143.

        if bind(fd, addr, 16) != 0 {

144.

            let _c: i32 = close(fd)

145.

            throw NetError.bind_failed

146.

        }

147.

        if listen(fd, Tcp.clamp_backlog(backlog)) != 0 {

148.

            let _c: i32 = close(fd)

149.

            throw NetError.listen_failed

150.

        }

151.

        var bound: Span<u8> = StackBuf.alloc(16)

152.

        var blen: Span<u32> = StackBuf.alloc_u32(1)

153.

        blen[0] = 16

154.

        let _g: i32 = getsockname(fd, mut bound, mut blen)

155.

        TcpListener(fd: fd, local_port: Tcp.decode_sockaddr_port(bound))

156.

    }

157.
158.

    /// Waits for an incoming connection via Darwin `kqueue(2)` and accepts a linear [[TcpStream]].

159.

    ///

160.

    /// @returns Accepted peer [[TcpStream]].

161.

    /// @throws NetError `kqueue_failed` or `accept_failed`.

162.

    pub fun accept_stream(self) throws(NetError) -> TcpStream {

163.

        let ready: bool = try Tcp.wait_readable_fd(self.fd)

164.

        if !ready { throw NetError.accept_failed }

165.

        var peer_addr: Span<u8> = StackBuf.alloc(16)

166.

        var peer_len: Span<u32> = StackBuf.alloc_u32(1)

167.

        peer_len[0] = 16

168.

        let sfd: i32 = accept(self.fd, mut peer_addr, mut peer_len)

169.

        if sfd < 0 { throw NetError.accept_failed }

170.

        TcpStream(fd: sfd, peer_port: Tcp.decode_sockaddr_port(peer_addr))

171.

    }

172.
173.

    /// Consumes this linear [[TcpListener]] and closes the listening descriptor.

174.

    pub fun release(move self) {

175.

        let _c: i32 = close(self.fd)

176.

    }

177.

}

178.
179.

/// Live POSIX BSD TCP & Darwin `kqueue(2)` transport constants and helpers in pure `al`.

180.

pub struct Tcp: SocketTransport {

181.

    /// Returns `false` because [[Tcp]] uses live host OS sockets.

182.

    pub fun is_fake() -> bool { false }

183.

    /// IPv4 address family constant (`AF_INET = 2`).

184.

    pub fun af_inet() -> i32 { 2 }

185.

    /// IPv6 address family constant (`AF_INET6 = 30` on Darwin).

186.

    pub fun af_inet6() -> i32 { 30 }

187.

    /// Reliable stream socket type (`SOCK_STREAM = 1`).

188.

    pub fun sock_stream() -> i32 { 1 }

189.

    /// Datagram socket type (`SOCK_DGRAM = 2`).

190.

    pub fun sock_dgram() -> i32 { 2 }

191.

    /// Socket-level option namespace (`SOL_SOCKET = 0xFFFF` on Darwin).

192.

    pub fun sol_socket() -> i32 { 0xFFFF }

193.

    /// Local address reuse option (`SO_REUSEADDR = 0x0004`).

194.

    pub fun so_reuseaddr() -> i32 { 0x0004 }

195.

    /// TCP protocol number (`IPPROTO_TCP = 6`).

196.

    pub fun ipproto_tcp() -> i32 { 6 }

197.

    /// Disable Nagle's algorithm (`TCP_NODELAY = 0x01`).

198.

    pub fun tcp_nodelay() -> i32 { 0x01 }

199.
200.

    /// Encodes a 16-byte Darwin `struct sockaddr_in` for `127.0.0.1:port` (big-endian port).

201.

    package fun encode_loopback_sockaddr(mut buf: Span<u8>, port: u16) {

202.

        for i in 0..16 { buf[i] = 0 }

203.

        buf[0] = 16

204.

        buf[1] = 2

205.

        buf[2] = ((port >> 8) & 0xFF) as u8

206.

        buf[3] = (port & 0xFF) as u8

207.

        buf[4] = 127

208.

        buf[7] = 1

209.

    }

210.
211.

    /// Decodes the host-order TCP port from a 16-byte Darwin `struct sockaddr_in`.

212.

    package fun decode_sockaddr_port(_ buf: Span<u8>) -> u16 {

213.

        (((buf[2] as u16) << 8) | (buf[3] as u16))

214.

    }

215.
216.

    /// Waits for `fd` to become readable via Darwin `kqueue(2)` + `kevent(2)` (1-second timeout).

217.

    pub fun wait_readable_fd(_ fd: i32) throws(NetError) -> bool {

218.

        let kq: i32 = kqueue()

219.

        if kq < 0 { throw NetError.kqueue_failed }

220.

        defer { let _c: i32 = close(kq) }

221.

        var change: Span<u8> = StackBuf.alloc(32)

222.

        var event: Span<u8> = StackBuf.alloc(32)

223.

        var ts: Span<u8> = StackBuf.alloc(16)

224.

        for i in 0..32 { change[i] = 0; event[i] = 0 }

225.

        for i in 0..16 { ts[i] = 0 }

226.

        let id: u64 = fd as u64

227.

        change[0] = (id & 0xFF) as u8

228.

        change[1] = ((id >> 8) & 0xFF) as u8

229.

        change[2] = ((id >> 16) & 0xFF) as u8

230.

        change[3] = ((id >> 24) & 0xFF) as u8

231.

        change[8] = 0xFF; change[9] = 0xFF

232.

        change[10] = 0x11

233.

        ts[0] = 1

234.

        let ready: i32 = kevent(kq, change, 1, mut event, 1, ts)

235.

        ready > 0

236.

    }

237.
238.

    /// Clamps a listen backlog to safe POSIX bounds `[1, 4096]`.

239.

    pub fun clamp_backlog(_ requested: i32) -> i32

240.

    spec {

241.

        ensures result >= 1 && result <= 4096

242.

    } {

243.

        requested < 1 ? 1 : (requested > 4096 ? 4096 : requested)

244.

    }

245.

}

246.
247.

/// Deterministic zero-port [[SocketTransport]] fake with typed [[NetError]] fault injection.

248.

pub struct FakeTransport: SocketTransport {

249.

    var connects: u32

250.

    var bytes_sent: usize

251.

    var fail_next_send: bool

252.
253.

    /// Returns `true` because [[FakeTransport]] operates purely in memory without opening sockets.

254.

    pub fun is_fake() -> bool { true }

255.
256.

    /// Clamps listen backlog to `[1, 4096]` satisfying the [[SocketTransport]] law.

257.

    pub fun clamp_backlog(_ requested: i32) -> i32

258.

    spec {

259.

        ensures result >= 1 && result <= 4096

260.

    } {

261.

        Tcp.clamp_backlog(requested)

262.

    }

263.
264.

    /// Creates a clean zero-counter [[FakeTransport]] double.

265.

    pub fun create() -> FakeTransport {

266.

        FakeTransport(connects: 0, bytes_sent: 0, fail_next_send: false)

267.

    }

268.
269.

    /// Increments and returns the recorded connection count.

270.

    pub fun record_connect(mut self) -> u32 {

271.

        self.connects += 1

272.

        self.connects

273.

    }

274.
275.

    /// Records `byte_len` transmitted bytes, or throws `NetError.send_failed` when `fail_next_send` is armed.

276.

    ///

277.

    /// @param byte_len Number of simulated bytes sent.

278.

    /// @throws NetError `send_failed` when `fail_next_send` is `true`.

279.

    pub fun record_send(mut self, byte_len: usize) throws(NetError) {

280.

        if self.fail_next_send {

281.

            self.fail_next_send = false

282.

            throw NetError.send_failed

283.

        }

284.

        self.bytes_sent += byte_len

285.

    }

286.

}

287.
288.

suite "SocketTransport Protocol (Linear TcpListener/TcpStream + throws(NetError))" {

289.

    test "Tcp.clamp_backlog enforces valid POSIX bounds" for req in [0, 1, 128, 4096, 99999] {

290.

        let clamped: i32 = Tcp.clamp_backlog(req)

291.

        clamped >= 1 && clamped <= 4096

292.

    }

293.
294.

    throws test "FakeTransport tracks connections, bytes sent, and throws deterministic NetError.send_failed" {

295.

        var tr: FakeTransport = FakeTransport.create()

296.

        let c1: u32 = tr.record_connect()

297.

        try tr.record_send(128)

298.

        tr.fail_next_send = true

299.

        let caught_send_err: bool = do {

300.

            try tr.record_send(64)

301.

            false

302.

        } catch err {

303.

            switch err {

304.

                case .send_failed { true }

305.

                default { false }

306.

            }

307.

        }

308.

        try tr.record_send(64)

309.

        FakeTransport.is_fake() && !Tcp.is_fake() && c1 == 1 && caught_send_err && tr.bytes_sent == 192

310.

    }

311.
312.

    serialized throws test "Linear TcpListener & TcpStream run full loopback kqueue/accept/send/recv via throws(NetError)" {

313.

        let pid: i32 = getpid()

314.

        let listener: TcpListener = try TcpListener.bind_loopback(port: 0, backlog: 128)

315.

        defer { listener.release() }

316.
317.

        let client: TcpStream = try TcpStream.connect_loopback(port: listener.port())

318.

        defer { client.release() }

319.
320.

        let server: TcpStream = try listener.accept_stream()

321.

        defer { server.release() }

322.
323.

        let sent: i64 = try client.send_str("al-tcp-ok!", len: 10)

324.

        let ready: bool = try server.wait_readable()

325.

        var rx: Span<u8> = StackBuf.alloc(32)

326.

        let nread: i64 = try server.recv_into(mut rx, len: 10)

327.
328.

        pid > 0 && listener.port() > 0 && sent == 10 && ready && nread == 10

329.

            && rx[0] == 97 && rx[1] == 108 && rx[9] == 33

330.

    }

331.

}

332.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
