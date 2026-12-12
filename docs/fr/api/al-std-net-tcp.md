# al.std.net.tcp · API · al

> API documentation for al.std.net.tcp (47 symbols) in net/tcp.al.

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

Sur cette page

1. [socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#socket)
2. [setsockopt](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#setsockopt)
3. [bind](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#bind)
4. [listen](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#listen)
5. [getsockname](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#getsockname)
6. [accept](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#accept)
7. [connect](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#connect)
8. [send](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#send)
9. [recv](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#recv)
10. [kqueue](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#kqueue)
11. [kevent](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#kevent)
12. [close](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#close)
13. [getpid](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#getpid)
14. [SocketTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#sockettransport)
15. [TcpSocket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpsocket)
16. [TcpSocket.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpsocket-raw_fd)
17. [TcpListener](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener)
18. [TcpListener.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-raw_fd)
19. [TcpListener.port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-port)
20. [Tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp)
21. [Tcp.is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-is_fake)
22. [Tcp.af_inet](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-af_inet)
23. [Tcp.af_inet6](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-af_inet6)
24. [Tcp.sock_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sock_stream)
25. [Tcp.sock_dgram](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sock_dgram)
26. [Tcp.sol_socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sol_socket)
27. [Tcp.so_reuseaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-so_reuseaddr)
28. [Tcp.ipproto_tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-ipproto_tcp)
29. [Tcp.tcp_nodelay](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-tcp_nodelay)
30. [Tcp.evfilt_read](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-evfilt_read)
31. [Tcp.evfilt_write](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-evfilt_write)
32. [Tcp.ev_add](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-ev_add)
33. [Tcp.ev_enable](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-ev_enable)
34. [Tcp.ev_oneshot](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-ev_oneshot)
35. [Tcp.open_socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-open_socket)
36. [Tcp.open_kqueue](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-open_kqueue)
37. [Tcp.close_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-close_fd)
38. [Tcp.encode_loopback_sockaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-encode_loopback_sockaddr)
39. [Tcp.decode_sockaddr_port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-decode_sockaddr_port)
40. [Tcp.wait_readable](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-wait_readable)
41. [Tcp.clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-clamp_backlog)
42. [FakeTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport)
43. [FakeTransport.is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-is_fake)
44. [FakeTransport.clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-clamp_backlog)
45. [FakeTransport.create](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-create)
46. [FakeTransport.record_connect](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-record_connect)
47. [FakeTransport.record_send](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-record_send)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.net.tcp

NET · safe · 47 SYMBOLS

## al.std.net.tcp

Source: [`net/tcp.al`](https://g-cqd.github.io/al/fr/api/source/net-tcp-al) · [View net/tcp.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al)

## socket {#socket}

`function` · **☑ FormalSAT VERIFIED**

```al
fun socket(domain: named(name: "i32", args: []), kind: named(name: "i32", args: []), proto: named(name: "i32", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:4`](/fr/api/source/net-tcp-al#L4) · [GitHub `L4`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L4)

Direct POSIX / Darwin `libSystem.B.dylib` native OS syscalls (zero Swift bridge, zero C wrapper!).

**Referenced by (1):**

- [`net/tcp.al:74`](/fr/api/source/net-tcp-al#L74) — `socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`

---

## setsockopt {#setsockopt}

`function` · **☑ FormalSAT VERIFIED**

```al
fun setsockopt(fd: named(name: "i32", args: []), level: named(name: "i32", args: []), opt: named(name: "i32", args: []), val: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u32", args: [])]), len: named(name: "u32", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:5`](/fr/api/source/net-tcp-al#L5) · [GitHub `L5`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L5)

**Referenced by (1):**

- [`net/tcp.al:203`](/fr/api/source/net-tcp-al#L203) — `let _ = setsockopt(lfd, Tcp.sol_socket(), Tcp.so_reuseaddr(), yes, 4)`

---

## bind {#bind}

`function` · **☑ FormalSAT VERIFIED**

```al
fun bind(fd: named(name: "i32", args: []), addr: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), len: named(name: "u32", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:6`](/fr/api/source/net-tcp-al#L6) · [GitHub `L6`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L6)

**Referenced by (1):**

- [`net/tcp.al:207`](/fr/api/source/net-tcp-al#L207) — `let b_rc: i32 = bind(lfd, addr, 16)`

---

## listen {#listen}

`function` · **☑ FormalSAT VERIFIED**

```al
fun listen(fd: named(name: "i32", args: []), backlog: named(name: "i32", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:7`](/fr/api/source/net-tcp-al#L7) · [GitHub `L7`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L7)

**Referenced by (1):**

- [`net/tcp.al:208`](/fr/api/source/net-tcp-al#L208) — `let l_rc: i32 = listen(lfd, Tcp.clamp_backlog(128))`

---

## getsockname {#getsockname}

`function` · **☑ FormalSAT VERIFIED**

```al
fun getsockname(fd: named(name: "i32", args: []), mut addr: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), mut len: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u32", args: [])])) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:8`](/fr/api/source/net-tcp-al#L8) · [GitHub `L8`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L8)

**Referenced by (1):**

- [`net/tcp.al:213`](/fr/api/source/net-tcp-al#L213) — `let _ = getsockname(lfd, mut bound, mut blen)`

---

## accept {#accept}

`function` · **☑ FormalSAT VERIFIED**

```al
fun accept(fd: named(name: "i32", args: []), mut addr: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), mut len: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u32", args: [])])) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:9`](/fr/api/source/net-tcp-al#L9) · [GitHub `L9`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L9)

**Referenced by (1):**

- [`net/tcp.al:225`](/fr/api/source/net-tcp-al#L225) — `let sfd: i32 = accept(lfd, mut peer_addr, mut peer_len)`

---

## connect {#connect}

`function` · **☑ FormalSAT VERIFIED**

```al
fun connect(fd: named(name: "i32", args: []), addr: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), len: named(name: "u32", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:10`](/fr/api/source/net-tcp-al#L10) · [GitHub `L10`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L10)

**Referenced by (1):**

- [`net/tcp.al:219`](/fr/api/source/net-tcp-al#L219) — `let conn_rc: i32 = connect(cfd, target, 16)`

---

## send {#send}

`function` · **☑ FormalSAT VERIFIED**

```al
fun send(fd: named(name: "i32", args: []), buf: named(name: "Str", args: []), len: named(name: "usize", args: []), flags: named(name: "i32", args: [])) -> named(name: "i64", args: [])
```

**Definition:** [`net/tcp.al:11`](/fr/api/source/net-tcp-al#L11) · [GitHub `L11`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L11)

**Referenced by (1):**

- [`net/tcp.al:227`](/fr/api/source/net-tcp-al#L227) — `let sent: i64 = send(cfd, "al-tcp-ok!", 10, 0)`

---

## recv {#recv}

`function` · **☑ FormalSAT VERIFIED**

```al
fun recv(fd: named(name: "i32", args: []), mut buf: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), len: named(name: "usize", args: []), flags: named(name: "i32", args: [])) -> named(name: "i64", args: [])
```

**Definition:** [`net/tcp.al:12`](/fr/api/source/net-tcp-al#L12) · [GitHub `L12`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L12)

**Referenced by (1):**

- [`net/tcp.al:230`](/fr/api/source/net-tcp-al#L230) — `let got: i64 = recv(sfd, mut rx, 32, 0)`

---

## kqueue {#kqueue}

`function` · **☑ FormalSAT VERIFIED**

```al
fun kqueue() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:13`](/fr/api/source/net-tcp-al#L13) · [GitHub `L13`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L13)

**Referenced by (2):**

- [`net/tcp.al:79`](/fr/api/source/net-tcp-al#L79) — `kqueue()`
- [`net/tcp.al:107`](/fr/api/source/net-tcp-al#L107) — `let kq: i32 = kqueue()`

---

## kevent {#kevent}

`function` · **☑ FormalSAT VERIFIED**

```al
fun kevent(kq: named(name: "i32", args: []), changelist: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), nchanges: named(name: "i32", args: []), mut eventlist: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), nevents: named(name: "i32", args: []), timeout: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])])) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:14`](/fr/api/source/net-tcp-al#L14) · [GitHub `L14`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L14)

**Referenced by (1):**

- [`net/tcp.al:128`](/fr/api/source/net-tcp-al#L128) — `let ready: i32 = kevent(kq, change, 1, mut event, 1, ts)`

---

## close {#close}

`function` · **☑ FormalSAT VERIFIED**

```al
fun close(fd: named(name: "i32", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:22`](/fr/api/source/net-tcp-al#L22) · [GitHub `L22`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L22)

**Referenced by (4):**

- [`io/file.al:7`](/fr/api/source/io-file-al#L7) — `native fun close(_ fd: i32) -> i32`
- [`io/file.al:82`](/fr/api/source/io-file-al#L82) — `let _c: i32 = close(self.fd)`
- [`net/tcp.al:84`](/fr/api/source/net-tcp-al#L84) — `close(fd)`
- [`net/tcp.al:129`](/fr/api/source/net-tcp-al#L129) — `let _ = close(kq)`

---

## getpid {#getpid}

`function` · **☑ FormalSAT VERIFIED**

```al
fun getpid() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:23`](/fr/api/source/net-tcp-al#L23) · [GitHub `L23`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L23)

**Referenced by (1):**

- [`net/tcp.al:199`](/fr/api/source/net-tcp-al#L199) — `let pid: i32 = getpid()`

---

## SocketTransport {#sockettransport}

`protocol`

```al
protocol SocketTransport
```

**Definition:** [`net/tcp.al:28`](/fr/api/source/net-tcp-al#L28) · [GitHub `L28`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L28)

Protocol seam separating real OS sockets ([`Tcp`](#tcp)) from deterministic in-memory fault-injectable network test doubles ([`FakeTransport`](#faketransport)). `FormalSAT` enforces the backlog safety law (`1 <= result <= 4096`) on every conforming transport!

**Referenced by (2):**

- [`net/tcp.al:55`](/fr/api/source/net-tcp-al#L55) — `pub struct Tcp: SocketTransport {`
- [`net/tcp.al:143`](/fr/api/source/net-tcp-al#L143) — `pub struct FakeTransport: SocketTransport {`

---

## TcpSocket {#tcpsocket}

`linear struct`

```al
public linear struct TcpSocket
```

**Definition:** [`net/tcp.al:37`](/fr/api/source/net-tcp-al#L37) · [GitHub `L37`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L37)

Linear POSIX TCP connection handle — must be explicitly closed or moved.

---

### TcpSocket.raw_fd {#tcpsocket-raw_fd}

`method` · **☑ FormalSAT VERIFIED**

```al
fun TcpSocket.raw_fd(self) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:42`](/fr/api/source/net-tcp-al#L42) · [GitHub `L42`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L42)

---

## TcpListener {#tcplistener}

`linear struct`

```al
public linear struct TcpListener
```

**Definition:** [`net/tcp.al:46`](/fr/api/source/net-tcp-al#L46) · [GitHub `L46`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L46)

Linear POSIX TCP listening socket bound to a local IPv4 address and port.

---

### TcpListener.raw_fd {#tcplistener-raw_fd}

`method` · **☑ FormalSAT VERIFIED**

```al
fun TcpListener.raw_fd(self) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:42`](/fr/api/source/net-tcp-al#L42) · [GitHub `L42`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L42)

---

### TcpListener.port {#tcplistener-port}

`method` · **☑ FormalSAT VERIFIED**

```al
fun TcpListener.port(self) -> named(name: "u16", args: [])
```

**Definition:** [`net/tcp.al:51`](/fr/api/source/net-tcp-al#L51) · [GitHub `L51`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L51)

---

## Tcp {#tcp}

`struct`

```al
public struct Tcp: named(name: "SocketTransport", args: [])
```

**Definition:** [`net/tcp.al:37`](/fr/api/source/net-tcp-al#L37) · [GitHub `L37`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L37)

Linear POSIX TCP connection handle — must be explicitly closed or moved.

**Referenced by (17):**

- [`net/tcp.al:55`](/fr/api/source/net-tcp-al#L55) — `pub struct Tcp: SocketTransport {`
- [`net/tcp.al:74`](/fr/api/source/net-tcp-al#L74) — `socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`
- [`net/tcp.al:154`](/fr/api/source/net-tcp-al#L154) — `Tcp.clamp_backlog(requested)`
- [`net/tcp.al:178`](/fr/api/source/net-tcp-al#L178) — `let clamped: i32 = Tcp.clamp_backlog(req)`
- [`net/tcp.al:190`](/fr/api/source/net-tcp-al#L190) — `&& !Tcp.is_fake()`
- [`net/tcp.al:200`](/fr/api/source/net-tcp-al#L200) — `let lfd: i32 = Tcp.open_socket()`
- [`net/tcp.al:203`](/fr/api/source/net-tcp-al#L203) — `let _ = setsockopt(lfd, Tcp.sol_socket(), Tcp.so_reuseaddr(), yes, 4)`
- [`net/tcp.al:206`](/fr/api/source/net-tcp-al#L206) — `Tcp.encode_loopback_sockaddr(mut addr, port: 0)`
- [`net/tcp.al:208`](/fr/api/source/net-tcp-al#L208) — `let l_rc: i32 = listen(lfd, Tcp.clamp_backlog(128))`
- [`net/tcp.al:214`](/fr/api/source/net-tcp-al#L214) — `let port: u16 = Tcp.decode_sockaddr_port(bound)`
- [`net/tcp.al:216`](/fr/api/source/net-tcp-al#L216) — `let cfd: i32 = Tcp.open_socket()`
- [`net/tcp.al:218`](/fr/api/source/net-tcp-al#L218) — `Tcp.encode_loopback_sockaddr(mut target, port: port)`
- [`net/tcp.al:221`](/fr/api/source/net-tcp-al#L221) — `let listen_ready: bool = Tcp.wait_readable(lfd)`
- [`net/tcp.al:228`](/fr/api/source/net-tcp-al#L228) — `let data_ready: bool = Tcp.wait_readable(sfd)`
- [`net/tcp.al:232`](/fr/api/source/net-tcp-al#L232) — `let _ = Tcp.close_fd(sfd)`

---

### Tcp.is_fake {#tcp-is_fake}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.is_fake() -> named(name: "bool", args: [])
```

**Definition:** [`net/tcp.al:29`](/fr/api/source/net-tcp-al#L29) · [GitHub `L29`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L29)

**Referenced by (1):**

- [`net/tcp.al:190`](/fr/api/source/net-tcp-al#L190) — `&& !Tcp.is_fake()`

---

### Tcp.af_inet {#tcp-af_inet}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.af_inet() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:57`](/fr/api/source/net-tcp-al#L57) · [GitHub `L57`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L57)

**Referenced by (1):**

- [`net/tcp.al:74`](/fr/api/source/net-tcp-al#L74) — `socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`

---

### Tcp.af_inet6 {#tcp-af_inet6}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.af_inet6() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:58`](/fr/api/source/net-tcp-al#L58) · [GitHub `L58`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L58)

---

### Tcp.sock_stream {#tcp-sock_stream}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.sock_stream() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:59`](/fr/api/source/net-tcp-al#L59) · [GitHub `L59`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L59)

**Referenced by (1):**

- [`net/tcp.al:74`](/fr/api/source/net-tcp-al#L74) — `socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`

---

### Tcp.sock_dgram {#tcp-sock_dgram}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.sock_dgram() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:60`](/fr/api/source/net-tcp-al#L60) · [GitHub `L60`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L60)

---

### Tcp.sol_socket {#tcp-sol_socket}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.sol_socket() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:61`](/fr/api/source/net-tcp-al#L61) · [GitHub `L61`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L61)

**Referenced by (1):**

- [`net/tcp.al:203`](/fr/api/source/net-tcp-al#L203) — `let _ = setsockopt(lfd, Tcp.sol_socket(), Tcp.so_reuseaddr(), yes, 4)`

---

### Tcp.so_reuseaddr {#tcp-so_reuseaddr}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.so_reuseaddr() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:62`](/fr/api/source/net-tcp-al#L62) · [GitHub `L62`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L62)

**Referenced by (1):**

- [`net/tcp.al:203`](/fr/api/source/net-tcp-al#L203) — `let _ = setsockopt(lfd, Tcp.sol_socket(), Tcp.so_reuseaddr(), yes, 4)`

---

### Tcp.ipproto_tcp {#tcp-ipproto_tcp}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.ipproto_tcp() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:63`](/fr/api/source/net-tcp-al#L63) · [GitHub `L63`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L63)

**Referenced by (1):**

- [`net/tcp.al:74`](/fr/api/source/net-tcp-al#L74) — `socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`

---

### Tcp.tcp_nodelay {#tcp-tcp_nodelay}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.tcp_nodelay() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:64`](/fr/api/source/net-tcp-al#L64) · [GitHub `L64`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L64)

---

### Tcp.evfilt_read {#tcp-evfilt_read}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.evfilt_read() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:66`](/fr/api/source/net-tcp-al#L66) · [GitHub `L66`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L66)

---

### Tcp.evfilt_write {#tcp-evfilt_write}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.evfilt_write() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:67`](/fr/api/source/net-tcp-al#L67) · [GitHub `L67`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L67)

---

### Tcp.ev_add {#tcp-ev_add}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.ev_add() -> named(name: "u16", args: [])
```

**Definition:** [`net/tcp.al:68`](/fr/api/source/net-tcp-al#L68) · [GitHub `L68`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L68)

---

### Tcp.ev_enable {#tcp-ev_enable}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.ev_enable() -> named(name: "u16", args: [])
```

**Definition:** [`net/tcp.al:69`](/fr/api/source/net-tcp-al#L69) · [GitHub `L69`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L69)

---

### Tcp.ev_oneshot {#tcp-ev_oneshot}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.ev_oneshot() -> named(name: "u16", args: [])
```

**Definition:** [`net/tcp.al:70`](/fr/api/source/net-tcp-al#L70) · [GitHub `L70`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L70)

---

### Tcp.open_socket {#tcp-open_socket}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.open_socket() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:73`](/fr/api/source/net-tcp-al#L73) · [GitHub `L73`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L73)

Opens a raw POSIX IPv4 TCP socket directly via OS `socket(2)` syscall.

**Referenced by (2):**

- [`net/tcp.al:200`](/fr/api/source/net-tcp-al#L200) — `let lfd: i32 = Tcp.open_socket()`
- [`net/tcp.al:216`](/fr/api/source/net-tcp-al#L216) — `let cfd: i32 = Tcp.open_socket()`

---

### Tcp.open_kqueue {#tcp-open_kqueue}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.open_kqueue() -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:78`](/fr/api/source/net-tcp-al#L78) · [GitHub `L78`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L78)

Opens a Darwin `kqueue(2)` event multiplexer descriptor directly from `al`.

---

### Tcp.close_fd {#tcp-close_fd}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.close_fd(fd: named(name: "i32", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:83`](/fr/api/source/net-tcp-al#L83) · [GitHub `L83`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L83)

Closes a POSIX descriptor directly via OS `close(2)` syscall.

**Referenced by (3):**

- [`net/tcp.al:232`](/fr/api/source/net-tcp-al#L232) — `let _ = Tcp.close_fd(sfd)`
- [`net/tcp.al:233`](/fr/api/source/net-tcp-al#L233) — `let _ = Tcp.close_fd(cfd)`
- [`net/tcp.al:234`](/fr/api/source/net-tcp-al#L234) — `let _ = Tcp.close_fd(lfd)`

---

### Tcp.encode_loopback_sockaddr {#tcp-encode_loopback_sockaddr}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.encode_loopback_sockaddr(mut buf: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), port: named(name: "u16", args: []))
```

**Definition:** [`net/tcp.al:88`](/fr/api/source/net-tcp-al#L88) · [GitHub `L88`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L88)

Encodes a 16-byte Darwin `struct sockaddr_in` for `127.0.0.1:port` (big-endian port).

**Referenced by (2):**

- [`net/tcp.al:206`](/fr/api/source/net-tcp-al#L206) — `Tcp.encode_loopback_sockaddr(mut addr, port: 0)`
- [`net/tcp.al:218`](/fr/api/source/net-tcp-al#L218) — `Tcp.encode_loopback_sockaddr(mut target, port: port)`

---

### Tcp.decode_sockaddr_port {#tcp-decode_sockaddr_port}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Tcp.decode_sockaddr_port(buf: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])])) -> named(name: "u16", args: [])
```

**Definition:** [`net/tcp.al:101`](/fr/api/source/net-tcp-al#L101) · [GitHub `L101`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L101)

Decodes the host-order TCP port from a 16-byte Darwin `struct sockaddr_in`.

**Referenced by (1):**

- [`net/tcp.al:214`](/fr/api/source/net-tcp-al#L214) — `let port: u16 = Tcp.decode_sockaddr_port(bound)`

---

### Tcp.wait_readable {#tcp-wait_readable}

`method` · **☑ FormalSAT PROVEN (3)**

```al
fun Tcp.wait_readable(fd: named(name: "i32", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`net/tcp.al:106`](/fr/api/source/net-tcp-al#L106) · [GitHub `L106`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L106)

Waits for `fd` to become readable via Darwin `kqueue(2)` + `kevent(2)` (1-second timeout).

**Referenced by (2):**

- [`net/tcp.al:221`](/fr/api/source/net-tcp-al#L221) — `let listen_ready: bool = Tcp.wait_readable(lfd)`
- [`net/tcp.al:228`](/fr/api/source/net-tcp-al#L228) — `let data_ready: bool = Tcp.wait_readable(sfd)`

---

### Tcp.clamp_backlog {#tcp-clamp_backlog}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun Tcp.clamp_backlog(requested: named(name: "i32", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:30`](/fr/api/source/net-tcp-al#L30) · [GitHub `L30`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L30)

**Referenced by (3):**

- [`net/tcp.al:154`](/fr/api/source/net-tcp-al#L154) — `Tcp.clamp_backlog(requested)`
- [`net/tcp.al:178`](/fr/api/source/net-tcp-al#L178) — `let clamped: i32 = Tcp.clamp_backlog(req)`
- [`net/tcp.al:208`](/fr/api/source/net-tcp-al#L208) — `let l_rc: i32 = listen(lfd, Tcp.clamp_backlog(128))`

---

## FakeTransport {#faketransport}

`struct`

```al
public struct FakeTransport: named(name: "SocketTransport", args: [])
```

**Definition:** [`net/tcp.al:143`](/fr/api/source/net-tcp-al#L143) · [GitHub `L143`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L143)

Deterministic zero-port [`SocketTransport`](#sockettransport) fake with connection tracking and fault injection.

**Referenced by (4):**

- [`net/tcp.al:157`](/fr/api/source/net-tcp-al#L157) — `pub fun create() -> FakeTransport {`
- [`net/tcp.al:158`](/fr/api/source/net-tcp-al#L158) — `FakeTransport(connects: 0, bytes_sent: 0, fail_next_send: false)`
- [`net/tcp.al:183`](/fr/api/source/net-tcp-al#L183) — `var tr: FakeTransport = FakeTransport.create()`
- [`net/tcp.al:189`](/fr/api/source/net-tcp-al#L189) — `FakeTransport.is_fake()`

---

### FakeTransport.is_fake {#faketransport-is_fake}

`method` · **☑ FormalSAT VERIFIED**

```al
fun FakeTransport.is_fake() -> named(name: "bool", args: [])
```

**Definition:** [`net/tcp.al:29`](/fr/api/source/net-tcp-al#L29) · [GitHub `L29`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L29)

**Referenced by (1):**

- [`net/tcp.al:189`](/fr/api/source/net-tcp-al#L189) — `FakeTransport.is_fake()`

---

### FakeTransport.clamp_backlog {#faketransport-clamp_backlog}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun FakeTransport.clamp_backlog(requested: named(name: "i32", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`net/tcp.al:30`](/fr/api/source/net-tcp-al#L30) · [GitHub `L30`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L30)

---

### FakeTransport.create {#faketransport-create}

`method` · **☑ FormalSAT VERIFIED**

```al
fun FakeTransport.create() -> named(name: "FakeTransport", args: [])
```

**Definition:** [`net/tcp.al:157`](/fr/api/source/net-tcp-al#L157) · [GitHub `L157`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L157)

**Referenced by (1):**

- [`net/tcp.al:183`](/fr/api/source/net-tcp-al#L183) — `var tr: FakeTransport = FakeTransport.create()`

---

### FakeTransport.record_connect {#faketransport-record_connect}

`method` · **☑ FormalSAT VERIFIED**

```al
fun FakeTransport.record_connect(mut self) -> named(name: "u32", args: [])
```

**Definition:** [`net/tcp.al:161`](/fr/api/source/net-tcp-al#L161) · [GitHub `L161`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L161)

---

### FakeTransport.record_send {#faketransport-record_send}

`method` · **☑ FormalSAT VERIFIED**

```al
fun FakeTransport.record_send(mut self, byte_len: named(name: "usize", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`net/tcp.al:166`](/fr/api/source/net-tcp-al#L166) · [GitHub `L166`](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L166)

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#socket)
2. [setsockopt](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#setsockopt)
3. [bind](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#bind)
4. [listen](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#listen)
5. [getsockname](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#getsockname)
6. [accept](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#accept)
7. [connect](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#connect)
8. [send](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#send)
9. [recv](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#recv)
10. [kqueue](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#kqueue)
11. [kevent](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#kevent)
12. [close](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#close)
13. [getpid](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#getpid)
14. [SocketTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#sockettransport)
15. [TcpSocket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpsocket)
16. [TcpSocket.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpsocket-raw_fd)
17. [TcpListener](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener)
18. [TcpListener.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-raw_fd)
19. [TcpListener.port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-port)
20. [Tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp)
21. [Tcp.is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-is_fake)
22. [Tcp.af_inet](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-af_inet)
23. [Tcp.af_inet6](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-af_inet6)
24. [Tcp.sock_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sock_stream)
25. [Tcp.sock_dgram](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sock_dgram)
26. [Tcp.sol_socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sol_socket)
27. [Tcp.so_reuseaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-so_reuseaddr)
28. [Tcp.ipproto_tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-ipproto_tcp)
29. [Tcp.tcp_nodelay](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-tcp_nodelay)
30. [Tcp.evfilt_read](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-evfilt_read)
31. [Tcp.evfilt_write](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-evfilt_write)
32. [Tcp.ev_add](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-ev_add)
33. [Tcp.ev_enable](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-ev_enable)
34. [Tcp.ev_oneshot](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-ev_oneshot)
35. [Tcp.open_socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-open_socket)
36. [Tcp.open_kqueue](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-open_kqueue)
37. [Tcp.close_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-close_fd)
38. [Tcp.encode_loopback_sockaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-encode_loopback_sockaddr)
39. [Tcp.decode_sockaddr_port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-decode_sockaddr_port)
40. [Tcp.wait_readable](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-wait_readable)
41. [Tcp.clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-clamp_backlog)
42. [FakeTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport)
43. [FakeTransport.is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-is_fake)
44. [FakeTransport.clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-clamp_backlog)
45. [FakeTransport.create](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-create)
46. [FakeTransport.record_connect](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-record_connect)
47. [FakeTransport.record_send](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-record_send)
