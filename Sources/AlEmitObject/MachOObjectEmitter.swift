public import AlEmitArm64
internal import CAlBootstrap

/// Direct Apple Silicon ARM64 Mach-O relocatable object file (`.o`) emitter,
/// backed directly by the self-hosted pure-`al` implementation in `bootstrap/emit/macho_obj.al`.
public enum MachOObjectEmitter {
    public static func emit(_ module: Arm64Module) -> [UInt8] {
        var nameBytes: [UInt8] = []
        var tokens: [UInt64] = []
        var codeBytes: [UInt8] = []
        var fnDir: [UInt64] = []

        for (idx, fn) in module.functions.enumerated() {
            let nameOff = UInt64(nameBytes.count)
            let utf8 = Array(fn.name.utf8)
            nameBytes.append(contentsOf: utf8)
            let packedTok = (25 << 56) | ((UInt64(utf8.count) & 0xF_FFFF) << 32) | (nameOff & 0xFFFF_FFFF)
            tokens.append(packedTok)
            let fnOff = UInt64(codeBytes.count)
            fnDir.append((UInt64(idx) << 32) | ((fnOff & 0xFFFF) << 16) | 1)
            codeBytes.append(contentsOf: fn.bytes)
        }
        fnDir.append(0)
        if nameBytes.isEmpty { nameBytes.append(0) }
        if codeBytes.isEmpty { codeBytes.append(0) }

        let outCap = max(4096, codeBytes.count + nameBytes.count + tokens.count * 64 + 1024)
        var out = [UInt8](repeating: 0, count: outCap)
        let textLen = module.functions.reduce(0) { $0 + $1.bytes.count }

        let written: Int = nameBytes.withUnsafeMutableBufferPointer { srcBuf in
            tokens.withUnsafeMutableBufferPointer { tokBuf in
                codeBytes.withUnsafeMutableBufferPointer { codeBuf in
                    fnDir.withUnsafeMutableBufferPointer { dirBuf in
                        out.withUnsafeMutableBufferPointer { outBuf in
                            Int(
                                al_emit_macho_object(
                                    al_span_u8(ptr: srcBuf.baseAddress, count: srcBuf.count),
                                    al_span_u64(ptr: tokBuf.baseAddress, count: tokBuf.count),
                                    al_span_u8(ptr: codeBuf.baseAddress, count: codeBuf.count),
                                    textLen,
                                    al_span_u64(ptr: dirBuf.baseAddress, count: dirBuf.count),
                                    al_span_u8(ptr: outBuf.baseAddress, count: outBuf.count)
                                )
                            )
                        }
                    }
                }
            }
        }
        return Array(out.prefix(written))
    }
}
