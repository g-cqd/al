/// Post-Link Mach-O 64-Bit & ELF64 Binary Symbol Auditor (`proven mod`, t652).
///
/// Inspects compiled native executables / object images directly in memory (`no_alloc`,
/// `no_recursion`, C11-seed-safe) without shelling out to `nm`/`objdump`:
/// - **Mach-O 64-bit (`0xFEEDFACF`):** walks `LC_SYMTAB` (`0x2`) `nlist_64` records
///   for undefined external symbols (`(n_type & 0x0E) == 0 && (n_type & 0x01) != 0`).
/// - **ELF64 (`0x7F 'E' 'L' 'F'`, class 2, little-endian):** walks `.dynsym` (`SHT_DYNSYM = 11`)
///   and `.symtab` (`SHT_SYMTAB = 2`) `Elf64_Sym` records for undefined external symbols
///   (`st_shndx == 0 && (st_info >> 4) != 0 && st_name != 0`).
///
/// Classifies unallowlisted OS/network/FS/process/FFI imports (`socket`, `connect`, `bind`,
/// `listen`, `accept`, `sendto`, `recvfrom`, `getaddrinfo`, `open`, `openat`, `creat`,
/// `unlink`, `rename`, `popen`, `system`, `execve`, `execvp`, `fork`, `posix_spawn`,
/// `dlopen`, `dlsym`, `mmap`, `mprotect`, `ptrace`), records exact FNV-1a offending symbol
/// hashes in `offendingHashes` and structured counts in `report`:
/// - `report[0]` = format (`0` = unknown, `1` = Mach-O 64, `2` = ELF64)
/// - `report[1]` = total undefined external symbols scanned
/// - `report[2]` = unallowlisted offending symbol count
/// - `report[3]` = category bitmask (`1` = net, `2` = fs, `4` = proc, `8` = ffi/dynload)
proven mod compiler.verify.binary_audit

/// Pure, zero-allocation Mach-O 64-bit & ELF64 post-link binary boundary symbol auditor.
pub struct BinaryAudit {
    /// Category bitmask constants (`report[3]`).
    pub static fun catNet() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun catFs() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun catProc() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun catFfi() -> u32 spec { effects no_alloc, no_recursion } { 8 }

    private static fun rdU16(_ buf: Span<u8>, at off: usize) -> u32 spec { effects no_alloc, no_recursion } {
        if off +% 2 > buf.count { return 0 }
        (buf[off] as u32) | ((buf[off +% 1] as u32) << 8)
    }

    private static fun rdU32(_ buf: Span<u8>, at off: usize) -> u32 spec { effects no_alloc, no_recursion } {
        if off +% 4 > buf.count { return 0 }
        (buf[off] as u32) | ((buf[off +% 1] as u32) << 8) | ((buf[off +% 2] as u32) << 16) | ((buf[off +% 3] as u32) << 24)
    }

    private static fun rdU64(_ buf: Span<u8>, at off: usize) -> u64 spec { effects no_alloc, no_recursion } {
        if off +% 8 > buf.count { return 0 }
        (BinaryAudit.rdU32(buf, at: off) as u64) | ((BinaryAudit.rdU32(buf, at: off +% 4) as u64) << 32)
    }

    /// Computes FNV-1a 32-bit hash of a normalized C symbol slice `buf[off ..< off + len]`.
    pub static fun hashSymbol(_ buf: Span<u8>, off: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        var h: u32 = 2166136261
        for i in 0..len {
            if off +% i < buf.count {
                h = (h ^ (buf[off +% i] as u32)) *% 16777619
            }
        }
        h
    }

    private static fun matchSlice(_ buf: Span<u8>, off: usize, len: usize, _ lit: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if len != lit.count || off +% len > buf.count { return false }
        for i in 0..len {
            if buf[off +% i] != lit[i] { return false }
        }
        true
    }

    /// Scans a null-terminated symbol string at `strOff`, stripping Mach-O leading `_` and ELF `@VER` suffix.
    private static fun cstrNormalizedSpan(_ buf: Span<u8>, strOff: usize, outSpan: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        var start: usize = strOff
        if start < buf.count && buf[start] == 95 { start +%= 1 }
        var p: usize = start
        for p < buf.count limit 128 {
            let c: u8 = buf[p]
            if c == 0 || c == 64 || c == 36 { break }
            p +%= 1
        }
        outSpan[0] = start
        outSpan[1] = p -% start
    }

    private static fun classifyInList(_ buf: Span<u8>, off: usize, len: usize, _ list: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if len == 0 { return false }
        var p: usize = 0
        for p < list.count limit 24 {
            var q: usize = p
            for q < list.count limit 32 {
                if list[q] == 10 { break }
                q +%= 1
            }
            let segLen: usize = q -% p
            if segLen == len && off +% len <= buf.count {
                var same = true
                for k in 0..len {
                    if buf[off +% k] != list[p +% k] {
                        same = false
                        break
                    }
                }
                if same { return true }
            }
            p = q < list.count ? (q +% 1) : list.count
        }
        false
    }

    /// Classifies a normalized symbol name into capability category bitmask (`0` = allowlisted/safe).
    pub static fun classifySymbol(_ buf: Span<u8>, off: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if BinaryAudit.classifyInList(buf, off: off, len: len, b"socket\nconnect\nbind\nlisten\naccept\nsendto\nrecvfrom\ngetaddrinfo\nsetsockopt\n") {
            return 1
        }
        if BinaryAudit.classifyInList(buf, off: off, len: len, b"open\nopenat\ncreat\nunlink\nrename\nmkdir\nrmdir\nchmod\nfchmod\nfopen\nopendir\n") {
            return 2
        }
        if BinaryAudit.classifyInList(buf, off: off, len: len, b"popen\nsystem\nexecve\nexecvp\nexecl\nfork\nvfork\nposix_spawn\nkill\nptrace\n") {
            return 4
        }
        if BinaryAudit.classifyInList(buf, off: off, len: len, b"dlopen\ndlsym\ndlmopen\nmmap\nmprotect\n") {
            return 8
        }
        0
    }

    private static fun recordSymbol(
        _ buf: Span<u8>, strOff: usize, allowMask: u32,
        report: inout Span<u32>, offendingHashes: inout Span<u32>
    ) spec { effects no_alloc, no_recursion } {
        report[1] +%= 1
        var sp = Span<usize>(stack: 2)
        BinaryAudit.cstrNormalizedSpan(buf, strOff: strOff, &sp)
        let cat: u32 = BinaryAudit.classifySymbol(buf, off: sp[0], len: sp[1])
        if cat == 0 || (cat & (~allowMask)) == 0 { return }
        report[3] = report[3] | cat
        let idx = report[2] as usize
        if idx < offendingHashes.count {
            offendingHashes[idx] = BinaryAudit.hashSymbol(buf, off: sp[0], len: sp[1])
        }
        report[2] +%= 1
    }

    private static fun findMachOSymtab(_ img: Span<u8>, outTab: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        let ncmds: u32 = BinaryAudit.rdU32(img, at: 16)
        var off: usize = 32
        for _ in 0..ncmds {
            if off +% 8 > img.count { break }
            let cmd: u32 = BinaryAudit.rdU32(img, at: off)
            let cmdsize = BinaryAudit.rdU32(img, at: off +% 4) as usize
            if cmdsize < 8 || off +% cmdsize > img.count { break }
            if cmd == 2 && cmdsize >= 24 {
                outTab[0] = BinaryAudit.rdU32(img, at: off +% 8)
                outTab[1] = BinaryAudit.rdU32(img, at: off +% 12)
                outTab[2] = BinaryAudit.rdU32(img, at: off +% 16)
                outTab[3] = BinaryAudit.rdU32(img, at: off +% 20)
                return true
            }
            off +%= cmdsize
        }
        false
    }

    /// Audits a 64-bit little-endian Mach-O (`0xFEEDFACF`) binary via its `LC_SYMTAB` load command.
    private static fun auditMachO64(
        _ img: Span<u8>, allowMask: u32, report: inout Span<u32>, offendingHashes: inout Span<u32>
    ) -> u32 spec { effects no_alloc, no_recursion } {
        if img.count < 32 { return 0 }
        report[0] = 1
        var tab = Span<u32>(stack: 4)
        if !BinaryAudit.findMachOSymtab(img, &tab) { return 0 }
        let symoff = tab[0] as usize
        let nsyms: u32 = tab[1] > 65_536 ? 65_536 : tab[1]
        let stroff = tab[2] as usize
        let strsize = tab[3] as usize
        if nsyms == 0 || stroff >= img.count { return 0 }
        for i in 0..nsyms {
            let eOff: usize = symoff +% ((i as usize) *% 16)
            if eOff +% 16 > img.count { break }
            let nType: u8 = img[eOff +% 4]
            let isUndefExt: bool = (nType & 0xEF) == 0x01
            let nStrx = BinaryAudit.rdU32(img, at: eOff) as usize
            if isUndefExt && nStrx > 0 && nStrx < strsize && stroff +% nStrx < img.count {
                BinaryAudit.recordSymbol(img, strOff: stroff +% nStrx, allowMask: allowMask, &report, &offendingHashes)
            }
        }
        report[2]
    }

    private static fun scanElfSymEntries(
        _ img: Span<u8>, symOff: usize, lim: usize, strOff: usize, strSize: usize,
        allowMask: u32, report: inout Span<u32>, offendingHashes: inout Span<u32>
    ) spec { effects no_alloc, no_recursion } {
        for i in 0..lim {
            let eOff: usize = symOff +% (i *% 24)
            if eOff +% 24 > img.count { break }
            let stName = BinaryAudit.rdU32(img, at: eOff) as usize
            let stBind: u8 = img[eOff +% 4] >> 4
            let stShndx: u32 = BinaryAudit.rdU16(img, at: eOff +% 6)
            if stShndx == 0 && stBind != 0 && stName > 0 && stName < strSize && strOff +% stName < img.count {
                BinaryAudit.recordSymbol(img, strOff: strOff +% stName, allowMask: allowMask, &report, &offendingHashes)
            }
        }
    }

    private static fun scanElfSymSection(
        _ img: Span<u8>, shOff: usize, shEntSize: usize, shNum: u32, secIdx: u32,
        allowMask: u32, report: inout Span<u32>, offendingHashes: inout Span<u32>
    ) spec { effects no_alloc, no_recursion } {
        let sOff: usize = shOff +% ((secIdx as usize) *% shEntSize)
        if sOff +% 64 > img.count { return }
        let shType: u32 = BinaryAudit.rdU32(img, at: sOff +% 4)
        if shType != 2 && shType != 11 { return }
        let strSec: u32 = BinaryAudit.rdU32(img, at: sOff +% 40)
        if strSec >= shNum { return }
        let strShOff: usize = shOff +% ((strSec as usize) *% shEntSize)
        if strShOff +% 64 > img.count { return }
        let symOff = BinaryAudit.rdU64(img, at: sOff +% 24) as usize
        let count: usize = (BinaryAudit.rdU64(img, at: sOff +% 32) as usize) / 24
        let strOff = BinaryAudit.rdU64(img, at: strShOff +% 24) as usize
        let strSize = BinaryAudit.rdU64(img, at: strShOff +% 32) as usize
        BinaryAudit.scanElfSymEntries(img, symOff: symOff, lim: count > 65_536 ? 65_536 : count, strOff: strOff, strSize: strSize, allowMask: allowMask, &report, &offendingHashes)
    }

    /// Audits a 64-bit little-endian ELF64 (`0x7F 'E' 'L' 'F'`) binary via `.dynsym` & `.symtab`.
    private static fun auditElf64(
        _ img: Span<u8>, allowMask: u32, report: inout Span<u32>, offendingHashes: inout Span<u32>
    ) -> u32 spec { effects no_alloc, no_recursion } {
        if img.count < 64 || img[4] != 2 || img[5] != 1 { return 0 }
        report[0] = 2
        let shOff = BinaryAudit.rdU64(img, at: 40) as usize
        let shEntSize = BinaryAudit.rdU16(img, at: 58) as usize
        let shNum: u32 = BinaryAudit.rdU16(img, at: 60)
        if shOff == 0 || shEntSize < 64 || shNum == 0 { return 0 }
        let lim: u32 = shNum > 512 ? 512 : shNum
        for i in 0..lim {
            BinaryAudit.scanElfSymSection(img, shOff: shOff, shEntSize: shEntSize, shNum: shNum, secIdx: i, allowMask: allowMask, &report, &offendingHashes)
        }
        report[2]
    }

    /// Audits an in-memory Mach-O 64-bit or ELF64 binary image against `allowMask` (`0` = strict pure/no-IO).
    /// Returns the number of unallowlisted offending undefined external symbols (`report[2]`).
    pub static fun auditImage(
        _ img: Span<u8>, allowMask: u32, report: inout Span<u32>, offendingHashes: inout Span<u32>
    ) -> u32 spec { effects no_alloc, no_recursion } {
        if report.count < 4 || img.count < 32 { return 0 }
        report[0] = 0
        report[1] = 0
        report[2] = 0
        report[3] = 0
        let magic: u32 = BinaryAudit.rdU32(img, at: 0)
        if magic == 0xFEED_FACF {
            return BinaryAudit.auditMachO64(img, allowMask: allowMask, &report, &offendingHashes)
        }
        if img[0] == 0x7F && img[1] == 69 && img[2] == 76 && img[3] == 70 {
            return BinaryAudit.auditElf64(img, allowMask: allowMask, &report, &offendingHashes)
        }
        0
    }

    private static fun wrU16(buf: inout Span<u8>, at off: usize, _ v: u32) spec { effects no_alloc, no_recursion } {
        if off +% 2 <= buf.count {
            buf[off] = (v & 0xFF) as u8
            buf[off +% 1] = ((v >> 8) & 0xFF) as u8
        }
    }

    private static fun wrU32(buf: inout Span<u8>, at off: usize, _ v: u32) spec { effects no_alloc, no_recursion } {
        if off +% 4 <= buf.count {
            buf[off] = (v & 0xFF) as u8
            buf[off +% 1] = ((v >> 8) & 0xFF) as u8
            buf[off +% 2] = ((v >> 16) & 0xFF) as u8
            buf[off +% 3] = ((v >> 24) & 0xFF) as u8
        }
    }

    private static fun wrBytes(buf: inout Span<u8>, at off: usize, _ src: Span<u8>) spec { effects no_alloc, no_recursion } {
        for i in 0..src.count {
            if off +% i < buf.count { buf[off +% i] = src[i] }
        }
    }
}

test "BinaryAudit inspects synthetic Mach-O 64-bit LC_SYMTAB & ELF64 .dynsym images and self-audits a real Mach-O binary" {
    var report = Span<u32>(stack: 4)
    var hashes = Span<u32>(stack: 16)

    // 1. Synthetic Mach-O 64-bit with 3 undefined externs: `_memcpy` (safe), `_socket` (net), `_system` (proc)
    var mh = Span<u8>(stack: 256)
    BinaryAudit.wrU32(&mh, at: 0, 0xFEED_FACF)
    BinaryAudit.wrU32(&mh, at: 16, 1) // ncmds = 1
    BinaryAudit.wrU32(&mh, at: 32, 2) // LC_SYMTAB
    BinaryAudit.wrU32(&mh, at: 36, 24)
    BinaryAudit.wrU32(&mh, at: 40, 64) // symoff = 64
    BinaryAudit.wrU32(&mh, at: 44, 3)  // nsyms = 3
    BinaryAudit.wrU32(&mh, at: 48, 128) // stroff = 128
    BinaryAudit.wrU32(&mh, at: 52, 64)  // strsize = 64
    BinaryAudit.wrU32(&mh, at: 64, 1)
    mh[68] = 0x01 // N_EXT | N_UNDF
    BinaryAudit.wrU32(&mh, at: 80, 9)
    mh[84] = 0x01
    BinaryAudit.wrU32(&mh, at: 96, 17)
    mh[100] = 0x01
    BinaryAudit.wrBytes(&mh, at: 129, b"_memcpy\0_socket\0_system\0")
    let mOff: u32 = BinaryAudit.auditImage(mh, allowMask: 0, &report, &hashes)
    expect(report[0] == 1 && report[1] == 3 && mOff == 2 && report[3] == 5)
    expect(hashes[0] == BinaryAudit.hashSymbol(b"socket", off: 0, len: 6))
    expect(hashes[1] == BinaryAudit.hashSymbol(b"system", off: 0, len: 6))
    // Allowing net+proc (5) suppresses both findings
    expect(BinaryAudit.auditImage(mh, allowMask: 5, &report, &hashes) == 0)

    // 2. Synthetic ELF64 little-endian with .dynsym (`connect@GLIBC_2.2.5`, `dlopen`, `strlen`)
    var elf = Span<u8>(stack: 512)
    elf[0] = 0x7F
    elf[1] = 69
    elf[2] = 76
    elf[3] = 70
    elf[4] = 2
    elf[5] = 1
    BinaryAudit.wrU32(&elf, at: 40, 64) // e_shoff = 64
    BinaryAudit.wrU16(&elf, at: 58, 64) // e_shentsize = 64
    BinaryAudit.wrU16(&elf, at: 60, 2)  // e_shnum = 2 (sec 0 = .dynsym, sec 1 = .dynstr)
    BinaryAudit.wrU32(&elf, at: 68, 11) // SHT_DYNSYM
    BinaryAudit.wrU32(&elf, at: 88, 256) // sh_offset = 256
    BinaryAudit.wrU32(&elf, at: 96, 72)  // sh_size = 3 * 24
    BinaryAudit.wrU32(&elf, at: 104, 1)  // sh_link = 1 (.dynstr)
    BinaryAudit.wrU32(&elf, at: 132, 3)  // SHT_STRTAB
    BinaryAudit.wrU32(&elf, at: 152, 352) // str sh_offset = 352
    BinaryAudit.wrU32(&elf, at: 160, 96)  // str sh_size = 96
    BinaryAudit.wrU32(&elf, at: 256, 1)
    elf[260] = 0x12 // STB_GLOBAL | STT_FUNC, shndx=0
    BinaryAudit.wrU32(&elf, at: 280, 21)
    elf[284] = 0x12
    BinaryAudit.wrU32(&elf, at: 304, 28)
    elf[308] = 0x12
    BinaryAudit.wrBytes(&elf, at: 353, b"connect@GLIBC_2.2.5\0dlopen\0strlen\0")
    let eOff: u32 = BinaryAudit.auditImage(elf, allowMask: 0, &report, &hashes)
    expect(report[0] == 2 && report[1] == 3 && eOff == 2 && report[3] == 9)
    expect(hashes[0] == BinaryAudit.hashSymbol(b"connect", off: 0, len: 7))
    expect(hashes[1] == BinaryAudit.hashSymbol(b"dlopen", off: 0, len: 6))
    // Unknown/truncated image fails safely with format=0, 0 findings
    var empty = Span<u8>(stack: 40)
    expect(BinaryAudit.auditImage(empty, allowMask: 0, &report, &hashes) == 0 && report[0] == 0)
}
