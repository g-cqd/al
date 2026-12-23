/// RFC 7541 Appendix B Canonical Huffman Symbol Code Table (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// expect((HPACKHuffmanTable.codeEntry('0') & 0xFF) == 5)
/// ```
///
/// Maps every byte symbol `0..=255` to its exact RFC 7541 Appendix B `(code << 8) | bitLength`
/// in O(1) with zero heap allocation, split into 8-way 32-symbol helpers to keep every function concise.
proven mod al.std.http.h2.hpack_huffman_table

/// RFC 7541 Appendix B 256-symbol canonical Huffman table (`proven`).
pub struct HPACKHuffmanTable: Sendable {
    private static fun range0(_ s: u8) -> u64 spec {
        effects no_alloc, no_recursion
        ensures (result & 0xFF) >= 5 && (result & 0xFF) <= 30
    } {
        switch s {
            case 0 { ((0x1ff8 as u64) << 8) | 13 } case 1 { ((0x7fffd8 as u64) << 8) | 23 }
            case 2 { ((0xfffffe2 as u64) << 8) | 28 } case 3 { ((0xfffffe3 as u64) << 8) | 28 }
            case 4 { ((0xfffffe4 as u64) << 8) | 28 } case 5 { ((0xfffffe5 as u64) << 8) | 28 }
            case 6 { ((0xfffffe6 as u64) << 8) | 28 } case 7 { ((0xfffffe7 as u64) << 8) | 28 }
            case 8 { ((0xfffffe8 as u64) << 8) | 28 } case 9 { ((0xffffea as u64) << 8) | 24 }
            case 10 { ((0x3ffffffc as u64) << 8) | 30 } case 11 { ((0xfffffe9 as u64) << 8) | 28 }
            case 12 { ((0xfffffea as u64) << 8) | 28 } case 13 { ((0x3ffffffd as u64) << 8) | 30 }
            case 14 { ((0xfffffeb as u64) << 8) | 28 } case 15 { ((0xfffffec as u64) << 8) | 28 }
            case 16 { ((0xfffffed as u64) << 8) | 28 } case 17 { ((0xfffffee as u64) << 8) | 28 }
            case 18 { ((0xfffffef as u64) << 8) | 28 } case 19 { ((0xffffff0 as u64) << 8) | 28 }
            case 20 { ((0xffffff1 as u64) << 8) | 28 } case 21 { ((0xffffff2 as u64) << 8) | 28 }
            case 22 { ((0x3ffffffe as u64) << 8) | 30 } case 23 { ((0xffffff3 as u64) << 8) | 28 }
            case 24 { ((0xffffff4 as u64) << 8) | 28 } case 25 { ((0xffffff5 as u64) << 8) | 28 }
            case 26 { ((0xffffff6 as u64) << 8) | 28 } case 27 { ((0xffffff7 as u64) << 8) | 28 }
            case 28 { ((0xffffff8 as u64) << 8) | 28 } case 29 { ((0xffffff9 as u64) << 8) | 28 }
            case 30 { ((0xffffffa as u64) << 8) | 28 } default { ((0xffffffb as u64) << 8) | 28 }
        }
    }

    private static fun range1(_ s: u8) -> u64 spec {
        effects no_alloc, no_recursion
        ensures (result & 0xFF) >= 5 && (result & 0xFF) <= 30
    } {
        switch s {
            case 32 { ((0x14 as u64) << 8) | 6 } case 33 { ((0x3f8 as u64) << 8) | 10 }
            case 34 { ((0x3f9 as u64) << 8) | 10 } case 35 { ((0xffa as u64) << 8) | 12 }
            case 36 { ((0x1ff9 as u64) << 8) | 13 } case 37 { ((0x15 as u64) << 8) | 6 }
            case 38 { ((0xf8 as u64) << 8) | 8 } case 39 { ((0x7fa as u64) << 8) | 11 }
            case 40 { ((0x3fa as u64) << 8) | 10 } case 41 { ((0x3fb as u64) << 8) | 10 }
            case 42 { ((0xf9 as u64) << 8) | 8 } case 43 { ((0x7fb as u64) << 8) | 11 }
            case 44 { ((0xfa as u64) << 8) | 8 } case 45 { ((0x16 as u64) << 8) | 6 }
            case 46 { ((0x17 as u64) << 8) | 6 } case 47 { ((0x18 as u64) << 8) | 6 }
            case 48 { ((0x0 as u64) << 8) | 5 } case 49 { ((0x1 as u64) << 8) | 5 }
            case 50 { ((0x2 as u64) << 8) | 5 } case 51 { ((0x19 as u64) << 8) | 6 }
            case 52 { ((0x1a as u64) << 8) | 6 } case 53 { ((0x1b as u64) << 8) | 6 }
            case 54 { ((0x1c as u64) << 8) | 6 } case 55 { ((0x1d as u64) << 8) | 6 }
            case 56 { ((0x1e as u64) << 8) | 6 } case 57 { ((0x1f as u64) << 8) | 6 }
            case 58 { ((0x5c as u64) << 8) | 7 } case 59 { ((0xfb as u64) << 8) | 8 }
            case 60 { ((0x7ffc as u64) << 8) | 15 } case 61 { ((0x20 as u64) << 8) | 6 }
            case 62 { ((0xffb as u64) << 8) | 12 } default { ((0x3fc as u64) << 8) | 10 }
        }
    }

    private static fun range2(_ s: u8) -> u64 spec {
        effects no_alloc, no_recursion
        ensures (result & 0xFF) >= 5 && (result & 0xFF) <= 30
    } {
        switch s {
            case 64 { ((0x1ffa as u64) << 8) | 13 } case 65 { ((0x21 as u64) << 8) | 6 }
            case 66 { ((0x5d as u64) << 8) | 7 } case 67 { ((0x5e as u64) << 8) | 7 }
            case 68 { ((0x5f as u64) << 8) | 7 } case 69 { ((0x60 as u64) << 8) | 7 }
            case 70 { ((0x61 as u64) << 8) | 7 } case 71 { ((0x62 as u64) << 8) | 7 }
            case 72 { ((0x63 as u64) << 8) | 7 } case 73 { ((0x64 as u64) << 8) | 7 }
            case 74 { ((0x65 as u64) << 8) | 7 } case 75 { ((0x66 as u64) << 8) | 7 }
            case 76 { ((0x67 as u64) << 8) | 7 } case 77 { ((0x68 as u64) << 8) | 7 }
            case 78 { ((0x69 as u64) << 8) | 7 } case 79 { ((0x6a as u64) << 8) | 7 }
            case 80 { ((0x6b as u64) << 8) | 7 } case 81 { ((0x6c as u64) << 8) | 7 }
            case 82 { ((0x6d as u64) << 8) | 7 } case 83 { ((0x6e as u64) << 8) | 7 }
            case 84 { ((0x6f as u64) << 8) | 7 } case 85 { ((0x70 as u64) << 8) | 7 }
            case 86 { ((0x71 as u64) << 8) | 7 } case 87 { ((0x72 as u64) << 8) | 7 }
            case 88 { ((0xfc as u64) << 8) | 8 } case 89 { ((0x73 as u64) << 8) | 7 }
            case 90 { ((0xfd as u64) << 8) | 8 } case 91 { ((0x1ffb as u64) << 8) | 13 }
            case 92 { ((0x7fff0 as u64) << 8) | 19 } case 93 { ((0x1ffc as u64) << 8) | 13 }
            case 94 { ((0x3ffc as u64) << 8) | 14 } default { ((0x22 as u64) << 8) | 6 }
        }
    }

    private static fun range3(_ s: u8) -> u64 spec {
        effects no_alloc, no_recursion
        ensures (result & 0xFF) >= 5 && (result & 0xFF) <= 30
    } {
        switch s {
            case 96 { ((0x7ffd as u64) << 8) | 15 } case 97 { ((0x3 as u64) << 8) | 5 }
            case 98 { ((0x23 as u64) << 8) | 6 } case 99 { ((0x4 as u64) << 8) | 5 }
            case 100 { ((0x24 as u64) << 8) | 6 } case 101 { ((0x5 as u64) << 8) | 5 }
            case 102 { ((0x25 as u64) << 8) | 6 } case 103 { ((0x26 as u64) << 8) | 6 }
            case 104 { ((0x27 as u64) << 8) | 6 } case 105 { ((0x6 as u64) << 8) | 5 }
            case 106 { ((0x74 as u64) << 8) | 7 } case 107 { ((0x75 as u64) << 8) | 7 }
            case 108 { ((0x28 as u64) << 8) | 6 } case 109 { ((0x29 as u64) << 8) | 6 }
            case 110 { ((0x2a as u64) << 8) | 6 } case 111 { ((0x7 as u64) << 8) | 5 }
            case 112 { ((0x2b as u64) << 8) | 6 } case 113 { ((0x76 as u64) << 8) | 7 }
            case 114 { ((0x2c as u64) << 8) | 6 } case 115 { ((0x8 as u64) << 8) | 5 }
            case 116 { ((0x9 as u64) << 8) | 5 } case 117 { ((0x2d as u64) << 8) | 6 }
            case 118 { ((0x77 as u64) << 8) | 7 } case 119 { ((0x78 as u64) << 8) | 7 }
            case 120 { ((0x79 as u64) << 8) | 7 } case 121 { ((0x7a as u64) << 8) | 7 }
            case 122 { ((0x7b as u64) << 8) | 7 } case 123 { ((0x7ffe as u64) << 8) | 15 }
            case 124 { ((0x7fc as u64) << 8) | 11 } case 125 { ((0x3ffd as u64) << 8) | 14 }
            case 126 { ((0x1ffd as u64) << 8) | 13 } default { ((0xffffffc as u64) << 8) | 28 }
        }
    }

    private static fun range4(_ s: u8) -> u64 spec {
        effects no_alloc, no_recursion
        ensures (result & 0xFF) >= 5 && (result & 0xFF) <= 30
    } {
        switch s {
            case 128 { ((0xfffe6 as u64) << 8) | 20 } case 129 { ((0x3fffd2 as u64) << 8) | 22 }
            case 130 { ((0xfffe7 as u64) << 8) | 20 } case 131 { ((0xfffe8 as u64) << 8) | 20 }
            case 132 { ((0x3fffd3 as u64) << 8) | 22 } case 133 { ((0x3fffd4 as u64) << 8) | 22 }
            case 134 { ((0x3fffd5 as u64) << 8) | 22 } case 135 { ((0x7fffd9 as u64) << 8) | 23 }
            case 136 { ((0x3fffd6 as u64) << 8) | 22 } case 137 { ((0x7fffda as u64) << 8) | 23 }
            case 138 { ((0x7fffdb as u64) << 8) | 23 } case 139 { ((0x7fffdc as u64) << 8) | 23 }
            case 140 { ((0x7fffdd as u64) << 8) | 23 } case 141 { ((0x7fffde as u64) << 8) | 23 }
            case 142 { ((0xffffeb as u64) << 8) | 24 } case 143 { ((0x7fffdf as u64) << 8) | 23 }
            case 144 { ((0xffffec as u64) << 8) | 24 } case 145 { ((0xffffed as u64) << 8) | 24 }
            case 146 { ((0x3fffd7 as u64) << 8) | 22 } case 147 { ((0x7fffe0 as u64) << 8) | 23 }
            case 148 { ((0xffffee as u64) << 8) | 24 } case 149 { ((0x7fffe1 as u64) << 8) | 23 }
            case 150 { ((0x7fffe2 as u64) << 8) | 23 } case 151 { ((0x7fffe3 as u64) << 8) | 23 }
            case 152 { ((0x7fffe4 as u64) << 8) | 23 } case 153 { ((0x1fffdc as u64) << 8) | 21 }
            case 154 { ((0x3fffd8 as u64) << 8) | 22 } case 155 { ((0x7fffe5 as u64) << 8) | 23 }
            case 156 { ((0x3fffd9 as u64) << 8) | 22 } case 157 { ((0x7fffe6 as u64) << 8) | 23 }
            case 158 { ((0x7fffe7 as u64) << 8) | 23 } default { ((0xffffef as u64) << 8) | 24 }
        }
    }

    private static fun range5(_ s: u8) -> u64 spec {
        effects no_alloc, no_recursion
        ensures (result & 0xFF) >= 5 && (result & 0xFF) <= 30
    } {
        switch s {
            case 160 { ((0x3fffda as u64) << 8) | 22 } case 161 { ((0x1fffdd as u64) << 8) | 21 }
            case 162 { ((0xfffe9 as u64) << 8) | 20 } case 163 { ((0x3fffdb as u64) << 8) | 22 }
            case 164 { ((0x3fffdc as u64) << 8) | 22 } case 165 { ((0x7fffe8 as u64) << 8) | 23 }
            case 166 { ((0x7fffe9 as u64) << 8) | 23 } case 167 { ((0x1fffde as u64) << 8) | 21 }
            case 168 { ((0x7fffea as u64) << 8) | 23 } case 169 { ((0x3fffdd as u64) << 8) | 22 }
            case 170 { ((0x3fffde as u64) << 8) | 22 } case 171 { ((0xfffff0 as u64) << 8) | 24 }
            case 172 { ((0x1fffdf as u64) << 8) | 21 } case 173 { ((0x3fffdf as u64) << 8) | 22 }
            case 174 { ((0x7fffeb as u64) << 8) | 23 } case 175 { ((0x7fffec as u64) << 8) | 23 }
            case 176 { ((0x1fffe0 as u64) << 8) | 21 } case 177 { ((0x1fffe1 as u64) << 8) | 21 }
            case 178 { ((0x3fffe0 as u64) << 8) | 22 } case 179 { ((0x1fffe2 as u64) << 8) | 21 }
            case 180 { ((0x7fffed as u64) << 8) | 23 } case 181 { ((0x3fffe1 as u64) << 8) | 22 }
            case 182 { ((0x7fffee as u64) << 8) | 23 } case 183 { ((0x7fffef as u64) << 8) | 23 }
            case 184 { ((0xfffea as u64) << 8) | 20 } case 185 { ((0x3fffe2 as u64) << 8) | 22 }
            case 186 { ((0x3fffe3 as u64) << 8) | 22 } case 187 { ((0x3fffe4 as u64) << 8) | 22 }
            case 188 { ((0x7ffff0 as u64) << 8) | 23 } case 189 { ((0x3fffe5 as u64) << 8) | 22 }
            case 190 { ((0x3fffe6 as u64) << 8) | 22 } default { ((0x7ffff1 as u64) << 8) | 23 }
        }
    }

    private static fun range6(_ s: u8) -> u64 spec {
        effects no_alloc, no_recursion
        ensures (result & 0xFF) >= 5 && (result & 0xFF) <= 30
    } {
        switch s {
            case 192 { ((0x3ffffe0 as u64) << 8) | 26 } case 193 { ((0x3ffffe1 as u64) << 8) | 26 }
            case 194 { ((0xfffeb as u64) << 8) | 20 } case 195 { ((0x7fff1 as u64) << 8) | 19 }
            case 196 { ((0x3fffe7 as u64) << 8) | 22 } case 197 { ((0x7ffff2 as u64) << 8) | 23 }
            case 198 { ((0x3fffe8 as u64) << 8) | 22 } case 199 { ((0x1ffffec as u64) << 8) | 25 }
            case 200 { ((0x3ffffe2 as u64) << 8) | 26 } case 201 { ((0x3ffffe3 as u64) << 8) | 26 }
            case 202 { ((0x3ffffe4 as u64) << 8) | 26 } case 203 { ((0x7ffffde as u64) << 8) | 27 }
            case 204 { ((0x7ffffdf as u64) << 8) | 27 } case 205 { ((0x3ffffe5 as u64) << 8) | 26 }
            case 206 { ((0xfffff1 as u64) << 8) | 24 } case 207 { ((0x1ffffed as u64) << 8) | 25 }
            case 208 { ((0x7fff2 as u64) << 8) | 19 } case 209 { ((0x1fffe3 as u64) << 8) | 21 }
            case 210 { ((0x3ffffe6 as u64) << 8) | 26 } case 211 { ((0x7ffffe0 as u64) << 8) | 27 }
            case 212 { ((0x7ffffe1 as u64) << 8) | 27 } case 213 { ((0x3ffffe7 as u64) << 8) | 26 }
            case 214 { ((0x7ffffe2 as u64) << 8) | 27 } case 215 { ((0xfffff2 as u64) << 8) | 24 }
            case 216 { ((0x1fffe4 as u64) << 8) | 21 } case 217 { ((0x1fffe5 as u64) << 8) | 21 }
            case 218 { ((0x3ffffe8 as u64) << 8) | 26 } case 219 { ((0x3ffffe9 as u64) << 8) | 26 }
            case 220 { ((0xffffffd as u64) << 8) | 28 } case 221 { ((0x7ffffe3 as u64) << 8) | 27 }
            case 222 { ((0x7ffffe4 as u64) << 8) | 27 } default { ((0x7ffffe5 as u64) << 8) | 27 }
        }
    }

    private static fun range7(_ s: u8) -> u64 spec {
        effects no_alloc, no_recursion
        ensures (result & 0xFF) >= 5 && (result & 0xFF) <= 30
    } {
        switch s {
            case 224 { ((0xfffec as u64) << 8) | 20 } case 225 { ((0xfffff3 as u64) << 8) | 24 }
            case 226 { ((0xfffed as u64) << 8) | 20 } case 227 { ((0x1fffe6 as u64) << 8) | 21 }
            case 228 { ((0x3fffe9 as u64) << 8) | 22 } case 229 { ((0x1fffe7 as u64) << 8) | 21 }
            case 230 { ((0x1fffe8 as u64) << 8) | 21 } case 231 { ((0x7ffff3 as u64) << 8) | 23 }
            case 232 { ((0x3fffea as u64) << 8) | 22 } case 233 { ((0x3fffeb as u64) << 8) | 22 }
            case 234 { ((0x1ffffee as u64) << 8) | 25 } case 235 { ((0x1ffffef as u64) << 8) | 25 }
            case 236 { ((0xfffff4 as u64) << 8) | 24 } case 237 { ((0xfffff5 as u64) << 8) | 24 }
            case 238 { ((0x3ffffea as u64) << 8) | 26 } case 239 { ((0x7ffff4 as u64) << 8) | 23 }
            case 240 { ((0x3ffffeb as u64) << 8) | 26 } case 241 { ((0x7ffffe6 as u64) << 8) | 27 }
            case 242 { ((0x3ffffec as u64) << 8) | 26 } case 243 { ((0x3ffffed as u64) << 8) | 26 }
            case 244 { ((0x7ffffe7 as u64) << 8) | 27 } case 245 { ((0x7ffffe8 as u64) << 8) | 27 }
            case 246 { ((0x7ffffe9 as u64) << 8) | 27 } case 247 { ((0x7ffffea as u64) << 8) | 27 }
            case 248 { ((0x7ffffeb as u64) << 8) | 27 } case 249 { ((0xffffffe as u64) << 8) | 28 }
            case 250 { ((0x7ffffec as u64) << 8) | 27 } case 251 { ((0x7ffffed as u64) << 8) | 27 }
            case 252 { ((0x7ffffee as u64) << 8) | 27 } case 253 { ((0x7ffffef as u64) << 8) | 27 }
            case 254 { ((0x7fffff0 as u64) << 8) | 27 } default { ((0x3ffffee as u64) << 8) | 26 }
        }
    }

    /// Returns `(code << 8) | bitLength` for RFC 7541 Appendix B byte symbol `symbol ∈ 0..255`.
    pub static fun codeEntry(_ symbol: u8) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures (result & 0xFF) >= 5 && (result & 0xFF) <= 30
    } {
        switch symbol >> 5 {
            case 0 { HPACKHuffmanTable.range0(symbol) }
            case 1 { HPACKHuffmanTable.range1(symbol) }
            case 2 { HPACKHuffmanTable.range2(symbol) }
            case 3 { HPACKHuffmanTable.range3(symbol) }
            case 4 { HPACKHuffmanTable.range4(symbol) }
            case 5 { HPACKHuffmanTable.range5(symbol) }
            case 6 { HPACKHuffmanTable.range6(symbol) }
            default { HPACKHuffmanTable.range7(symbol) }
        }
    }
}

test "HPACKHuffmanTable maps boundary symbols 0, 48 ('0'), 97 ('a'), 255 accurately" {
    expect(HPACKHuffmanTable.codeEntry(0) == (((0x1ff8 as u64) << 8) | 13))
    expect(HPACKHuffmanTable.codeEntry(48) == (((0x0 as u64) << 8) | 5))
    expect(HPACKHuffmanTable.codeEntry(97) == (((0x3 as u64) << 8) | 5))
    expect(HPACKHuffmanTable.codeEntry(255) == (((0x3ffffee as u64) << 8) | 26))
}
