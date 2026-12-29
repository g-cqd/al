/// Pure C-ABI macOS System Telemetry (`al.std.platform.darwin.sysinfo`) — primary type `DarwinSysInfo`.
///
/// Queries Mach `host_statistics64`, `host_processor_info` (with guaranteed `vm_deallocate` cleanup),
/// `sysctlbyname`, and `libproc` (`proc_listallpids` / `proc_pidpath`) directly without spawning
/// `vm_stat`, `sysctl`, `ps`, or `lsof`. Compiles cleanly to zero-symbol no-ops on Linux and WebAssembly.
///
/// ```al
/// let mem: DarwinMemoryStats = DarwinSysInfo.memoryStats()
/// Target.os != .macOS || (mem.valid && mem.totalBytes > 0 && mem.freeBytes <= mem.totalBytes)
/// ```
proven mod al.std.platform.darwin.sysinfo

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

@target(darwin)
extern "C" {
    fun mach_host_self() -> u32
    fun task_self_trap() -> u32
    fun host_page_size(_ host: u32, _ outPageSize: *u64) -> i32
    fun host_statistics64(_ host: u32, _ flavor: i32, _ outInfo: *u32, _ outCount: *u32) -> i32
    fun host_processor_info(
        _ host: u32, _ flavor: i32, _ outCpuCount: *u32, _ outInfo: *u64, _ outInfoCnt: *u32
    ) -> i32
    fun vm_deallocate(_ targetTask: u32, _ addr: u64, _ size: u64) -> i32
    fun sysctlbyname(_ name: Str, _ oldp: *u64, _ oldlenp: *u64, _ newp: u64, _ newlen: u64) -> i32
    fun proc_listallpids(_ buffer: *i32, _ buffersize: i32) -> i32
    fun proc_pidpath(_ pid: i32, _ buffer: *u8, _ buffersize: u32) -> i32
}

/// Snapshot of macOS physical memory usage from `host_statistics64(HOST_VM_INFO64)` + `hw.memsize`.
pub struct DarwinMemoryStats: Equatable, TextOutputStreamable, Sendable {
    pub let totalBytes: u64
    pub let activeBytes: u64
    pub let inactiveBytes: u64
    pub let wiredBytes: u64
    pub let compressedBytes: u64
    pub let freeBytes: u64
    pub let pageSize: u64
    pub let valid: bool

    /// Empty invalid snapshot returned on non-macOS targets or query errors.
    pub static fun empty() -> DarwinMemoryStats
    spec { effects no_alloc, no_recursion } {
        DarwinMemoryStats(
            totalBytes: 0, activeBytes: 0, inactiveBytes: 0, wiredBytes: 0,
            compressedBytes: 0, freeBytes: 0, pageSize: 0, valid: false
        )
    }

    /// Total non-free bytes (`active + wired + compressed`).
    pub var usedBytes: u64
    spec { effects no_alloc, no_recursion } {
        self.activeBytes +% self.wiredBytes +% self.compressedBytes
    }

    /// `TextOutputStreamable`: streams `"DarwinMemoryStats(used=<u>, free=<f>, total=<t>, page=<p>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        if !self.valid { return TextStreamFmt.writeText(to: &out, b"DarwinMemoryStats(invalid)") }
        TextStreamFmt.writeText(to: &out, b"DarwinMemoryStats(used=")
            && TextStreamFmt.writeU64(to: &out, self.usedBytes)
            && TextStreamFmt.writeText(to: &out, b", free=")
            && TextStreamFmt.writeU64(to: &out, self.freeBytes)
            && TextStreamFmt.writeText(to: &out, b", total=")
            && TextStreamFmt.writeU64(to: &out, self.totalBytes)
            && TextStreamFmt.writeText(to: &out, b", page=")
            && TextStreamFmt.writeU64(to: &out, self.pageSize)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this memory telemetry snapshot into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// Aggregate macOS CPU tick counters summed across all logical cores from `host_processor_info`.
pub struct DarwinCpuTicks: Equatable, TextOutputStreamable, Sendable {
    pub let user: u64
    pub let system: u64
    pub let idle: u64
    pub let nice: u64
    pub let cpuCount: u32
    pub let valid: bool

    /// Empty invalid snapshot returned on non-macOS targets or query errors.
    pub static fun empty() -> DarwinCpuTicks
    spec { effects no_alloc, no_recursion } {
        DarwinCpuTicks(user: 0, system: 0, idle: 0, nice: 0, cpuCount: 0, valid: false)
    }

    /// Sum of all CPU ticks (`user + system + idle + nice`).
    pub var totalTicks: u64
    spec { effects no_alloc, no_recursion } {
        self.user +% self.system +% self.idle +% self.nice
    }

    /// `TextOutputStreamable`: streams `"DarwinCpuTicks(cpus=<c>, user=<u>, system=<s>, idle=<i>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        if !self.valid { return TextStreamFmt.writeText(to: &out, b"DarwinCpuTicks(invalid)") }
        TextStreamFmt.writeText(to: &out, b"DarwinCpuTicks(cpus=")
            && TextStreamFmt.writeU64(to: &out, self.cpuCount as u64)
            && TextStreamFmt.writeText(to: &out, b", user=")
            && TextStreamFmt.writeU64(to: &out, self.user)
            && TextStreamFmt.writeText(to: &out, b", system=")
            && TextStreamFmt.writeU64(to: &out, self.system)
            && TextStreamFmt.writeText(to: &out, b", idle=")
            && TextStreamFmt.writeU64(to: &out, self.idle)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this CPU tick snapshot into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// Zero-shell macOS system telemetry facade (`host_statistics64`, `host_processor_info`, `sysctlbyname`, `libproc`).
pub struct DarwinSysInfo: Sendable {
    /// Reads an unsigned 64-bit integer sysctl (e.g. `"hw.memsize"`, `"hw.logicalcpu"`, `"hw.pagesize"`).
    /// Promotes 32-bit integer sysctls (`size == 4`) cleanly to `u64`; returns `0` on failure or non-macOS.
    pub static fun sysctlU64(name: Str) -> u64 {
        switch Target.os {
            case .macOS {
                var valBuf = Span<u64>(stack: 1)
                var lenBuf = Span<u64>(stack: 1)
                lenBuf[0] = 8
                let rc: i32 = unsafe { sysctlbyname(name, valBuf.rawPtr, lenBuf.rawPtr, 0, 0) }
                if rc != 0 { return 0 }
                if lenBuf[0] == 4 {
                    return (valBuf[0] & 0xFFFF_FFFF)
                }
                lenBuf[0] == 8 ? valBuf[0] : 0
            }
            default { 0 }
        }
    }

    /// Queries macOS VM memory counters (`HOST_VM_INFO64`, `104` words = `416 B`) and `hw.memsize`.
    pub static fun memoryStats() -> DarwinMemoryStats {
        switch Target.os {
            case .macOS {
                let host: u32 = mach_host_self()
                var pageBuf = Span<u64>(stack: 1)
                pageBuf[0] = 4096
                let _pgRc: i32 = unsafe { host_page_size(host, pageBuf.rawPtr) }
                let pageSize: u64 = pageBuf[0] > 0 ? pageBuf[0] : 4096
                var vmStat = Span<u32>(stack: 128)
                var countBuf = Span<u32>(stack: 1)
                countBuf[0] = 104
                let rc: i32 = unsafe { host_statistics64(host, 4, vmStat.rawPtr, countBuf.rawPtr) }
                if rc != 0 || countBuf[0] < 33 { return DarwinMemoryStats.empty() }
                let total: u64 = DarwinSysInfo.sysctlU64(name: "hw.memsize")
                let freePages = (vmStat[0] as u64) +% (vmStat[23] as u64)
                let rawFree: u64 = freePages *% pageSize
                let clampedFree: u64 = (total > 0 && rawFree > total) ? total : rawFree
                DarwinMemoryStats(
                    totalBytes: total,
                    activeBytes: (vmStat[1] as u64) *% pageSize,
                    inactiveBytes: (vmStat[2] as u64) *% pageSize,
                    wiredBytes: (vmStat[3] as u64) *% pageSize,
                    compressedBytes: (vmStat[32] as u64) *% pageSize,
                    freeBytes: clampedFree,
                    pageSize: pageSize,
                    valid: total > 0
                )
            }
            default { DarwinMemoryStats.empty() }
        }
    }

    /// Queries aggregate CPU load ticks across all cores via `host_processor_info(PROCESSOR_CPU_LOAD_INFO)`
    /// and always releases the kernel-allocated Mach VM buffer via `vm_deallocate` (`0` leaks).
    pub static fun cpuTicks() -> DarwinCpuTicks {
        switch Target.os {
            case .macOS {
                let host: u32 = mach_host_self()
                var cpuCnt = Span<u32>(stack: 1)
                var infoAddr = Span<u64>(stack: 1)
                var infoCnt = Span<u32>(stack: 1)
                let rc: i32 = unsafe { host_processor_info(host, 2, cpuCnt.rawPtr, infoAddr.rawPtr, infoCnt.rawPtr) }
                if rc != 0 || infoAddr[0] == 0 { return DarwinCpuTicks.empty() }
                let addr: u64 = infoAddr[0]
                let words = infoCnt[0] as usize
                let coresFromWords: usize = words / 4
                let cores: usize = (cpuCnt[0] as usize) < coresFromWords ? (cpuCnt[0] as usize) : coresFromWords
                let capped: usize = cores <= 1024 ? cores : 1024
                var uSum: u64 = 0
                var sSum: u64 = 0
                var iSum: u64 = 0
                var nSum: u64 = 0
                unsafe {
                    let ptr: *u32 = addr
                    for c in 0..capped {
                        let base: usize = c *% 4
                        uSum +%= ptr[base] as u64
                        sSum +%= ptr[base +% 1] as u64
                        iSum +%= ptr[base +% 2] as u64
                        nSum +%= ptr[base +% 3] as u64
                    }
                    let _dealloc: i32 = vm_deallocate(task_self_trap(), addr, (words as u64) *% 4)
                }
                DarwinCpuTicks(user: uSum, system: sSum, idle: iSum, nice: nSum, cpuCount: capped as u32, valid: capped > 0)
            }
            default { DarwinCpuTicks.empty() }
        }
    }

    /// Lists active process IDs into `out` via `libproc` `proc_listallpids` (returns PID count written).
    pub static fun listPids(out: inout Span<i32>) -> usize {
        switch Target.os {
            case .macOS {
                if out.count == 0 { return 0 }
                let maxElems: usize = out.count <= 262_144 ? out.count : 262_144
                let byteLen = (maxElems *% 4) as i32
                let n: i32 = unsafe { proc_listallpids(out.rawPtr, byteLen) }
                if n <= 0 { return 0 }
                let count = n as usize
                count <= maxElems ? count : maxElems
            }
            default { 0 }
        }
    }

    /// Resolves the executable path of `pid` into `out` via `libproc` `proc_pidpath` (returns byte length).
    pub static fun pidPath(pid: i32, out: inout Span<u8>) -> usize {
        switch Target.os {
            case .macOS {
                if pid <= 0 || out.count == 0 { return 0 }
                let cap = (out.count <= 4096 ? out.count : 4096) as u32
                let n: i32 = unsafe { proc_pidpath(pid, out.rawPtr, cap) }
                if n <= 0 { return 0 }
                let len = n as usize
                len <= out.count ? len : out.count
            }
            default { 0 }
        }
    }
}

test "DarwinSysInfo queries live macOS memory, CPU ticks, sysctl & libproc PIDs without leaks" {
    if Target.os == .macOS {
        let mem: DarwinMemoryStats = DarwinSysInfo.memoryStats()
        expect(mem.valid && mem.totalBytes > 0 && mem.freeBytes <= mem.totalBytes && mem.pageSize >= 4096)
        let cpu: DarwinCpuTicks = DarwinSysInfo.cpuTicks()
        expect(cpu.valid && cpu.cpuCount >= 1 && cpu.totalTicks > 0)
        expect(DarwinSysInfo.sysctlU64(name: "hw.ncpu") >= 1)
        var pids = Span<i32>(stack: 1024)
        let count: usize = DarwinSysInfo.listPids(&pids)
        expect(count > 5)
    } else {
        expect(!DarwinSysInfo.memoryStats().valid && !DarwinSysInfo.cpuTicks().valid)
    }
}
