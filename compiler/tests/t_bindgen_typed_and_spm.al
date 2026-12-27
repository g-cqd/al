/// Regression Suite for Wave 45 `t826`: Typed `BindgenEmit` (`struct`/`enum`/`@packed`/`@repr(C)`),
/// `--cmake=thinlto|static|shared`, deduplicated `AlSecretBytes` + `~Copyable` `linear struct` Swift 6 wrappers,
/// and `al bundle --xcframework --spm` (`Package.swift`).
mod compiler.tests.t_bindgen_typed_and_spm

use compiler.driver.al_bundle
use compiler.emit.bindgen_emit
use compiler.emit.bindgen_lex

suite "t_bindgen_typed_and_spm — Typed C11/CMake ThinLTO/Swift 6 ~Copyable/SPM Bindgen" {
    test "BindgenEmit emits concrete C11 typedef struct, _Static_assert, raw-value enum, and typed fn signatures" {
        let src: Span<u8> = b"proven mod net.proto\n\npub enum Status: u8 {\n    case ok = 0\n    case busy = 1\n    case err = 5\n}\n\n@repr(C)\npub struct Vec3 {\n    pub let x: f32\n    pub let y: f32\n    pub let z: f32\n}\n\n@packed\npub struct PacketHdr {\n    pub let tag: u8\n    pub let len: u16\n    pub let status: Status\n    pub let crc: u32\n}\n\n@export(\"al_check_hdr\")\npub fun checkHdr(_ hdr: PacketHdr, _ out: inout Vec3) -> Status { Status.ok }\n"
        var hdr = Span<u8>(stack: 8192)
        var pos = Span<usize>(stack: 1)
        let nFns: u32 = BindgenEmit.emitCHeader(src, &hdr, &pos)
        expect(nFns == 1)
        // Raw-value enum emitted as C11 typedef + enum constants
        expect(BindgenLex.containsBytes(hdr, len: pos[0], b"typedef uint8_t Status;"))
        expect(BindgenLex.containsBytes(hdr, len: pos[0], b"Status_ok = 0"))
        expect(BindgenLex.containsBytes(hdr, len: pos[0], b"Status_busy = 1"))
        expect(BindgenLex.containsBytes(hdr, len: pos[0], b"Status_err = 5"))
        // @repr(C) struct with exact sizeof == 12 _Static_assert
        expect(BindgenLex.containsBytes(hdr, len: pos[0], b"typedef struct Vec3 {"))
        expect(BindgenLex.containsBytes(hdr, len: pos[0], b"float x;"))
        expect(BindgenLex.containsBytes(hdr, len: pos[0], b"_Static_assert(sizeof(Vec3) == 12"))
        // @packed struct with __attribute__((packed)) and exact packed sizeof == 8 (1+2+1+4)
        expect(BindgenLex.containsBytes(hdr, len: pos[0], b"typedef struct __attribute__((packed)) PacketHdr {"))
        expect(BindgenLex.containsBytes(hdr, len: pos[0], b"Status status;"))
        expect(BindgenLex.containsBytes(hdr, len: pos[0], b"_Static_assert(sizeof(PacketHdr) == 8"))
        // Function prototype uses concrete Status / PacketHdr / Vec3 * — NOT void *!
        expect(BindgenLex.containsBytes(hdr, len: pos[0], b"Status al_check_hdr(PacketHdr hdr, Vec3 * out);"))
        expect(!BindgenLex.containsBytes(hdr, len: pos[0], b"void * al_check_hdr"))
    }

    test "BindgenEmit emits --cmake=thinlto (--emit-bc + -flto=thin), --cmake=static, and --cmake=shared" {
        let src: Span<u8> = b"proven mod generals.pathfind\n@export(\"al_path_step\")\npub fun pathStep(_ x: u32) -> u32 { x }\n"
        var thin = Span<u8>(stack: 4096)
        var tPos = Span<usize>(stack: 1)
        expect(BindgenEmit.emitCMakeMode(src, mode: BindgenLex.parseCMakeMode(b"--cmake=thinlto"), &thin, &tPos) == 1)
        expect(BindgenLex.containsBytes(thin, len: tPos[0], b"--emit-bc"))
        expect(BindgenLex.containsBytes(thin, len: tPos[0], b"-flto=thin"))
        expect(BindgenLex.containsBytes(thin, len: tPos[0], b"INTERFACE IMPORTED GLOBAL"))

        var stat = Span<u8>(stack: 4096)
        var sPos = Span<usize>(stack: 1)
        expect(BindgenEmit.emitCMakeMode(src, mode: BindgenLex.parseCMakeMode(b"--cmake=static"), &stat, &sPos) == 1)
        expect(BindgenLex.containsBytes(stat, len: sPos[0], b"STATIC IMPORTED GLOBAL"))
        expect(BindgenLex.containsBytes(stat, len: sPos[0], b"build --emit=obj"))

        var sh = Span<u8>(stack: 4096)
        var hPos = Span<usize>(stack: 1)
        expect(BindgenEmit.emitCMakeMode(src, mode: BindgenLex.parseCMakeMode(b"--cmake=shared"), &sh, &hPos) == 1)
        expect(BindgenLex.containsBytes(sh, len: hPos[0], b"SHARED IMPORTED GLOBAL"))
    }

    test "BindgenEmit Swift 6 bridge deduplicates AlSecretBytes and emits ~Copyable for linear struct" {
        let src: Span<u8> = b"proven mod vpn.session\n\npub linear struct TunnelHandle {\n    pub let fd: u64\n}\n\n@export(\"al_tunnel_send\")\npub fun tunnelSend(_ buf: Span<u8>) -> usize { 0 }\n"
        var rt = Span<u8>(stack: 4096)
        var rPos = Span<usize>(stack: 1)
        BindgenEmit.emitSwiftRuntime(&rt, &rPos)
        expect(BindgenLex.containsBytes(rt, len: rPos[0], b"public final class AlSecretBytes: @unchecked Sendable"))
        expect(BindgenLex.containsBytes(rt, len: rPos[0], b"memset_s"))

        var swNoRt = Span<u8>(stack: 4096)
        var nPos = Span<usize>(stack: 1)
        expect(BindgenEmit.emitSwiftBridgeWithOptions(src, includeRuntime: false, &swNoRt, &nPos) == 1)
        expect(!BindgenLex.containsBytes(swNoRt, len: nPos[0], b"public final class AlSecretBytes"))
        expect(BindgenLex.containsBytes(swNoRt, len: nPos[0], b"AlRuntime.swift"))
        expect(BindgenLex.containsBytes(swNoRt, len: nPos[0], b"public struct TunnelHandle: ~Copyable"))

        var swFull = Span<u8>(stack: 8192)
        var fPos = Span<usize>(stack: 1)
        expect(BindgenEmit.emitSwiftBridge(src, &swFull, &fPos) == 1)
        expect(BindgenLex.containsBytes(swFull, len: fPos[0], b"#if !AL_SHARED_RUNTIME"))
        expect(BindgenLex.containsBytes(swFull, len: fPos[0], b"public struct TunnelHandle: ~Copyable"))
    }

    test "DriverBundle.emitSpmManifest emits valid Swift 6 Package.swift for XCFramework + Swift wrapper" {
        var pkg = Span<u8>(stack: 2048)
        var pPos = Span<usize>(stack: 1)
        DriverBundle.emitSpmManifest("vpn-core", &pkg, &pPos)
        expect(BindgenLex.containsBytes(pkg, len: pPos[0], b"// swift-tools-version: 6.0"))
        expect(BindgenLex.containsBytes(pkg, len: pPos[0], b".binaryTarget(name: \"vpn_core\", path: \"vpn-core.xcframework\")"))
        expect(BindgenLex.containsBytes(pkg, len: pPos[0], b".target(name: \"vpn_coreSwift\", dependencies: [\"vpn_core\"], path: \"Sources/vpn_coreSwift\")"))
    }
}
