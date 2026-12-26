/// Verification suite for Wave 46 (`t816` Phase 1):
/// Consolidated CLI (`al fix`, `al inspect`, `al ffi`, grouped `al --help`),
/// CI-synced `< 1,500`-token `al guide agent`, `--cmake=thinlto|static|shared`, and `al new --ffi|--wasm|--swift`.
mod compiler.tests.t_cli_consolidated_and_agent

use compiler.driver.al_cli_aux
use compiler.driver.al_introspect
use compiler.emit.bindgen_emit

fun hasBytes(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > hayLen || hayLen > hay.count { return false }
    let lim: usize = hayLen -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count {
            if hay[i +% j] != needle[j] {
                ok = false
                break
            }
        }
        if ok { return true }
    }
    false
}

suite "Wave 46: Consolidated CLI, Agent Guide (<1500 tokens), ThinLTO CMake & FFI/WASM/Swift Starters (t816)" {
    test "al guide agent renders dense <1500-token cheat sheet covering grammar, buffers, proven, FFI, targets, packed, and CLI" {
        var buf = Span<u8>(stack: 4096)
        let n: usize = DriverIntrospect.renderAgentGuide(&buf)
        // Strict token budget guard: < 4500 bytes (~< 1,100 tokens, well under 1,500 tokens!)
        expect(n > 1000 && n < 4500)
        expect(hasBytes(buf, hayLen: n, b"Span<u8>(stack:"))
        expect(hasBytes(buf, hayLen: n, b"proven mod"))
        expect(hasBytes(buf, hayLen: n, b"@export(\"C\")"))
        expect(hasBytes(buf, hayLen: n, b"extern \"C\" fun"))
        expect(hasBytes(buf, hayLen: n, b"@target("))
        expect(hasBytes(buf, hayLen: n, b"@packed(be|le)"))
        expect(hasBytes(buf, hayLen: n, b"al ffi bindgen --c-header|--cmake=thinlto"))
        expect(hasBytes(buf, hayLen: n, b"--message-format=json|sarif"))
    }

    test "BindgenEmit.emitCMakeMode supports shared (0), static (1), and thinlto (2)" {
        let src: Span<u8> = b"proven mod math_ffi\n@export(\"C\")\npub fun al_add(_ a: i32, _ b: i32) -> i32 { a +% b }\n"
        var out = Span<u8>(stack: 4096)
        var pos = Span<usize>(stack: 1)

        pos[0] = 0
        let nThin: u32 = BindgenEmit.emitCMakeMode(src, mode: 2, &out, &pos)
        expect(nThin == 1 && hasBytes(out, hayLen: pos[0], b"-flto=thin") && hasBytes(out, hayLen: pos[0], b"--emit-bc"))

        pos[0] = 0
        let nStat: u32 = BindgenEmit.emitCMakeMode(src, mode: 1, &out, &pos)
        expect(nStat == 1 && hasBytes(out, hayLen: pos[0], b"STATIC IMPORTED GLOBAL") && hasBytes(out, hayLen: pos[0], b"CMAKE_AR"))

        pos[0] = 0
        let nSh: u32 = BindgenEmit.emitCMakeMode(src, mode: 0, &out, &pos)
        expect(nSh == 1 && hasBytes(out, hayLen: pos[0], b"SHARED IMPORTED GLOBAL"))
    }

    test "DriverCliAux flag parsing and grouped CLI helpers preserve existing CLI flags" {
        expect(DriverCliAux.isOptLevelFlag("-O2") && DriverCliAux.isFeatureFlag("--emit-bc"))
        expect(DriverCliAux.parseMode("check") == 2 && DriverCliAux.parseMode("verify") == 3 && DriverCliAux.parseMode("lint") == 10)
    }
}
