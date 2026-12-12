/// Little-endian binary buffer writer used by ``MachOObjectEmitter`` and ``Elf64ObjectEmitter``.
struct BinaryWriter: Sendable {
    private(set) var bytes: [UInt8] = []

    mutating func writeU8(_ v: UInt8) { bytes.append(v) }

    mutating func writeU16(_ v: UInt16) {
        bytes.append(UInt8(truncatingIfNeeded: v))
        bytes.append(UInt8(truncatingIfNeeded: v >> 8))
    }

    mutating func writeU32(_ v: UInt32) {
        bytes.append(UInt8(truncatingIfNeeded: v))
        bytes.append(UInt8(truncatingIfNeeded: v >> 8))
        bytes.append(UInt8(truncatingIfNeeded: v >> 16))
        bytes.append(UInt8(truncatingIfNeeded: v >> 24))
    }

    mutating func writeU64(_ v: UInt64) {
        writeU32(UInt32(truncatingIfNeeded: v))
        writeU32(UInt32(truncatingIfNeeded: v >> 32))
    }

    mutating func writeBytes(_ data: [UInt8]) {
        bytes.append(contentsOf: data)
    }

    mutating func writeFixedString(_ text: String, length: Int) {
        let utf8 = Array(text.utf8.prefix(length))
        bytes.append(contentsOf: utf8)
        if utf8.count < length {
            bytes.append(contentsOf: repeatElement(0, count: length - utf8.count))
        }
    }

    mutating func align(to boundary: Int) {
        guard boundary > 1 else { return }
        let rem = bytes.count % boundary
        if rem != 0 {
            bytes.append(contentsOf: repeatElement(0, count: boundary - rem))
        }
    }
}
